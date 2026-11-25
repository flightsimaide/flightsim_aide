#include "aao_control.h"
#include "doctest.h"
#include "router.h"

using namespace flightsim_aide;

namespace {

class FakeAao : public AaoControl {
 public:
  bool isRunning = false;
  bool canStart = true;
  int starts = 0;
  bool running() override { return isRunning; }
  bool start(std::string* error) override {
    ++starts;
    if (!canStart) *error = "The start script start_aao.ps1 is missing next to the companion.";
    return canStart;
  }
};

Response go(FakeAao* aao, const std::string& method, const std::string& path) {
  Request r;
  r.method = method;
  r.path = path;
  return route(r, CacheData(), ServerInfo(), nullptr, aao);
}

}  // namespace

TEST_CASE("the two AAO paths do not exist without an AaoControl") {
  CHECK(go(nullptr, "GET", "/v1/aao").status == 404);
  CHECK(go(nullptr, "POST", "/v1/aao-start").status == 404);
}

TEST_CASE("GET /v1/aao says whether AAO is running") {
  FakeAao aao;
  Response r = go(&aao, "GET", "/v1/aao");
  CHECK(r.status == 200);
  CHECK(r.body == "{\"running\":false}");
  CHECK(r.header("Content-Type") == "application/json; charset=utf-8");
  CHECK(r.header("Cache-Control") == "no-store");
  aao.isRunning = true;
  CHECK(go(&aao, "GET", "/v1/aao").body == "{\"running\":true}");
  const Response head = go(&aao, "HEAD", "/v1/aao");
  CHECK(head.status == 200);
  CHECK(head.body.empty());
  CHECK(go(&aao, "POST", "/v1/aao").status == 405);
}

TEST_CASE("POST /v1/aao-start runs the script every time, and only for POST") {
  FakeAao aao;
  CHECK(go(&aao, "POST", "/v1/aao-start").status == 200);
  CHECK(go(&aao, "POST", "/v1/aao-start").body == "{\"ok\":true}");
  CHECK(aao.starts == 2);
  const Response get = go(&aao, "GET", "/v1/aao-start");
  CHECK(get.status == 405);
  CHECK(get.header("Allow") == "POST");
  CHECK(aao.starts == 2);
}

TEST_CASE("a start that fails is a 500 with the reason") {
  FakeAao aao;
  aao.canStart = false;
  const Response r = go(&aao, "POST", "/v1/aao-start");
  CHECK(r.status == 500);
  CHECK(r.body.find("\"error\":\"start_failed\"") != std::string::npos);
  CHECK(r.body.find("start_aao.ps1") != std::string::npos);
}
