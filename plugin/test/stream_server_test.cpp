#include <algorithm>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstring>
#include <functional>
#include <map>
#include <mutex>
#include <thread>

#include "civetweb.h"
#include "doctest.h"
#include "stream_server.h"
#include "test_util.h"

using namespace flightsim_aide;
using namespace std::chrono_literals;

namespace {

const char* kOnGround = "sim/flightmodel/failures/onground_any";

class FakeSource : public ValueSource {
 public:
  Resolution resolve(const std::string& name, int) override {
    Resolution r;
    if (name == kOnGround) {
      r.status = Resolution::Status::ok;
      r.handle = 1;
    }
    return r;
  }
  // A value that changes at every read, so the stream has something to send
  // (only changed values go out).
  double read(uint64_t) override { return ++reads; }
  std::atomic<int> reads{0};
};

CacheData cessna() {
  CacheData d;
  d.icao = "C172";
  d.description = "Cessna Skyhawk 172SP";
  d.aircraftPath = "Aircraft/Laminar Research/Cessna 172SP/Cessna_172SP.acf";
  d.hasChecklist = true;
  d.checklistPath = "Aircraft/Laminar Research/Cessna 172SP/clist.txt";
  d.checklistModified = 1761206400123;
  d.checklistSize = 267;
  d.checklistText = readFixture("checklist_sample.txt");
  return d;
}

// A WebSocket client over CivetWeb's own client API. [block] makes the data
// callback wait, which makes a reader that has stopped reading.
class WsClient {
 public:
  // [token] is sent as the device token.
  static std::unique_ptr<WsClient> connect(int port, const std::string& token = "") {
    std::unique_ptr<WsClient> c(new WsClient);
    char err[256] = "";
    // The client API takes no headers of its own. It writes the origin into an
    // `Origin:` line as it is, so the token's line can ride along behind it.
    const std::string origin = "test\r\nAuthorization: Bearer " + token;
    c->conn_ = mg_connect_websocket_client("127.0.0.1", port, 0, err, sizeof err, "/v1/stream",
                                           token.empty() ? nullptr : origin.c_str(), &WsClient::onData,
                                           &WsClient::onClose, c.get());
    if (c->conn_ == nullptr) return nullptr;
    return c;
  }

  ~WsClient() {
    release();
    if (conn_ != nullptr) mg_close_connection(conn_);
  }

  void send(const std::string& text) {
    mg_websocket_client_write(conn_, MG_WEBSOCKET_OPCODE_TEXT, text.data(), text.size());
  }

  // The first frame at or after index [from] that satisfies [pred], waiting up to [timeout].
  bool waitFor(const std::function<bool(const std::string&)>& pred, std::chrono::milliseconds timeout,
               std::string* found = nullptr, size_t from = 0) {
    std::unique_lock<std::mutex> lock(mutex_);
    size_t next = from;
    return cv_.wait_for(lock, timeout, [&] {
      for (; next < frames_.size(); ++next) {
        if (pred(frames_[next])) {
          if (found != nullptr) *found = frames_[next];
          return true;
        }
      }
      return false;
    });
  }

  bool waitForText(const std::string& needle, std::chrono::milliseconds timeout = 3000ms,
                   std::string* found = nullptr) {
    return waitFor([&](const std::string& f) { return f.find(needle) != std::string::npos; }, timeout,
                   found);
  }

  bool waitClosed(std::chrono::milliseconds timeout) {
    std::unique_lock<std::mutex> lock(mutex_);
    return cv_.wait_for(lock, timeout, [&] { return closed_; });
  }

  size_t frameCount() {
    std::lock_guard<std::mutex> lock(mutex_);
    return frames_.size();
  }

  std::vector<std::string> frames() {
    std::lock_guard<std::mutex> lock(mutex_);
    return frames_;
  }

  void setBlocking(bool block) {
    std::lock_guard<std::mutex> lock(mutex_);
    block_ = block;
    cv_.notify_all();
  }

  void release() { setBlocking(false); }

 private:
  WsClient() = default;

  static int onData(mg_connection*, int bits, char* data, size_t len, void* self) {
    WsClient* c = static_cast<WsClient*>(self);
    if ((bits & 0xF) != MG_WEBSOCKET_OPCODE_TEXT) return 1;
    std::unique_lock<std::mutex> lock(c->mutex_);
    c->frames_.emplace_back(data, len);
    c->cv_.notify_all();
    c->cv_.wait(lock, [&] { return !c->block_; });
    return 1;
  }

  static void onClose(const mg_connection*, void* self) {
    WsClient* c = static_cast<WsClient*>(self);
    std::lock_guard<std::mutex> lock(c->mutex_);
    c->closed_ = true;
    c->cv_.notify_all();
  }

  mg_connection* conn_ = nullptr;
  std::mutex mutex_;
  std::condition_variable cv_;
  std::vector<std::string> frames_;
  bool closed_ = false;
  bool block_ = false;
};

struct HttpResult {
  int status = 0;
  std::string body;
  std::string error;
};

HttpResult httpGet(int port, const std::string& path, const std::string& extraHeaders = "") {
  HttpResult r;
  char err[256] = "";
  mg_connection* c = mg_download("127.0.0.1", port, 0, err, sizeof err,
                                 "GET %s HTTP/1.1\r\nHost: 127.0.0.1\r\n%sConnection: close\r\n\r\n",
                                 path.c_str(), extraHeaders.c_str());
  if (c == nullptr) {
    r.error = err;
    return r;
  }
  r.status = mg_get_response_info(c)->status_code;
  char buf[4096];
  int n;
  while ((n = mg_read(c, buf, sizeof buf)) > 0) r.body.append(buf, static_cast<size_t>(n));
  mg_close_connection(c);
  return r;
}

HttpResult upgradeRequest(int port) {
  return httpGet(port, "/v1/stream",
                 "Upgrade: websocket\r\nSec-WebSocket-Version: 13\r\n"
                 "Sec-WebSocket-Key: AAAAAAAAAAAAAAAAAAAAAA==\r\n"
                 "Connection: Upgrade\r\n");
}

std::string sub(int id, const std::string& name, int hz) {
  return "{\"op\":\"subscribe\",\"id\":" + std::to_string(id) + ",\"name\":\"" + name +
         "\",\"hz\":" + std::to_string(hz) + "}";
}

struct Rig {
  Cache cache;
  FakeSource source;
  std::unique_ptr<Server> server;
  std::unique_ptr<TickThread> ticker;

  Rig() {
    cache.update(cessna());
    cache.setGeneration(12);
    ServerConfig config;
    config.bindAddress = "127.0.0.1";
    config.simVersion = "12.1.4";
    config.pluginVersion = "0.1.0";
    std::string error;
    server = Server::start(config, cache, &error);
    REQUIRE_MESSAGE(server != nullptr, error);
    ticker = std::make_unique<TickThread>(*server, source, 10ms);
  }

  ~Rig() {
    ticker->stop();
    server->stop();
  }

  int port() const { return server->port(); }
};

}  // namespace

TEST_CASE("http answers over a real socket") {
  Rig r;
  const HttpResult hello = httpGet(r.port(), "/v1/hello");
  CHECK(hello.status == 200);
  CHECK(hello.body.find("\"port\":" + std::to_string(r.port())) != std::string::npos);
  CHECK(httpGet(r.port(), "/v1/aircraft").body == readFixture("aircraft_with_checklist.json"));
  CHECK(httpGet(r.port(), "/v1/checklist").body == readFixture("checklist_sample.txt"));
  CHECK(httpGet(r.port(), "/v1/nothing").status == 404);
  CHECK(httpGet(r.port(), "/v1/stream").status == 400);
}

TEST_CASE("GET /v1/aircraft asks the sim thread to re-check the file first") {
  Rig r;
  r.cache.enableRefreshRequests();
  std::atomic<bool> stop{false};
  std::thread sim([&] {
    while (!stop) {
      if (const int64_t ticket = r.cache.pendingRefresh()) {
        CacheData d = cessna();
        d.checklistSize = 288;  // the file was edited on disk
        r.cache.update(d);
        r.cache.refreshServed(ticket);
      }
      std::this_thread::sleep_for(1ms);
    }
  });
  const HttpResult aircraft = httpGet(r.port(), "/v1/aircraft");
  stop = true;
  sim.join();
  CHECK(aircraft.body.find("\"checklistSize\":288") != std::string::npos);
}

TEST_CASE("GET /v1/hello does not wait for a refresh") {
  Rig r;
  r.cache.enableRefreshRequests();  // nobody serves it
  const auto start = std::chrono::steady_clock::now();
  CHECK(httpGet(r.port(), "/v1/hello").status == 200);
  CHECK(std::chrono::steady_clock::now() - start < 400ms);
}

TEST_CASE("subscribe over a real socket gets subscribed and values") {
  Rig r;
  auto c = WsClient::connect(r.port());
  REQUIRE(c != nullptr);
  c->send(sub(1, kOnGround, 10));
  CHECK(c->waitForText("{\"op\":\"subscribed\",\"id\":1}"));
  CHECK(c->waitForText("\"v\":{\"1\":"));  // the first value, whatever the fake counts up to
  CHECK(c->waitForText("{\"op\":\"pong\"}", 200ms) == false);
  c->send("{\"op\":\"ping\"}");
  CHECK(c->waitForText("{\"op\":\"pong\"}"));
}

TEST_CASE("unknown name gets unknown_name over the socket") {
  Rig r;
  auto c = WsClient::connect(r.port());
  REQUIRE(c != nullptr);
  c->send(sub(2, "no/such", 1));
  std::string frame;
  REQUIRE(c->waitForText("unknown_name", 3000ms, &frame));
  CHECK(frame.find("\"id\":2") != std::string::npos);
}

TEST_CASE("an idle client gets heartbeats") {
  Rig r;
  auto c = WsClient::connect(r.port());
  REQUIRE(c != nullptr);
  CHECK(c->waitForText("{\"op\":\"hb\"}", 2500ms));
}

TEST_CASE("fifth client is refused with 503") {
  Rig r;
  std::vector<std::unique_ptr<WsClient>> clients;
  for (int i = 0; i < 4; ++i) {
    clients.push_back(WsClient::connect(r.port()));
    REQUIRE(clients.back() != nullptr);
  }
  const HttpResult fifth = upgradeRequest(r.port());
  CHECK(fifth.status == 503);
  CHECK(fifth.body.find("\"error\":\"limit\"") != std::string::npos);

  // A closed client frees its slot.
  clients[0].reset();
  bool accepted = false;
  for (int i = 0; i < 50 && !accepted; ++i) {
    std::this_thread::sleep_for(100ms);
    auto again = WsClient::connect(r.port());
    if (again != nullptr) {
      accepted = true;
      clients.push_back(std::move(again));
    }
  }
  CHECK(accepted);
}

TEST_CASE("closing the client removes its subscriptions") {
  Rig r;
  auto c = WsClient::connect(r.port());
  REQUIRE(c != nullptr);
  c->send(sub(1, kOnGround, 10));
  REQUIRE(c->waitForText("subscribed"));
  CHECK(r.server->hub().requestedNames().size() == 1);
  c.reset();
  bool gone = false;
  for (int i = 0; i < 50 && !gone; ++i) {
    std::this_thread::sleep_for(100ms);
    gone = r.server->hub().requestedNames().empty() && r.server->hub().clientCount() == 0;
  }
  CHECK(gone);
}

TEST_CASE("http still answers while four stream clients are connected") {
  Rig r;
  std::vector<std::unique_ptr<WsClient>> clients;
  for (int i = 0; i < 4; ++i) {
    clients.push_back(WsClient::connect(r.port()));
    REQUIRE(clients.back() != nullptr);
    clients.back()->send(sub(1, kOnGround, 30));
  }
  for (int i = 0; i < 20; ++i) {
    CHECK(httpGet(r.port(), "/v1/hello").status == 200);
    CHECK(httpGet(r.port(), "/v1/checklist").body == readFixture("checklist_sample.txt"));
  }
}

TEST_CASE("a stalled reader does not block another client") {
  Rig r;
  // The stalled client subscribes to the maximum and then stops reading.
  auto stalled = WsClient::connect(r.port());
  REQUIRE(stalled != nullptr);
  for (int i = 1; i <= 1024; ++i) stalled->send(sub(i, kOnGround, 60));
  REQUIRE(stalled->waitForText("\"v\":{"));
  stalled->setBlocking(true);

  auto healthy = WsClient::connect(r.port());
  REQUIRE(healthy != nullptr);
  healthy->send(sub(1, kOnGround, 20));
  REQUIRE(healthy->waitForText("subscribed"));

  // Watch the healthy client for long enough that the stalled one's socket
  // buffers fill up and its writer blocks.
  const auto start = std::chrono::steady_clock::now();
  size_t seen = healthy->frameCount();
  auto lastProgress = start;
  std::chrono::milliseconds longestGap{0};
  while (std::chrono::steady_clock::now() - start < 9s) {
    std::this_thread::sleep_for(25ms);
    const size_t now = healthy->frameCount();
    const auto t = std::chrono::steady_clock::now();
    if (now != seen) {
      longestGap = std::max(longestGap, std::chrono::duration_cast<std::chrono::milliseconds>(t - lastProgress));
      lastProgress = t;
      seen = now;
    }
  }
  CHECK(longestGap < 400ms);
  // About 20 per second for 9 s on an idle machine. A slow CI runner gave 127,
  // so the bound is low; a blocked writer would give almost none.
  CHECK(seen > 90);
  stalled->release();
}

TEST_CASE("shutdown closes clients and joins all threads") {
  Cache cache;
  cache.update(cessna());
  FakeSource source;
  ServerConfig config;
  config.bindAddress = "127.0.0.1";
  std::string error;
  auto server = Server::start(config, cache, &error);
  REQUIRE(server != nullptr);
  auto ticker = std::make_unique<TickThread>(*server, source, 10ms);

  auto a = WsClient::connect(server->port());
  auto b = WsClient::connect(server->port());
  REQUIRE(a != nullptr);
  REQUIRE(b != nullptr);
  a->send(sub(1, kOnGround, 30));
  REQUIRE(a->waitForText("\"v\":{"));

  const auto start = std::chrono::steady_clock::now();
  ticker->stop();
  server->stop();
  CHECK(std::chrono::steady_clock::now() - start < 4s);
  CHECK(a->waitClosed(3000ms));
  CHECK(b->waitClosed(3000ms));
  CHECK(server->hub().clientCount() == 0);
  // The port is free again.
  const int port = server->port();
  server.reset();
  ServerConfig again = config;
  again.port = port;
  CHECK(Server::start(again, cache, &error) != nullptr);
}

TEST_CASE("a port that is taken is reported, not fatal") {
  Rig r;
  Cache cache;
  ServerConfig config;
  config.bindAddress = "127.0.0.1";
  config.port = r.port();
  std::string error;
  CHECK(Server::start(config, cache, &error) == nullptr);
  CHECK_FALSE(error.empty());
}

TEST_CASE("a quiet but responsive client is not closed") {
  Rig r;
  auto c = WsClient::connect(r.port());
  REQUIRE(c != nullptr);
  std::this_thread::sleep_for(1500ms);
  CHECK_FALSE(c->waitClosed(10ms));
  c->send("{\"op\":\"ping\"}");
  CHECK(c->waitForText("pong"));
}

namespace {

HttpResult httpPost(int port, const std::string& path, const std::string& body) {
  HttpResult r;
  char err[256] = "";
  mg_connection* c = mg_download("127.0.0.1", port, 0, err, sizeof err,
                                 "POST %s HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Type: application/json\r\n"
                                 "Content-Length: %d\r\nConnection: close\r\n\r\n%s",
                                 path.c_str(), static_cast<int>(body.size()), body.c_str());
  if (c == nullptr) {
    r.error = err;
    return r;
  }
  r.status = mg_get_response_info(c)->status_code;
  char buf[4096];
  int n;
  while ((n = mg_read(c, buf, sizeof buf)) > 0) r.body.append(buf, static_cast<size_t>(n));
  mg_close_connection(c);
  return r;
}

class RecordingChoice : public ChecklistChoice {
 public:
  Listing list() override { return Listing{{"alpha", "beta"}, "Plane X"}; }
  Outcome choose(const std::optional<std::string>& checklist, bool) override {
    std::lock_guard<std::mutex> lock(mutex);
    picks.push_back(checklist ? *checklist : std::string("(none)"));
    return checklist && *checklist != "alpha" && *checklist != "beta" ? Outcome::unknownChecklist : Outcome::ok;
  }
  std::mutex mutex;
  std::vector<std::string> picks;
};

}  // namespace

TEST_CASE("the checklist list and pick work over a real socket when a ChecklistChoice is given") {
  Cache cache;
  cache.update(cessna());
  RecordingChoice choice;
  ServerConfig config;
  config.bindAddress = "127.0.0.1";
  config.choice = &choice;
  std::string error;
  std::unique_ptr<Server> server = Server::start(config, cache, &error);
  REQUIRE_MESSAGE(server != nullptr, error);

  const HttpResult list = httpGet(server->port(), "/v1/checklists");
  CHECK(list.status == 200);
  CHECK(list.body == "{\"checklists\":[\"alpha\",\"beta\"],\"title\":\"Plane X\"}");

  const HttpResult ok = httpPost(server->port(), "/v1/checklist-choice", "{\"checklist\":\"beta\"}");
  CHECK(ok.status == 200);
  CHECK(ok.body == "{\"ok\":true}");
  CHECK(httpPost(server->port(), "/v1/checklist-choice", "{\"checklist\":null}").status == 200);
  CHECK(httpPost(server->port(), "/v1/checklist-choice", "{\"checklist\":\"nope\"}").status == 404);
  CHECK(httpPost(server->port(), "/v1/checklist-choice", "not json").status == 400);
  CHECK(httpPost(server->port(), "/v1/checklist-choice", std::string(2000, 'x')).status == 413);
  CHECK(httpGet(server->port(), "/v1/checklist-choice").status == 405);
  {
    std::lock_guard<std::mutex> lock(choice.mutex);
    CHECK(choice.picks == std::vector<std::string>{"beta", "(none)", "nope"});
  }
  server->stop();
}

TEST_CASE("without a ChecklistChoice the two extra paths are 404 over a real socket") {
  Rig r;
  CHECK(httpGet(r.port(), "/v1/checklists").status == 404);
  CHECK(httpPost(r.port(), "/v1/checklist-choice", "{\"checklist\":\"a\"}").status == 404);
}

TEST_CASE("the diagnostics see requests, a stream client and its close") {
  Cache cache;
  cache.update(cessna());
  FakeSource source;
  Diagnostics diag;
  ServerConfig config;
  config.bindAddress = "127.0.0.1";
  config.diagnostics = &diag;
  std::string error;
  auto server = Server::start(config, cache, &error);
  REQUIRE_MESSAGE(server != nullptr, error);
  TickThread ticker(*server, source, 10ms);

  CHECK(httpGet(server->port(), "/v1/hello").status == 200);
  CHECK(httpGet(server->port(), "/v1/nothing").status == 404);
  const HttpResult d = httpGet(server->port(), "/v1/diag");
  CHECK(d.status == 200);
  CHECK(d.body.find("\"requests\":2") != std::string::npos);  // the call itself is recorded after it answers
  CHECK(d.body.find("\"byStatus\":{\"200\":1,\"404\":1}") != std::string::npos);

  {
    auto client = WsClient::connect(server->port());
    REQUIRE(client != nullptr);
    bool seen = false;
    for (int i = 0; i < 50 && !seen; ++i) {
      std::this_thread::sleep_for(50ms);
      seen = diag.statusText("", "").find("stream clients: 1 open") != std::string::npos;
    }
    CHECK(seen);
    CHECK(diag.statusText("", "").find("from 127.0.0.1") != std::string::npos);
  }
  bool closed = false;
  for (int i = 0; i < 50 && !closed; ++i) {
    std::this_thread::sleep_for(50ms);
    closed = diag.statusText("", "").find("stream clients: 0 open, 1 opened, 1 closed") != std::string::npos;
  }
  CHECK(closed);
  ticker.stop();
  server->stop();
}

TEST_CASE("a connection the address filter refuses is counted") {
  Cache cache;
  Diagnostics diag;
  ServerConfig config;
  config.bindAddress = "127.0.0.1";
  config.diagnostics = &diag;
  config.accessControlList = "-0.0.0.0/0,+10.0.0.0/8,+192.168.0.0/16";  // loopback left out
  std::string error;
  auto server = Server::start(config, cache, &error);
  REQUIRE_MESSAGE(server != nullptr, error);
  CHECK(httpGet(server->port(), "/v1/hello").status != 200);
  bool counted = false;
  for (int i = 0; i < 50 && !counted; ++i) {
    std::this_thread::sleep_for(50ms);
    counted = diag.statusText("", "").find("refused connections: 1") != std::string::npos ||
              diag.statusText("", "").find("refused connections: 2") != std::string::npos;
  }
  CHECK(counted);
  CHECK(diag.statusText("", "").find("is not allowed to connect") != std::string::npos);
  server->stop();
}

TEST_CASE("pairing over a real socket: no token is refused, the stream and http need a paired token") {
  Cache cache;
  cache.update(cessna());
  cache.setGeneration(12);
  FakeSource source;
  int64_t now = 1000;
  Pairing pairing([&now] { return now; });
  const PairOutcome ask = pairing.request("Tab", "", "127.0.0.1");
  REQUIRE(pairing.approve(ask.requestId, Access::read));
  const PairOutcome device = pairing.poll(ask.requestId);
  REQUIRE(device.state == PairOutcome::State::approved);
  ServerConfig config;
  config.bindAddress = "127.0.0.1";
  config.pairing = &pairing;
  std::string error;
  auto server = Server::start(config, cache, &error);
  REQUIRE_MESSAGE(server != nullptr, error);
  TickThread ticker(*server, source, 10ms);

  CHECK(httpGet(server->port(), "/v1/hello").status == 200);
  const HttpResult plain = httpGet(server->port(), "/v1/aircraft");
  CHECK(plain.status == 401);
  CHECK(plain.body.find("\"error\":\"unauthorized\"") != std::string::npos);
  const std::string auth = "Authorization: Bearer " + device.token + "\r\n";
  CHECK(httpGet(server->port(), "/v1/aircraft", auth).status == 200);
  CHECK(httpGet(server->port(), "/v1/aircraft", "Authorization: Bearer " + std::string(32, '0') + "\r\n").status == 401);

  const std::string upgrade =
      "Upgrade: websocket\r\nSec-WebSocket-Version: 13\r\n"
      "Sec-WebSocket-Key: AAAAAAAAAAAAAAAAAAAAAA==\r\nConnection: Upgrade\r\n";
  CHECK(httpGet(server->port(), "/v1/stream", upgrade).status == 401);
  CHECK(httpGet(server->port(), "/v1/stream", upgrade + auth).status == 101);
  ticker.stop();
  server->stop();
}

TEST_CASE("forgetting a device closes its open stream") {
  Cache cache;
  cache.update(cessna());
  FakeSource source;
  int64_t now = 1000;
  Pairing pairing([&now] { return now; });
  const PairOutcome ask = pairing.request("Tab", "", "127.0.0.1");
  REQUIRE(pairing.approve(ask.requestId, Access::read));
  const PairOutcome device = pairing.poll(ask.requestId);
  ServerConfig config;
  config.bindAddress = "127.0.0.1";
  config.pairing = &pairing;
  std::string error;
  auto server = Server::start(config, cache, &error);
  REQUIRE_MESSAGE(server != nullptr, error);
  TickThread ticker(*server, source, 10ms);

  auto client = WsClient::connect(server->port(), device.token);
  REQUIRE(client != nullptr);
  client->send(sub(1, kOnGround, 30));
  REQUIRE(client->waitForText("\"v\":{"));
  pairing.forgetAll();
  CHECK(client->waitClosed(3000ms));
  ticker.stop();
  server->stop();
}
