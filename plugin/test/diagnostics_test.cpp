#include <string>
#include <vector>

#include "diagnostics.h"
#include "doctest.h"

using namespace flightsim_aide;

namespace {

struct Rig {
  std::vector<std::string> lines;
  int64_t clock = 1000000;
  Diagnostics diag{[this](const std::string& s) { lines.push_back(s); }, [this] { return clock; }};

  bool logged(const std::string& part) const {
    for (const auto& l : lines) {
      if (l.find(part) != std::string::npos) return true;
    }
    return false;
  }
  size_t count(const std::string& part) const {
    size_t n = 0;
    for (const auto& l : lines) {
      if (l.find(part) != std::string::npos) ++n;
    }
    return n;
  }
};

}  // namespace

TEST_CASE("a fresh status says the server is not listening and nothing was seen") {
  Rig r;
  const std::string t = r.diag.statusText("head", "net\n");
  CHECK(t.find("head\n") == 0);
  CHECK(t.find("server: NOT listening") != std::string::npos);
  CHECK(t.find("requests: 0") != std::string::npos);
  CHECK(t.find("last request: none") != std::string::npos);
  CHECK(t.find("clients seen: none") != std::string::npos);
  CHECK(t.find("net\n") == t.size() - 4);
}

TEST_CASE("a bind that works and one that fails are both recorded") {
  Rig r;
  r.diag.onBindAttempt("0.0.0.0", 18086, false, "port in use");
  CHECK(r.logged("could not listen on 0.0.0.0:18086 (port in use)"));
  CHECK(r.diag.statusText("", "").find("NOT listening (last error: port in use)") != std::string::npos);
  r.diag.onBindAttempt("0.0.0.0", 18087, true, "");
  CHECK(r.logged("listening on 0.0.0.0:18087"));
  r.clock += 5000;
  const std::string t = r.diag.statusText("", "");
  CHECK(t.find("server: listening on 0.0.0.0:18087, up since 5 s ago") != std::string::npos);
  CHECK(r.diag.statusJson().find("\"listening\":true") != std::string::npos);
  CHECK(r.diag.statusJson().find("\"bindFailures\":1") != std::string::npos);
}

TEST_CASE("requests are counted by status and by peer") {
  Rig r;
  r.diag.onRequest("192.168.50.20", "GET", "/v1/hello", 200);
  r.clock += 2000;
  r.diag.onRequest("192.168.50.20", "GET", "/v1/aircraft?x=1", 200);
  r.diag.onRequest("192.168.50.31", "GET", "/v1/nothing", 404);
  const std::string t = r.diag.statusText("", "");
  CHECK(t.find("requests: 3 (200: 2, 404: 1)") != std::string::npos);
  CHECK(t.find("last request: 0 s ago from 192.168.50.31 GET /v1/nothing -> 404") != std::string::npos);
  CHECK(t.find("192.168.50.20: 2 requests") != std::string::npos);
  CHECK(t.find("192.168.50.31: 1 requests") != std::string::npos);
  const std::string j = r.diag.statusJson();
  CHECK(j.find("\"requests\":3") != std::string::npos);
  CHECK(j.find("\"byStatus\":{\"200\":2,\"404\":1}") != std::string::npos);
  CHECK(j.find("\"peer\":\"192.168.50.31\"") != std::string::npos);
}

TEST_CASE("only the first request of a peer is logged unless verbose is on") {
  Rig r;
  r.diag.onRequest("192.168.50.20", "GET", "/v1/hello", 200);
  r.diag.onRequest("192.168.50.20", "GET", "/v1/hello", 200);
  CHECK(r.count("first request from 192.168.50.20: GET /v1/hello -> 200") == 1);
  CHECK(r.lines.size() == 1);
  r.diag.setVerbose(true);
  CHECK(r.diag.verbose());
  r.diag.onRequest("192.168.50.20", "GET", "/v1/aircraft", 200);
  CHECK(r.count("request from 192.168.50.20: GET /v1/aircraft -> 200") == 1);
  CHECK(r.diag.statusText("", "").find("verbose connection log: on") != std::string::npos);
}

TEST_CASE("the query string is not logged and control characters are cleaned") {
  Rig r;
  r.diag.onRequest("10.0.0.2", "GET", "/v1/x?secret=1", 404);
  CHECK(r.lines.back().find("secret") == std::string::npos);
  r.diag.onRequest("10.0.0.3", "GET", std::string("/a\nb"), 404);
  CHECK(r.lines.back().find('\n') == std::string::npos);
}

TEST_CASE("at most 32 peers are kept, the oldest goes first") {
  Rig r;
  for (int i = 0; i < 40; ++i) {
    r.clock += 1000;
    r.diag.onRequest("10.0.0." + std::to_string(i), "GET", "/v1/hello", 200);
  }
  const std::string j = r.diag.statusJson();
  CHECK(j.find("\"peer\":\"10.0.0.39\"") != std::string::npos);
  CHECK(j.find("\"peer\":\"10.0.0.0\"") == std::string::npos);
  CHECK(r.diag.statusText("", "").find("requests: 40") != std::string::npos);
}

TEST_CASE("refused connections are counted, and logged at most every 5 seconds") {
  Rig r;
  r.diag.onRefused("X: 8.8.8.8 is not allowed to connect");
  r.diag.onRefused("X: 8.8.4.4 is not allowed to connect");
  r.diag.onRefused("X: 1.1.1.1 is not allowed to connect");
  CHECK(r.count("refused a connection") == 1);
  r.clock += 5000;
  r.diag.onRefused("X: 9.9.9.9 is not allowed to connect");
  CHECK(r.count("refused a connection") == 2);
  CHECK(r.logged("2 more since the last line"));
  const std::string t = r.diag.statusText("", "");
  CHECK(t.find("refused connections: 4 (last 0 s ago: X: 9.9.9.9 is not allowed to connect)") != std::string::npos);
}

TEST_CASE("other server messages are counted and rate limited") {
  Rig r;
  r.diag.onServerMessage("socket error 10054");
  r.diag.onServerMessage("socket error 10054");
  CHECK(r.count("server message: socket error 10054") == 1);
  CHECK(r.diag.statusText("", "").find("server messages: 2 (last 0 s ago: socket error 10054)") != std::string::npos);
}

TEST_CASE("stream clients are listed while open and counted when they close") {
  Rig r;
  r.diag.onStreamOpen(3, "192.168.50.20");
  r.diag.onStreamOpen(4, "192.168.50.31");
  r.clock += 40000;
  std::string t = r.diag.statusText("", "");
  CHECK(t.find("stream clients: 2 open, 2 opened, 0 closed, 0 turned away") != std::string::npos);
  CHECK(t.find("stream 3 from 192.168.50.20, open 40 s") != std::string::npos);
  r.diag.onStreamClose(3);
  r.diag.onStreamClose(3);  // closing twice counts once
  r.diag.onStreamRefused("192.168.50.99");
  t = r.diag.statusText("", "");
  CHECK(t.find("stream clients: 1 open, 2 opened, 1 closed, 1 turned away") != std::string::npos);
  CHECK(r.logged("stream client 3 from 192.168.50.20 closed after 40 s"));
  CHECK(r.logged("turned away"));
}

TEST_CASE("stopping the server clears the open stream list and reset zeroes the counters") {
  Rig r;
  r.diag.onBindAttempt("0.0.0.0", 18086, true, "");
  r.diag.onStreamOpen(1, "10.0.0.2");
  r.diag.onRequest("10.0.0.2", "GET", "/v1/hello", 200);
  r.diag.onRefused("X");
  r.diag.onServerStopped();
  CHECK(r.diag.statusText("", "").find("stream clients: 0 open") != std::string::npos);
  CHECK(r.diag.statusText("", "").find("NOT listening") != std::string::npos);
  r.diag.reset();
  const std::string t = r.diag.statusText("", "");
  CHECK(t.find("requests: 0") != std::string::npos);
  CHECK(t.find("refused connections: 0") != std::string::npos);
  CHECK(t.find("clients seen: none") != std::string::npos);
}

TEST_CASE("the json is one object with the expected keys") {
  Rig r;
  const std::string j = r.diag.statusJson();
  CHECK(j.front() == '{');
  CHECK(j.back() == '}');
  for (const char* key : {"\"listening\"", "\"requests\"", "\"byStatus\"", "\"refused\"", "\"stream\"", "\"clients\"",
                          "\"verbose\""}) {
    CHECK(j.find(key) != std::string::npos);
  }
}

TEST_CASE("the change count moves on every event and on nothing else") {
  Rig r;
  const uint64_t start = r.diag.changes();
  r.diag.statusText("", "");
  r.diag.statusJson();
  CHECK(r.diag.changes() == start);  // reading changes nothing
  uint64_t last = start;
  auto moved = [&] {
    const bool m = r.diag.changes() > last;
    last = r.diag.changes();
    return m;
  };
  r.diag.onBindAttempt("0.0.0.0", 18086, true, "");
  CHECK(moved());
  r.diag.onRequest("10.0.0.2", "GET", "/v1/hello", 200);
  CHECK(moved());
  r.diag.onRefused("X");
  CHECK(moved());
  r.diag.onServerMessage("m");
  CHECK(moved());
  r.diag.onStreamOpen(1, "10.0.0.2");
  CHECK(moved());
  r.diag.onStreamClose(1);
  CHECK(moved());
  r.diag.onStreamClose(1);  // already closed: nothing happened
  CHECK_FALSE(moved());
  r.diag.onStreamRefused("10.0.0.3");
  CHECK(moved());
  r.diag.setVerbose(true);
  CHECK(moved());
  r.diag.reset();
  CHECK(moved());
  r.diag.onServerStopped();
  CHECK(moved());
}
