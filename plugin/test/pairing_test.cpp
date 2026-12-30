#include <atomic>
#include <string>

#include "doctest.h"
#include "handlers.h"
#include "http_types.h"
#include "pairing.h"
#include "router.h"

using namespace flightsim_aide;

namespace {

struct Fixture {
  int64_t now = 1000;
  int counter = 0;
  Pairing pairing{[this] { return now; },
                  [this](int n) {
                    // Different, readable and the right length: "a000..." then "a001...".
                    std::string s = std::to_string(++counter);
                    while (static_cast<int>(s.size()) < n) s = "a" + s;
                    return s.substr(s.size() - static_cast<size_t>(n));
                  }};
};

Request post(const std::string& path, const std::string& body, const std::string& token = "") {
  Request r;
  r.method = "POST";
  r.path = path;
  r.body = body;
  if (!token.empty()) r.headers.push_back({"Authorization", "Bearer " + token});
  return r;
}

Request get(const std::string& path, const std::string& token = "") {
  Request r;
  r.method = "GET";
  r.path = path;
  if (!token.empty()) r.headers.push_back({"authorization", "bearer " + token});
  return r;
}

ServerInfo infoFor(Pairing* pairing) {
  ServerInfo info;
  info.port = 18086;
  info.runId = "0123456789abcdef";
  info.pairing = pairing;
  return info;
}

}  // namespace

TEST_CASE("a device asks, waits, and gets its token once the user approves") {
  Fixture f;
  const PairOutcome ask = f.pairing.request("Samsung SM-T380", "Android 11", "192.168.1.23");
  REQUIRE(ask.state == PairOutcome::State::pending);
  CHECK(ask.requestId.size() == 16);
  CHECK(f.pairing.poll(ask.requestId).state == PairOutcome::State::pending);
  REQUIRE(f.pairing.pending().size() == 1);
  CHECK(f.pairing.pending()[0].name == "Samsung SM-T380");
  CHECK(f.pairing.pending()[0].details == "Android 11");
  CHECK(f.pairing.pending()[0].address == "192.168.1.23");
  CHECK(f.pairing.deviceCount() == 0);
  REQUIRE(f.pairing.approve(ask.requestId, Access::read));
  const PairOutcome done = f.pairing.poll(ask.requestId);
  REQUIRE(done.state == PairOutcome::State::approved);
  CHECK(done.token.size() == 32);
  CHECK(done.access == Access::read);
  CHECK(f.pairing.valid(done.token));
  CHECK_FALSE(f.pairing.mayWrite(done.token));
  // The token is handed over once.
  CHECK(f.pairing.poll(ask.requestId).state == PairOutcome::State::expired);
  CHECK(f.pairing.pending().empty());
}

TEST_CASE("the same device asking twice gets the same request") {
  Fixture f;
  const PairOutcome a = f.pairing.request("Tab", "", "10.0.0.5");
  const PairOutcome b = f.pairing.request("Tab", "", "10.0.0.5");
  CHECK(a.requestId == b.requestId);
  CHECK(f.pairing.pending().size() == 1);
  CHECK(f.pairing.request("Tab", "", "10.0.0.6").requestId != a.requestId);
}

TEST_CASE("a denied device cannot ask again for a while") {
  Fixture f;
  const PairOutcome a = f.pairing.request("Tab", "", "10.0.0.5");
  REQUIRE(f.pairing.deny(a.requestId));
  CHECK(f.pairing.poll(a.requestId).state == PairOutcome::State::denied);
  CHECK(f.pairing.request("Tab", "", "10.0.0.5").state == PairOutcome::State::denied);
  CHECK(f.pairing.deviceCount() == 0);
  f.now += Pairing::kDeniedMs;
  CHECK(f.pairing.request("Tab", "", "10.0.0.5").state == PairOutcome::State::pending);
}

TEST_CASE("a request nobody answers is dropped after two minutes") {
  Fixture f;
  const PairOutcome a = f.pairing.request("Tab", "", "10.0.0.5");
  f.now += Pairing::kPendingMs - 1;
  CHECK(f.pairing.poll(a.requestId).state == PairOutcome::State::pending);
  f.now += 1;
  CHECK(f.pairing.poll(a.requestId).state == PairOutcome::State::expired);
  CHECK_FALSE(f.pairing.approve(a.requestId, Access::read));
  CHECK(f.pairing.pending().empty());
}

TEST_CASE("only a few requests wait at once") {
  Fixture f;
  for (size_t i = 0; i < Pairing::kMaxPending; ++i) {
    CHECK(f.pairing.request("Tab", "", "10.0.0." + std::to_string(i)).state == PairOutcome::State::pending);
  }
  CHECK(f.pairing.request("Tab", "", "10.0.1.1").state == PairOutcome::State::busy);
}

TEST_CASE("each device has its own access, which the user can change") {
  Fixture f;
  const PairOutcome a = f.pairing.request("Tab", "", "10.0.0.5");
  const PairOutcome b = f.pairing.request("Phone", "", "10.0.0.6");
  f.pairing.approve(a.requestId, Access::read);
  f.pairing.approve(b.requestId, Access::write);
  const std::string ta = f.pairing.poll(a.requestId).token;
  const std::string tb = f.pairing.poll(b.requestId).token;
  CHECK_FALSE(f.pairing.mayWrite(ta));
  CHECK(f.pairing.mayWrite(tb));
  const std::string idA = f.pairing.devices()[0].id;
  REQUIRE(f.pairing.setAccess(idA, Access::write));
  CHECK(f.pairing.mayWrite(ta));
  CHECK_FALSE(f.pairing.setAccess("nobody", Access::write));
  REQUIRE(f.pairing.forget(idA));
  CHECK_FALSE(f.pairing.valid(ta));
  CHECK(f.pairing.valid(tb));
  f.pairing.forgetAll();
  CHECK_FALSE(f.pairing.valid(tb));
  CHECK(f.pairing.deviceCount() == 0);
}

TEST_CASE("an unknown or malformed token is not valid") {
  Fixture f;
  CHECK_FALSE(f.pairing.valid(""));
  CHECK_FALSE(f.pairing.valid("not-a-token"));
  CHECK_FALSE(f.pairing.valid(std::string(32, '0')));
}

TEST_CASE("names are kept clean and short, and an empty one gets a label") {
  Fixture f;
  f.pairing.request("  A|B\nC" + std::string(80, 'x'), "d|e", "1.2.3.4");
  const PairRequest r = f.pairing.pending()[0];
  CHECK(r.name.find('|') == std::string::npos);
  CHECK(r.name.find('\n') == std::string::npos);
  CHECK(r.name.size() <= Pairing::kMaxName);
  CHECK(r.details == "de");
  f.pairing.request("   ", "", "1.2.3.5");
  CHECK(f.pairing.pending()[1].name == "Unknown device");
}

TEST_CASE("the list is saved and read back with access and details, bad lines skipped") {
  Fixture f;
  const PairOutcome a = f.pairing.request("Samsung SM-T380", "Android 11", "192.168.1.23");
  f.pairing.approve(a.requestId, Access::write);
  const std::string token = f.pairing.poll(a.requestId).token;
  const std::string text = f.pairing.serialize();
  Fixture g;
  g.pairing.load(text + "device=broken\ndevice=x|short|read|Name||\ndevice=y|" + std::string(32, 'a') +
                 "|maybe|Name||\nsomething else\n");
  CHECK(g.pairing.installId() == f.pairing.installId());
  REQUIRE(g.pairing.deviceCount() == 1);
  CHECK(g.pairing.mayWrite(token));
  const PairedDevice d = g.pairing.devices()[0];
  CHECK(d.name == "Samsung SM-T380");
  CHECK(d.details == "Android 11");
  CHECK(d.address == "192.168.1.23");
}

TEST_CASE("changes are counted so the shell knows when to save") {
  Fixture f;
  const uint64_t start = f.pairing.changeCount();
  const PairOutcome a = f.pairing.request("Tab", "", "10.0.0.5");
  CHECK(f.pairing.changeCount() == start);  // asking changes nothing worth saving
  f.pairing.approve(a.requestId, Access::read);
  CHECK(f.pairing.changeCount() == start + 1);
  f.pairing.setAccess(f.pairing.devices()[0].id, Access::read);
  CHECK(f.pairing.changeCount() == start + 1);  // no change
  f.pairing.setAccess(f.pairing.devices()[0].id, Access::write);
  CHECK(f.pairing.changeCount() == start + 2);
}

TEST_CASE("bearerToken reads the header") {
  CHECK(bearerToken("Bearer abc") == "abc");
  CHECK(bearerToken("bearer abc ") == "abc");
  CHECK(bearerToken("Basic abc").empty());
  CHECK(bearerToken("").empty());
  CHECK(bearerToken("Bearer").empty());
}

TEST_CASE("local addresses are told from the rest") {
  CHECK(isLocalAddress("192.168.1.23"));
  CHECK(isLocalAddress("10.1.2.3"));
  CHECK(isLocalAddress("172.16.0.9"));
  CHECK(isLocalAddress("172.31.255.1"));
  CHECK(isLocalAddress("127.0.0.1"));
  CHECK(isLocalAddress("169.254.3.4"));
  CHECK(isLocalAddress("fe80::1"));
  CHECK_FALSE(isLocalAddress("172.32.0.1"));
  CHECK_FALSE(isLocalAddress("8.8.8.8"));
  CHECK_FALSE(isLocalAddress("203.0.113.5"));
  CHECK_FALSE(isLocalAddress(""));
}

TEST_CASE("the hello says whether the caller is paired and what it may do") {
  Fixture f;
  CacheData cache;
  std::atomic<bool> canWrite{true};
  ServerInfo info = infoFor(&f.pairing);
  info.writes = &canWrite;
  Response hello = route(get("/v1/hello"), cache, info);
  CHECK(hello.status == 200);
  CHECK(hello.body.find("\"installId\":\"" + f.pairing.installId() + "\"") != std::string::npos);
  CHECK(hello.body.find("\"pairing\":{\"paired\":false}") != std::string::npos);
  CHECK(hello.body.find("\"writes\":false") != std::string::npos);
  const PairOutcome a = f.pairing.request("Tab", "", "10.0.0.5");
  f.pairing.approve(a.requestId, Access::read);
  const std::string token = f.pairing.poll(a.requestId).token;
  hello = route(get("/v1/hello", token), cache, info);
  CHECK(hello.body.find("\"pairing\":{\"paired\":true,\"access\":\"read\"}") != std::string::npos);
  CHECK(hello.body.find("\"writes\":false") != std::string::npos);
  f.pairing.setAccess(f.pairing.devices()[0].id, Access::write);
  hello = route(get("/v1/hello", token), cache, info);
  CHECK(hello.body.find("\"access\":\"write\"") != std::string::npos);
  CHECK(hello.body.find("\"writes\":true") != std::string::npos);
}

TEST_CASE("without pairing support the hello has no pairing fields and /v1/pair is 404") {
  CacheData cache;
  const ServerInfo info = infoFor(nullptr);
  CHECK(route(get("/v1/hello"), cache, info).body.find("pairing") == std::string::npos);
  CHECK(route(post("/v1/pair", "{}"), cache, info).status == 404);
}

TEST_CASE("every request but the hello and the pairing needs an approved token") {
  Fixture f;
  CacheData cache;
  const ServerInfo info = infoFor(&f.pairing);
  const Response refused = route(get("/v1/aircraft"), cache, info);
  CHECK(refused.status == 401);
  CHECK(refused.body.find("\"unauthorized\"") != std::string::npos);
  CHECK(route(get("/v1/checklist"), cache, info).status == 401);
  CHECK(route(get("/v1/stream"), cache, info).status == 401);
  CHECK(route(get("/v1/aircraft", std::string(32, '0')), cache, info).status == 401);
  CHECK(route(get("/v1/hello"), cache, info).status == 200);
  const PairOutcome a = f.pairing.request("Tab", "", "10.0.0.5");
  CHECK(route(get("/v1/aircraft", f.pairing.poll(a.requestId).requestId), cache, info).status == 401);
  f.pairing.approve(a.requestId, Access::read);
  const std::string token = f.pairing.poll(a.requestId).token;
  CHECK(route(get("/v1/aircraft", token), cache, info).status == 200);
}

TEST_CASE("POST /v1/pair: ask, poll, approved once, denied, expired, bad bodies") {
  Fixture f;
  CacheData cache;
  const ServerInfo info = infoFor(&f.pairing);
  CHECK(route(post("/v1/pair", "nonsense"), cache, info).status == 400);
  CHECK(route(post("/v1/pair", "{\"name\":3}"), cache, info).status == 400);
  CHECK(route(get("/v1/pair"), cache, info).status == 405);

  Request ask = post("/v1/pair", "{\"name\":\"Samsung SM-T380\",\"details\":\"Android 11\"}");
  ask.peer = "192.168.1.23";
  const Response pending = route(ask, cache, info);
  CHECK(pending.status == 202);
  CHECK(pending.body.find("\"status\":\"pending\"") != std::string::npos);
  const std::string id = f.pairing.pending()[0].id;
  CHECK(f.pairing.pending()[0].address == "192.168.1.23");
  const std::string pollBody = "{\"requestId\":\"" + id + "\"}";
  CHECK(route(post("/v1/pair", pollBody), cache, info).status == 202);

  f.pairing.approve(id, Access::write);
  const Response ok = route(post("/v1/pair", pollBody), cache, info);
  CHECK(ok.status == 200);
  CHECK(ok.body.find("\"status\":\"approved\"") != std::string::npos);
  CHECK(ok.body.find("\"token\":\"") != std::string::npos);
  CHECK(ok.body.find("\"access\":\"write\"") != std::string::npos);
  CHECK(ok.body.find("\"name\":\"Samsung SM-T380\"") != std::string::npos);
  CHECK(route(post("/v1/pair", pollBody), cache, info).status == 410);

  Request again = post("/v1/pair", "{\"name\":\"Phone\"}");
  again.peer = "192.168.1.30";
  route(again, cache, info);
  f.pairing.deny(f.pairing.pending()[0].id);
  const Response denied = route(again, cache, info);
  CHECK(denied.status == 403);
  CHECK(denied.body.find("\"denied\"") != std::string::npos);
}

TEST_CASE("a device that asks again after it was approved collects the approval, not a second request") {
  Fixture f;
  const PairOutcome first = f.pairing.request("Tab", "Android 9", "10.0.0.5");
  REQUIRE(f.pairing.approve(first.requestId, Access::write));
  // The device restarted its attempt and lost the request id.
  const PairOutcome again = f.pairing.request("Tab", "Android 9", "10.0.0.5");
  REQUIRE(again.state == PairOutcome::State::approved);
  CHECK(again.token.size() == 32);
  CHECK(again.access == Access::write);
  CHECK(f.pairing.valid(again.token));
  CHECK(f.pairing.pending().empty());
  CHECK(f.pairing.deviceCount() == 1);
  // Handed over once.
  CHECK(f.pairing.poll(first.requestId).state == PairOutcome::State::expired);
}
