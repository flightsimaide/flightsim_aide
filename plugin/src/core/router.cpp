#include "router.h"

#include "json_writer.h"
#include "pairing.h"

namespace flightsim_aide {

namespace {

Response errorResponse(int status, const std::string& code, const std::string& message) {
  Response r;
  r.status = status;
  const std::string body = errorJson(code, message);
  r.headers = {{"Content-Type", "application/json; charset=utf-8"},
               {"Cache-Control", "no-store"},
               {"Content-Length", std::to_string(body.size())}};
  r.body = body;
  return r;
}

}  // namespace

Response route(const Request& request, const CacheData& cache, const ServerInfo& info, ChecklistChoice* choice,
               AircraftCatalog* catalog) {
  // The query string is ignored; the rest of the path is compared verbatim.
  const std::string path = request.path.substr(0, request.path.find('?'));

  enum class Target { hello, aircraft, checklist, checklists, choice, installed, installedChecklist, stream, diag, pair, none };
  Target target = Target::none;
  if (path == "/v1/hello") {
    target = Target::hello;
  } else if (path == "/v1/aircraft") {
    target = Target::aircraft;
  } else if (path == "/v1/checklist") {
    target = Target::checklist;
  } else if (path == "/v1/stream") {
    target = Target::stream;
  } else if (path == "/v1/pair" && info.pairing != nullptr) {
    target = Target::pair;
  } else if (path == "/v1/diag" && info.diagnostics != nullptr) {
    target = Target::diag;
  } else if (path == "/v1/checklists" && choice != nullptr) {
    target = Target::checklists;
  } else if (path == "/v1/checklist-choice" && choice != nullptr) {
    target = Target::choice;
  } else if (path == "/v1/installed" && catalog != nullptr) {
    target = Target::installed;
  } else if (path == "/v1/installed-checklist" && catalog != nullptr) {
    target = Target::installedChecklist;
  }

  if (target == Target::none) {
    return errorResponse(404, "not_found", "No such path.");
  }
  // Everything but the hello (which says whether the caller is paired) and the
  // pairing request itself needs an approved device's token (D-118).
  if (info.pairing != nullptr && target != Target::hello && target != Target::pair) {
    const std::string token = bearerToken(request.header("Authorization"));
    if (!info.pairing->valid(token)) {
      return errorResponse(401, "unauthorized", "This device is not paired with the plugin.");
    }
    info.pairing->touch(token, request.peer);
  }
  if (target == Target::pair) {
    if (request.method != "POST") {
      Response r = errorResponse(405, "method_not_allowed", "Only POST is allowed.");
      r.headers.push_back({"Allow", "POST"});
      return r;
    }
    return handlePair(request, info);
  }
  if (target == Target::choice) {
    if (request.method != "POST") {
      Response r = errorResponse(405, "method_not_allowed", "Only POST is allowed.");
      r.headers.push_back({"Allow", "POST"});
      return r;
    }
    return handleChecklistChoice(request, *choice);
  }
  if (target == Target::installedChecklist) {
    if (request.method != "POST") {
      Response r = errorResponse(405, "method_not_allowed", "Only POST is allowed.");
      r.headers.push_back({"Allow", "POST"});
      return r;
    }
    return handleInstalledChecklist(request, *catalog);
  }
  if (request.method != "GET" && request.method != "HEAD") {
    Response r = errorResponse(405, "method_not_allowed", "Only GET and HEAD are allowed.");
    r.headers.push_back({"Allow", "GET, HEAD"});
    return r;
  }
  switch (target) {
    case Target::hello:
      return handleHello(request, info);
    case Target::diag:
      return handleDiag(request, info);
    case Target::aircraft:
      return handleAircraft(request, cache);
    case Target::checklist:
      return handleChecklist(request, cache);
    case Target::checklists:
      return handleChecklists(request, *choice);
    case Target::installed:
      return handleInstalled(request, *catalog);
    case Target::installedChecklist:
    case Target::choice:
    case Target::pair:
      break;
    case Target::stream:
      return errorResponse(400, "upgrade_required", "This path needs a WebSocket upgrade.");
    case Target::none:
      break;
  }
  return errorResponse(404, "not_found", "No such path.");
}

}  // namespace flightsim_aide
