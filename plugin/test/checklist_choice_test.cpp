#include "doctest.h"
#include "json_writer.h"
#include "router.h"

using namespace flightsim_aide;

namespace {

class FakeChoice : public ChecklistChoice {
 public:
  Listing listing{{"alpha", "beta"}, "Plane X"};
  Outcome outcome = Outcome::ok;
  int calls = 0;
  std::optional<std::string> last;

  Listing list() override { return listing; }
  bool lastRemember = true;
  Outcome choose(const std::optional<std::string>& checklist, bool remember) override {
    ++calls;
    last = checklist;
    lastRemember = remember;
    return outcome;
  }
};

Request request(const std::string& method, const std::string& path, const std::string& body = "") {
  Request r;
  r.method = method;
  r.path = path;
  r.body = body;
  return r;
}

Response go(FakeChoice* choice, const std::string& method, const std::string& path, const std::string& body = "") {
  return route(request(method, path, body), CacheData(), ServerInfo(), choice);
}

bool hasError(const Response& r, const std::string& code) {
  return r.body.find("\"error\":\"" + code + "\"") != std::string::npos;
}

}  // namespace

TEST_CASE("the two extra paths do not exist without a ChecklistChoice") {
  CHECK(go(nullptr, "GET", "/v1/checklists").status == 404);
  CHECK(go(nullptr, "POST", "/v1/checklist-choice", "{\"checklist\":\"alpha\"}").status == 404);
}

TEST_CASE("GET /v1/checklists lists the names and the loaded title") {
  FakeChoice choice;
  const Response r = go(&choice, "GET", "/v1/checklists");
  CHECK(r.status == 200);
  CHECK(r.body == "{\"checklists\":[\"alpha\",\"beta\"],\"title\":\"Plane X\"}");
  CHECK(r.header("Content-Type") == "application/json; charset=utf-8");
  CHECK(r.header("Cache-Control") == "no-store");
  const Response head = go(&choice, "HEAD", "/v1/checklists");
  CHECK(head.status == 200);
  CHECK(head.body.empty());
  CHECK(head.header("Content-Length") == std::to_string(r.body.size()));
}

TEST_CASE("the list names the folder when it is known") {
  FakeChoice choice;
  choice.listing = {{"alpha"}, "Plane X", "C:\\Sim\\checklists"};
  CHECK(go(&choice, "GET", "/v1/checklists").body ==
        "{\"checklists\":[\"alpha\"],\"title\":\"Plane X\",\"folder\":\"C:\\\\Sim\\\\checklists\"}");
}

TEST_CASE("the list escapes its text") {
  FakeChoice choice;
  choice.listing = {{"a\"b"}, "T\\1"};
  CHECK(go(&choice, "GET", "/v1/checklists").body == "{\"checklists\":[\"a\\\"b\"],\"title\":\"T\\\\1\"}");
  choice.listing = {{}, ""};
  CHECK(go(&choice, "GET", "/v1/checklists").body == "{\"checklists\":[],\"title\":\"\"}");
}

TEST_CASE("POST /v1/checklists is 405 like any other GET path") {
  FakeChoice choice;
  const Response r = go(&choice, "POST", "/v1/checklists");
  CHECK(r.status == 405);
  CHECK(r.header("Allow") == "GET, HEAD");
}

TEST_CASE("a pick passes the name on and answers ok") {
  FakeChoice choice;
  const Response r = go(&choice, "POST", "/v1/checklist-choice", "{\"checklist\":\"beta\"}");
  CHECK(r.status == 200);
  CHECK(r.body == "{\"ok\":true}");
  CHECK(choice.calls == 1);
  REQUIRE(choice.last.has_value());
  CHECK(*choice.last == "beta");
}

TEST_CASE("a null checklist takes the pick back") {
  FakeChoice choice;
  CHECK(go(&choice, "POST", "/v1/checklist-choice", "{\"checklist\":null}").status == 200);
  CHECK(choice.calls == 1);
  CHECK_FALSE(choice.last.has_value());
}

TEST_CASE("the pick's outcomes map to 404 and 409") {
  FakeChoice choice;
  choice.outcome = ChecklistChoice::Outcome::unknownChecklist;
  Response r = go(&choice, "POST", "/v1/checklist-choice", "{\"checklist\":\"zeta\"}");
  CHECK(r.status == 404);
  CHECK(hasError(r, "unknown_checklist"));
  choice.outcome = ChecklistChoice::Outcome::noAircraft;
  r = go(&choice, "POST", "/v1/checklist-choice", "{\"checklist\":\"alpha\"}");
  CHECK(r.status == 409);
  CHECK(hasError(r, "no_aircraft"));
}

TEST_CASE("a pick that is not understood is 400 and reaches nobody") {
  FakeChoice choice;
  for (const char* body : {"", "x", "[]", "{}", "{\"checklist\":5}", "{\"checklist\":true}", "{\"checklist\":[\"a\"]}",
                           "{\"other\":\"alpha\"}", "{\"checklist\":\"a\"} trailing", "\"alpha\""}) {
    CAPTURE(body);
    const Response r = go(&choice, "POST", "/v1/checklist-choice", body);
    CHECK(r.status == 400);
    CHECK(hasError(r, "bad_request"));
  }
  CHECK(choice.calls == 0);
}

TEST_CASE("a pick body over the limit is 413") {
  FakeChoice choice;
  const std::string big = "{\"checklist\":\"" + std::string(kMaxRequestBody, 'a') + "\"}";
  const Response r = go(&choice, "POST", "/v1/checklist-choice", big);
  CHECK(r.status == 413);
  CHECK(hasError(r, "too_large"));
  CHECK(choice.calls == 0);
}

TEST_CASE("the pick path takes POST only") {
  FakeChoice choice;
  for (const char* method : {"GET", "HEAD", "PUT", "DELETE", "PATCH", "OPTIONS"}) {
    CAPTURE(method);
    const Response r = go(&choice, method, "/v1/checklist-choice", "{\"checklist\":\"alpha\"}");
    CHECK(r.status == 405);
    CHECK(r.header("Allow") == "POST");
  }
  CHECK(choice.calls == 0);
}

TEST_CASE("the query string does not matter and a traversal path is 404") {
  FakeChoice choice;
  CHECK(go(&choice, "GET", "/v1/checklists?x=1").status == 200);
  CHECK(go(&choice, "GET", "/v1/checklists/").status == 404);
  CHECK(go(&choice, "POST", "/v1/checklist-choice/../x", "{}").status == 404);
}

TEST_CASE("the aircraft answer carries choiceNeeded only when true") {
  AircraftInfo a;
  a.generation = 3;
  a.description = "Plane X";
  a.aircraftPath = "msfs/unmatched";
  CHECK(aircraftJson(a).find("choiceNeeded") == std::string::npos);
  a.choiceNeeded = true;
  CHECK(aircraftJson(a) ==
        "{\"protocolVersion\":1,\"generation\":3,\"icao\":\"\",\"description\":\"Plane X\","
        "\"aircraftPath\":\"msfs/unmatched\",\"choiceNeeded\":true}");
}

TEST_CASE("remember defaults to true and false is passed on") {
  FakeChoice choice;
  CHECK(go(&choice, "POST", "/v1/checklist-choice", "{\"checklist\":\"beta\"}").status == 200);
  CHECK(choice.lastRemember);
  CHECK(go(&choice, "POST", "/v1/checklist-choice", "{\"checklist\":\"beta\",\"remember\":false}").status == 200);
  CHECK_FALSE(choice.lastRemember);
  CHECK(go(&choice, "POST", "/v1/checklist-choice", "{\"checklist\":\"beta\",\"remember\":true}").status == 200);
  CHECK(choice.lastRemember);
}

TEST_CASE("remember must be a boolean") {
  FakeChoice choice;
  const Response r = go(&choice, "POST", "/v1/checklist-choice", "{\"checklist\":\"beta\",\"remember\":\"no\"}");
  CHECK(r.status == 400);
  CHECK(hasError(r, "bad_request"));
  CHECK(choice.calls == 0);
}

TEST_CASE("the list names the checklist in use when there is one") {
  FakeChoice choice;
  choice.listing.current = "alpha";
  CHECK(go(&choice, "GET", "/v1/checklists").body ==
        "{\"checklists\":[\"alpha\",\"beta\"],\"title\":\"Plane X\",\"current\":\"alpha\"}");
}

TEST_CASE("the list names the system's own match when there is one") {
  FakeChoice choice;
  choice.listing.current = "beta";
  choice.listing.system = "alpha";
  CHECK(go(&choice, "GET", "/v1/checklists").body ==
        "{\"checklists\":[\"alpha\",\"beta\"],\"title\":\"Plane X\",\"current\":\"beta\",\"system\":\"alpha\"}");
}
