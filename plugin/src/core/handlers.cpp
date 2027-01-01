#include "handlers.h"

#include <cstdio>

#include "diagnostics.h"
#include "etag.h"
#include "json_parser.h"
#include "json_writer.h"
#include "pairing.h"
#include "subscriptions.h"
#include "version.h"

namespace flightsim_aide {

namespace {

constexpr const char* kJsonType = "application/json; charset=utf-8";

bool isHead(const Request& request) { return request.method == "HEAD"; }

// A JSON response; HEAD keeps the headers (with the GET Content-Length) and
// drops the body.
Response jsonResponse(const Request& request, int status, const std::string& body) {
  Response r;
  r.status = status;
  r.headers = {{"Content-Type", kJsonType},
               {"Cache-Control", "no-store"},
               {"Content-Length", std::to_string(body.size())}};
  if (!isHead(request)) r.body = body;
  return r;
}

}  // namespace

Response handleHello(const Request& request, const ServerInfo& info) {
  HelloInfo h;
  h.simKind = info.simKind;
  h.simVersion = info.simVersion;
  h.os = info.os;
  h.pluginVersion = info.pluginVersion;
  h.runId = info.runId;
  h.port = info.port;
  h.writes = info.writes == nullptr ? -1 : (info.writes->load() ? 1 : 0);
  h.maxSubscriptions = static_cast<int>(SubscriptionTable::kMaxSubscriptionsPerClient);
  if (info.pairing != nullptr) {
    const std::string token = bearerToken(request.header("Authorization"));
    const std::optional<Access> access = info.pairing->accessOf(token);
    h.paired = access ? 1 : 0;
    h.access = access == Access::write ? "write" : "read";
    h.installId = info.pairing->installId();
    // What this device may do, rather than a switch for everyone (D-118).
    if (info.writes != nullptr) h.writes = access == Access::write ? 1 : 0;
    if (access) info.pairing->touch(token, request.peer);
  }
  return jsonResponse(request, 200, helloJson(h));
}

Response handlePair(const Request& request, const ServerInfo& info) {
  if (info.pairing == nullptr) return jsonResponse(request, 404, errorJson("not_found", "No such path."));
  if (request.body.size() > kMaxRequestBody) {
    return jsonResponse(request, 413, errorJson("too_large", "The request body is larger than 1 KB."));
  }
  JsonValue json;
  std::string error;
  if (!parseJson(request.body, json, error) || json.kind != JsonValue::Kind::object) {
    return jsonResponse(request, 400, errorJson("bad_request", "The body must be a JSON object."));
  }
  const auto text = [&](const char* key, std::string& out) {
    if (const JsonValue* v = json.find(key)) {
      if (v->kind != JsonValue::Kind::string) return false;
      out = v->text;
    }
    return true;
  };
  std::string requestId, name, details;
  if (!text("requestId", requestId) || !text("name", name) || !text("details", details)) {
    return jsonResponse(request, 400, errorJson("bad_request", "\"name\", \"details\" and \"requestId\" must be texts."));
  }
  const PairOutcome outcome = requestId.empty() ? info.pairing->request(name, details, request.peer)
                                                : info.pairing->poll(requestId);
  switch (outcome.state) {
    case PairOutcome::State::pending:
      return jsonResponse(request, 202, "{\"status\":\"pending\",\"requestId\":" + jsonString(outcome.requestId) + "}");
    case PairOutcome::State::approved:
      return jsonResponse(request, 200,
                          "{\"status\":\"approved\",\"token\":" + jsonString(outcome.token) +
                              ",\"id\":" + jsonString(outcome.id) + ",\"name\":" + jsonString(outcome.name) +
                              ",\"access\":" + jsonString(outcome.access == Access::write ? "write" : "read") + "}");
    case PairOutcome::State::denied:
      return jsonResponse(request, 403, errorJson("denied", "The user of X-Plane said no to this device."));
    case PairOutcome::State::busy:
      return jsonResponse(request, 429, errorJson("too_many", "Other devices are waiting for an answer in X-Plane."));
    case PairOutcome::State::expired:
      break;
  }
  return jsonResponse(request, 410, errorJson("expired", "Nobody answered in X-Plane in time. Ask again."));
}

Response handleDiag(const Request& request, const ServerInfo& info) {
  if (info.diagnostics == nullptr) {
    const std::string body = errorJson("not_found", "No such path.");
    Response r = jsonResponse(request, 404, body);
    return r;
  }
  return jsonResponse(request, 200, info.diagnostics->statusJson());
}

Response handleAircraft(const Request& request, const CacheData& cache) {
  AircraftInfo a;
  a.generation = cache.generation;
  a.icao = cache.icao;
  a.description = cache.description;
  a.aircraftPath = cache.aircraftPath;
  a.hasChecklist = cache.hasChecklist;
  a.checklistPath = cache.checklistPath;
  a.checklistModified = cache.checklistModified;
  a.checklistSize = cache.checklistSize;
  a.choiceNeeded = cache.choiceNeeded;
  a.name = cache.name;
  a.manufacturer = cache.manufacturer;
  a.developer = cache.developer;
  a.categories = cache.categories;
  return jsonResponse(request, 200, aircraftJson(a));
}

Response handleChecklists(const Request& request, ChecklistChoice& choice) {
  const ChecklistChoice::Listing listing = choice.list();
  return jsonResponse(request, 200, checklistsJson(listing.checklists, listing.title, listing.folder, listing.current, listing.system));
}

Response handleChecklistChoice(const Request& request, ChecklistChoice& choice) {
  if (request.body.size() > kMaxRequestBody) {
    return jsonResponse(request, 413, errorJson("too_large", "The request body is larger than 1 KB."));
  }
  JsonValue json;
  std::string error;
  if (!parseJson(request.body, json, error) || json.kind != JsonValue::Kind::object) {
    return jsonResponse(request, 400, errorJson("bad_request", "The body must be a JSON object."));
  }
  const JsonValue* name = json.find("checklist");
  std::optional<std::string> checklist;
  if (name == nullptr) {
    return jsonResponse(request, 400, errorJson("bad_request", "The field \"checklist\" is missing."));
  }
  if (name->kind == JsonValue::Kind::string) {
    checklist = name->text;
  } else if (name->kind != JsonValue::Kind::null) {
    return jsonResponse(request, 400, errorJson("bad_request", "\"checklist\" must be a text or null."));
  }
  bool remember = true;
  if (const JsonValue* flag = json.find("remember")) {
    if (flag->kind != JsonValue::Kind::boolean) {
      return jsonResponse(request, 400, errorJson("bad_request", "\"remember\" must be true or false."));
    }
    remember = flag->boolean;
  }
  switch (choice.choose(checklist, remember)) {
    case ChecklistChoice::Outcome::ok:
      return jsonResponse(request, 200, "{\"ok\":true}");
    case ChecklistChoice::Outcome::unknownChecklist:
      return jsonResponse(request, 404, errorJson("unknown_checklist", "No checklist has that name."));
    case ChecklistChoice::Outcome::noAircraft:
      return jsonResponse(request, 409, errorJson("no_aircraft", "No aircraft is loaded."));
  }
  return jsonResponse(request, 400, errorJson("bad_request", "Not understood."));
}

Response handleInstalled(const Request& request, AircraftCatalog& catalog) {
  return jsonResponse(request, 200, installedJson(catalog.list()));
}

Response handleInstalledChecklist(const Request& request, AircraftCatalog& catalog) {
  if (request.body.size() > kMaxRequestBody) {
    return jsonResponse(request, 413, errorJson("too_large", "The request body is larger than 1 KB."));
  }
  JsonValue json;
  std::string error;
  if (!parseJson(request.body, json, error) || json.kind != JsonValue::Kind::object) {
    return jsonResponse(request, 400, errorJson("bad_request", "The body must be a JSON object."));
  }
  const JsonValue* path = json.find("aircraftPath");
  if (path == nullptr || path->kind != JsonValue::Kind::string) {
    return jsonResponse(request, 400, errorJson("bad_request", "\"aircraftPath\" must be a text."));
  }
  CatalogChecklist found = catalog.checklist(path->text);
  switch (found.status) {
    case CatalogChecklist::Status::ok:
      break;
    case CatalogChecklist::Status::tooLarge:
      return jsonResponse(request, 413, errorJson("too_large", "The checklist file is larger than 2 MB."));
    case CatalogChecklist::Status::unreadable:
      return jsonResponse(request, 500, errorJson("unreadable", "The checklist file could not be read."));
    case CatalogChecklist::Status::unknownAircraft:
      return jsonResponse(request, 404, errorJson("unknown_aircraft", "No listed aircraft has that path."));
  }
  Response r;
  r.status = 200;
  r.headers = {{"Content-Type", "text/plain"},
               {"ETag", makeEtag(found.modifiedMs, found.size)},
               {"Cache-Control", "no-store"},
               {"Content-Length", std::to_string(found.text.size())}};
  r.body = std::move(found.text);
  return r;
}

Response handleChecklist(const Request& request, const CacheData& cache) {
  if (!cache.hasChecklist) {
    return jsonResponse(request, 404,
                        errorJson("no_checklist", "The loaded aircraft has no checklist file."));
  }
  if (cache.checklistSize > kMaxChecklistBytes) {
    return jsonResponse(request, 413,
                        errorJson("too_large", "The checklist file is larger than 2 MB."));
  }
  const std::string etag = makeEtag(cache.checklistModified, cache.checklistSize);
  Response r;
  if (ifNoneMatchMatches(request.header("If-None-Match"), etag)) {
    r.status = 304;
    r.headers = {{"ETag", etag}, {"Cache-Control", "no-store"}};
    return r;
  }
  r.status = 200;
  r.headers = {{"Content-Type", "text/plain"},
               {"ETag", etag},
               {"Last-Modified", httpDate(cache.checklistModified)},
               {"X-Aircraft-Generation", std::to_string(cache.generation)},
               {"Cache-Control", "no-store"},
               {"Content-Length", std::to_string(cache.checklistText.size())}};
  if (!isHead(request)) r.body = cache.checklistText;
  return r;
}

std::string httpDate(int64_t epochMs) {
  static const char* days[] = {"Thu", "Fri", "Sat", "Sun", "Mon", "Tue", "Wed"};
  static const char* months[] = {"Jan", "Feb", "Mar", "Apr", "May", "Jun",
                                 "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"};
  int64_t secs = epochMs / 1000;
  if (epochMs % 1000 < 0) --secs;
  int64_t days_since = secs / 86400;
  int64_t rem = secs % 86400;
  if (rem < 0) {
    rem += 86400;
    --days_since;
  }
  // Civil-from-days (Howard Hinnant's algorithm).
  const int64_t z = days_since + 719468;
  const int64_t era = (z >= 0 ? z : z - 146096) / 146097;
  const int64_t doe = z - era * 146097;
  const int64_t yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
  const int64_t y = yoe + era * 400;
  const int64_t doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
  const int64_t mp = (5 * doy + 2) / 153;
  const int64_t d = doy - (153 * mp + 2) / 5 + 1;
  const int64_t m = mp < 10 ? mp + 3 : mp - 9;
  const int64_t year = y + (m <= 2 ? 1 : 0);
  const int weekday = static_cast<int>(((days_since % 7) + 7) % 7);

  char buf[40];
  std::snprintf(buf, sizeof buf, "%s, %02d %s %04d %02d:%02d:%02d GMT", days[weekday],
                static_cast<int>(d), months[m - 1], static_cast<int>(year),
                static_cast<int>(rem / 3600), static_cast<int>(rem % 3600 / 60),
                static_cast<int>(rem % 60));
  return buf;
}

}  // namespace flightsim_aide
