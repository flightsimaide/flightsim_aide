#include <cmath>
#include <atomic>
#include <map>
#include <set>
#include <thread>
#include <tuple>

#include "doctest.h"
#include "stream_hub.h"

using namespace flightsim_aide;
using std::chrono::milliseconds;
using std::chrono::seconds;

namespace {

const char* kOnGround = "sim/flightmodel/failures/onground_any";
const char* kRunning = "sim/time/total_running_time_sec";

Instant ms(int64_t v) { return std::chrono::duration_cast<Instant>(milliseconds(v)); }

// A scripted sim. Records which thread called it, so a test can prove that
// only tick() ever does.
class FakeSource : public ValueSource {
 public:
  FakeSource() : owner(std::this_thread::get_id()) {}

  Resolution resolve(const std::string& base, int index) override {
    check();
    const std::string name = index < 0 ? base : base + "[" + std::to_string(index) + "]";
    ++resolveCount[name];
    Resolution r;
    if (index >= 0) {
      if (arrays.count(base) == 0) return r;  // unknown
      r.status = Resolution::Status::ok;
      r.handle = std::hash<std::string>()(name);
      byHandle[r.handle] = name;
      elements[r.handle] = {base, index};
      return r;
    }
    if (unsupported.count(base) != 0 || arrays.count(base) != 0) {
      r.status = Resolution::Status::unsupported;
    } else if (values.count(base) != 0) {
      r.status = Resolution::Status::ok;
      r.handle = std::hash<std::string>()(name);
      byHandle[r.handle] = name;
    }
    return r;
  }

  Resolution resolveRange(const std::string& base, int first, int last) override {
    check();
    Resolution r;
    if (arrays.count(base) == 0) return r;  // unknown
    r.status = Resolution::Status::ok;
    r.handle = std::hash<std::string>()(base + "[" + std::to_string(first) + ".." + std::to_string(last) + "]");
    ranges[r.handle] = {base, first, last};
    ++rangeResolves;
    return r;
  }

  Resolution resolveBit(const std::string& base, int index, int bit) override {
    check();
    Resolution r;
    if (byteData.count(base) == 0) return r;  // unknown
    r.status = Resolution::Status::ok;
    r.handle = std::hash<std::string>()(base + "[" + std::to_string(index) + "]." + std::to_string(bit));
    bits[r.handle] = {base, index, bit};
    return r;
  }

  void readRange(uint64_t handle, std::vector<double>& out) override {
    check();
    out.clear();
    ++rangeReads;
    const auto& [base, first, last] = ranges.at(handle);
    const auto& list = arrays.at(base);
    for (int i = first; i <= last && static_cast<size_t>(i) < list.size(); ++i) {
      out.push_back(list[static_cast<size_t>(i)]);
    }
  }

  double read(uint64_t handle) override {
    check();
    const auto b = bits.find(handle);
    if (b != bits.end()) {
      const auto& [base, index, bit] = b->second;
      const auto& list = arrays.at(base);
      const size_t i = static_cast<size_t>(index);
      return i < list.size() ? static_cast<double>((static_cast<int>(list[i]) >> bit) & 1) : std::nan("");
    }
    const std::string& name = byHandle.at(handle);
    ++readCount[name];
    if (changing) values[name] += 1;  // a new value at every read
    const auto e = elements.find(handle);
    if (e != elements.end()) {
      const auto& list = arrays.at(e->second.first);
      const size_t i = static_cast<size_t>(e->second.second);
      return i < list.size() ? list[i] : std::nan("");
    }
    return values.at(name);
  }

  // Writes and commands (plugin/PROTOCOL.md section 12).
  struct Written {
    std::string base;
    int index;
    double value;
  };
  std::vector<Written> written;
  std::vector<std::pair<std::string, CommandPhase>> commandsRun;
  std::set<std::string> readOnly{"ro/dataref"};
  std::set<std::string> knownCommands{"cmd/a", "cmd/b"};

  WriteStatus write(const std::string& base, int index, double value) override {
    check();
    if (readOnly.count(base) != 0) return WriteStatus::unsupported;
    if (values.count(base) == 0 && arrays.count(base) == 0) return WriteStatus::unknown;
    written.push_back({base, index, value});
    return WriteStatus::ok;
  }

  WriteStatus command(const std::string& name, CommandPhase phase) override {
    check();
    if (knownCommands.count(name) == 0) return WriteStatus::unknown;
    commandsRun.emplace_back(name, phase);
    return WriteStatus::ok;
  }

  bool changing = false;
  std::map<std::string, double> values{{kOnGround, 1}, {kRunning, 100.5}};
  std::map<std::string, std::vector<double>> arrays{
      {"arr/float", {0.25, 0.5}}, {"arr/int", {3, 0}}, {"data/bytes", {4, 2, 160, 2}}};
  std::set<std::string> byteData{"data/bytes"};
  std::map<uint64_t, std::tuple<std::string, int, int>> bits;
  std::map<uint64_t, std::pair<std::string, int>> elements;
  std::map<uint64_t, std::tuple<std::string, int, int>> ranges;
  int rangeResolves = 0;
  int rangeReads = 0;
  std::set<std::string> unsupported{"array/dataref"};
  std::map<std::string, int> resolveCount;
  std::map<std::string, int> readCount;
  std::map<uint64_t, std::string> byHandle;
  std::thread::id owner;
  std::atomic<int> wrongThread{0};

 private:
  void check() {
    if (std::this_thread::get_id() != owner) ++wrongThread;
  }
};

struct Rig {
  StreamHub hub;
  FakeSource source;
  int64_t generation = 12;
  Instant now{0};

  void tick() { hub.tick(source, generation, now, 1761206400000 + now.count() / 1000000); }
  void advance(int64_t millis) { now += ms(millis); }
};

int count(const std::vector<std::string>& frames, const std::string& op) {
  int n = 0;
  for (const std::string& f : frames) {
    if (f.find("\"op\":\"" + op + "\"") != std::string::npos) ++n;
  }
  return n;
}

std::string sub(int id, const std::string& name, int hz) {
  return "{\"op\":\"subscribe\",\"id\":" + std::to_string(id) + ",\"name\":\"" + name +
         "\",\"hz\":" + std::to_string(hz) + "}";
}

// Plays the hub for [total] ms with the sim ticking and the sender collecting
// every 10 ms; returns every frame sent to [client].
std::vector<std::string> run(Rig& r, StreamHub::ClientId client, int total, int step = 10) {
  std::vector<std::string> out;
  for (int t = 0; t < total; t += step) {
    r.tick();
    const auto o = r.hub.collectOutgoing(client, r.now);
    out.insert(out.end(), o.frames.begin(), o.frames.end());
    r.advance(step);
  }
  return out;
}

}  // namespace

TEST_CASE("subscribe is answered at the next tick") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, kOnGround, 2), r.now);
  CHECK(r.hub.collectOutgoing(c, r.now).frames.empty());  // nothing before the tick
  r.tick();
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  REQUIRE(frames.size() == 2);
  CHECK(frames[0] == "{\"op\":\"subscribed\",\"id\":1}");
  CHECK(frames[1].find("\"v\":{\"1\":1}") != std::string::npos);  // the first value follows at once
}

TEST_CASE("unknown name gets unknown_name") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(2, "no/such", 1), r.now);
  r.tick();
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  REQUIRE(frames.size() == 1);
  CHECK(frames[0].find("\"id\":2") != std::string::npos);
  CHECK(frames[0].find("\"code\":\"unknown_name\"") != std::string::npos);
  CHECK(count(run(r, c, 3000), "values") == 0);
  CHECK(r.hub.requestedNames().empty());
}

TEST_CASE("array dataref gets unsupported") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(3, "array/dataref", 1), r.now);
  r.tick();
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  REQUIRE(frames.size() == 1);
  CHECK(frames[0].find("\"code\":\"unsupported\"") != std::string::npos);
}

TEST_CASE("known name gets values at the requested rate (fake clock)") {
  Rig r;
  r.source.changing = true;  // only changed values are sent
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, kOnGround, 2), r.now);
  const auto frames = run(r, c, 2000);
  CHECK(count(frames, "subscribed") == 1);
  CHECK(count(frames, "values") == 4);  // at 0, 500, 1000 and 1500 ms
  CHECK(frames[0] == "{\"op\":\"subscribed\",\"id\":1}");
}

TEST_CASE("values frames carry t, the id as a string and the value") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, kOnGround, 1), r.now);
  r.hub.onClientMessage(c, sub(2, kRunning, 1), r.now);
  r.tick();
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  REQUIRE(frames.size() == 3);
  CHECK(frames[2] == "{\"op\":\"values\",\"t\":1761206400000,\"v\":{\"1\":1,\"2\":100.5}}");
}

TEST_CASE("generation is delivered at subscribe and at every change") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, kGenerationSignal, 1), r.now);
  r.tick();
  auto frames = r.hub.collectOutgoing(c, r.now).frames;
  REQUIRE(frames.size() == 2);
  CHECK(frames[1].find("\"v\":{\"1\":12}") != std::string::npos);

  // 10 ms later, far before the 1 s period: the change goes out at once.
  r.advance(10);
  r.generation = 13;
  r.tick();
  frames = r.hub.collectOutgoing(c, r.now).frames;
  REQUIRE(frames.size() == 1);
  CHECK(frames[0].find("\"v\":{\"1\":13}") != std::string::npos);

  // No change: nothing more until the period is due.
  r.advance(10);
  r.tick();
  CHECK(r.hub.collectOutgoing(c, r.now).frames.empty());
  // The reserved name never reaches the sim.
  CHECK(r.source.resolveCount.count(kGenerationSignal) == 0);
}

TEST_CASE("unsubscribe stops values") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, kOnGround, 10), r.now);
  CHECK(count(run(r, c, 300), "values") > 0);
  r.hub.onClientMessage(c, "{\"op\":\"unsubscribe\",\"id\":1}", r.now);
  run(r, c, 20);  // lets the unsubscribe through
  CHECK(count(run(r, c, 3000), "values") == 0);
}

TEST_CASE("idle client gets hb about once a second") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  const auto frames = run(r, c, 3500);
  CHECK(count(frames, "hb") == 3);  // at 1000, 2000 and 3000 ms
  CHECK(count(frames, "values") == 0);
}

TEST_CASE("values frames count as activity for the heartbeat") {
  Rig r;
  r.source.changing = true;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, kOnGround, 5), r.now);
  CHECK(count(run(r, c, 3000), "hb") == 0);
}

TEST_CASE("closing a client removes its subscriptions") {
  Rig r;
  const auto a = r.hub.connect(r.now).value();
  const auto b = r.hub.connect(r.now).value();
  r.hub.onClientMessage(a, sub(1, kOnGround, 5), r.now);
  r.hub.onClientMessage(b, sub(1, kRunning, 5), r.now);
  r.tick();
  CHECK(r.hub.requestedNames() == std::set<std::string>{kOnGround, kRunning});
  r.hub.disconnect(a);
  CHECK(r.hub.requestedNames() == std::set<std::string>{kRunning});
  CHECK(r.hub.clientCount() == 1);
  r.source.readCount.clear();
  r.advance(10);
  r.tick();
  CHECK(r.source.readCount.count(kOnGround) == 0);
  CHECK(r.hub.collectOutgoing(a, r.now).close);  // a closed client is unknown
}

TEST_CASE("names nobody subscribed to are never read") {
  Rig r;
  r.source.values["unused/name"] = 5;
  const auto c = r.hub.connect(r.now).value();
  run(r, c, 500);  // no subscriptions at all
  CHECK(r.source.readCount.empty());
  r.hub.onClientMessage(c, sub(1, kOnGround, 10), r.now);
  run(r, c, 500);
  CHECK(r.source.readCount.count(kOnGround) == 1);
  CHECK(r.source.readCount.count("unused/name") == 0);
  CHECK(r.source.resolveCount.count("unused/name") == 0);
  r.hub.onClientMessage(c, "{\"op\":\"unsubscribe\",\"id\":1}", r.now);
  run(r, c, 20);
  r.source.readCount.clear();
  run(r, c, 500);
  CHECK(r.source.readCount.empty());
}

TEST_CASE("ValueSource is only called from tick (the fake asserts the thread)") {
  Rig r;
  std::atomic<bool> stop{false};
  std::thread server([&] {
    int n = 0;
    while (!stop) {
      if (auto c = r.hub.connect(ms(n))) {
        r.hub.onClientMessage(*c, sub(1, kOnGround, 30), ms(n));
        r.hub.onClientMessage(*c, "{\"op\":\"ping\"}", ms(n));
        r.hub.onClientMessage(*c, "garbage", ms(n));
        r.hub.collectOutgoing(*c, ms(n));
        r.hub.disconnect(*c);
      }
      ++n;
    }
  });
  std::thread sender([&] {
    const auto c = r.hub.connect(ms(0));
    int n = 0;
    while (!stop) r.hub.collectOutgoing(c.value_or(0), ms(n++));
  });
  for (int i = 0; i < 2000; ++i) {
    r.advance(1);
    r.tick();
  }
  stop = true;
  server.join();
  sender.join();
  CHECK(r.source.wrongThread == 0);
  CHECK(r.source.resolveCount.size() >= 1);  // the sim thread did get calls
}

TEST_CASE("two clients get independent rates") {
  Rig r;
  r.source.changing = true;
  const auto a = r.hub.connect(r.now).value();
  const auto b = r.hub.connect(r.now).value();
  r.hub.onClientMessage(a, sub(1, kOnGround, 2), r.now);
  r.hub.onClientMessage(b, sub(1, kOnGround, 10), r.now);
  std::vector<std::string> fa, fb;
  for (int t = 0; t < 2000; t += 10) {
    r.tick();
    const auto oa = r.hub.collectOutgoing(a, r.now).frames;
    const auto ob = r.hub.collectOutgoing(b, r.now).frames;
    fa.insert(fa.end(), oa.begin(), oa.end());
    fb.insert(fb.end(), ob.begin(), ob.end());
    r.advance(10);
  }
  CHECK(count(fa, "values") == 4);
  CHECK(count(fb, "values") == 20);
}

TEST_CASE("silent client is closed after 15 s") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.advance(4900);
  CHECK_FALSE(r.hub.collectOutgoing(c, r.now).sendPing);
  r.advance(100);  // 5 s
  CHECK(r.hub.collectOutgoing(c, r.now).sendPing);
  r.advance(1000);
  CHECK_FALSE(r.hub.collectOutgoing(c, r.now).sendPing);  // not again at once
  r.advance(8900);  // 14.9 s
  CHECK_FALSE(r.hub.collectOutgoing(c, r.now).close);
  r.advance(100);  // 15 s
  CHECK(r.hub.collectOutgoing(c, r.now).close);
}

TEST_CASE("a client that answers its ping is not closed") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.advance(10000);
  r.hub.onClientActivity(c, r.now);  // a WebSocket pong
  r.advance(14000);                  // 24 s after connect, 14 s after the pong
  CHECK_FALSE(r.hub.collectOutgoing(c, r.now).close);
  r.advance(1000);
  CHECK(r.hub.collectOutgoing(c, r.now).close);
}

TEST_CASE("any message counts as a sign of life") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.advance(14000);
  r.hub.onClientMessage(c, "{\"op\":\"ping\"}", r.now);
  r.advance(14000);
  CHECK_FALSE(r.hub.collectOutgoing(c, r.now).close);
}

TEST_CASE("fifth client is refused and a closed one frees its slot") {
  Rig r;
  std::vector<StreamHub::ClientId> ids;
  for (int i = 0; i < 4; ++i) ids.push_back(r.hub.connect(r.now).value());
  CHECK_FALSE(r.hub.connect(r.now).has_value());
  r.hub.disconnect(ids[1]);
  CHECK(r.hub.connect(r.now).has_value());
}

TEST_CASE("ping, bad requests and set are answered without a tick") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, "{\"op\":\"ping\"}", r.now);
  r.hub.onClientMessage(c, "this is not json", r.now);
  r.hub.onClientMessage(c, sub(4, kOnGround, 61), r.now);
  r.hub.onClientMessage(c, "{\"op\":\"set\",\"id\":7,\"name\":\"a\",\"value\":0}", r.now);
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  REQUIRE(frames.size() == 4);
  CHECK(frames[0] == "{\"op\":\"pong\"}");
  CHECK(frames[1].find("\"code\":\"bad_request\"") != std::string::npos);
  CHECK(frames[1].find("\"id\"") == std::string::npos);
  CHECK(frames[2].find("\"id\":4") != std::string::npos);
  CHECK(frames[2].find("\"code\":\"bad_request\"") != std::string::npos);
  CHECK(frames[3].find("\"id\":7") != std::string::npos);
  CHECK(frames[3].find("\"code\":\"unsupported\"") != std::string::npos);
}

TEST_CASE("the 1025th subscription is over the limit") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  for (int i = 1; i <= 1025; ++i) r.hub.onClientMessage(c, sub(i, kOnGround, 1), r.now);
  r.tick();
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  CHECK(count(frames, "subscribed") == 1024);
  CHECK(count(frames, "error") == 1);
  bool found = false;
  for (const auto& f : frames) {
    if (f.find("\"code\":\"limit\"") != std::string::npos) {
      found = f.find("\"id\":1025") != std::string::npos;
    }
  }
  CHECK(found);
  // Replacing an existing id does not count against the limit.
  r.hub.onClientMessage(c, sub(1, kOnGround, 2), r.now);
  r.advance(10);
  r.tick();
  CHECK(count(r.hub.collectOutgoing(c, r.now).frames, "error") == 0);
}

TEST_CASE("a repeated id replaces the subscription") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, kOnGround, 1), r.now);
  r.tick();
  r.hub.collectOutgoing(c, r.now);
  r.advance(10);
  r.hub.onClientMessage(c, sub(1, kRunning, 1), r.now);
  r.tick();
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  CHECK(r.hub.requestedNames() == std::set<std::string>{kRunning});
  REQUIRE(frames.size() == 2);
  CHECK(frames[1].find("\"v\":{\"1\":100.5}") != std::string::npos);
}

TEST_CASE("a client that never reads is closed instead of growing without bound") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  for (int i = 0; i < 2500; ++i) r.hub.onClientMessage(c, "{\"op\":\"ping\"}", r.now);
  CHECK(r.hub.collectOutgoing(c, r.now).close);
}

TEST_CASE("a non-finite value is sent as null") {
  Rig r;
  r.source.values["bad/value"] = std::nan("");
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, "bad/value", 1), r.now);
  r.tick();
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  REQUIRE(frames.size() == 2);
  CHECK(frames[1].find("\"v\":{\"1\":null}") != std::string::npos);
}

TEST_CASE("array elements read their value, int and float") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, "arr/float[1]", 1), r.now);
  r.hub.onClientMessage(c, sub(2, "arr/int[0]", 1), r.now);
  r.tick();
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  CHECK(count(frames, "subscribed") == 2);
  bool found = false;
  for (const auto& f : frames) {
    if (f.find("\"v\":{\"1\":0.5,\"2\":3}") != std::string::npos) found = true;
  }
  CHECK(found);
}

TEST_CASE("an index past the end is accepted and reads null") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(7, "arr/float[99]", 1), r.now);
  r.tick();
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  CHECK(count(frames, "subscribed") == 1);
  CHECK(count(frames, "error") == 0);
  bool found = false;
  for (const auto& f : frames) {
    if (f.find("\"v\":{\"7\":null}") != std::string::npos) found = true;
  }
  CHECK(found);
}

TEST_CASE("the whole array is unsupported, an index on a scalar is unknown") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, "arr/float", 1), r.now);
  r.hub.onClientMessage(c, sub(2, std::string(kOnGround) + "[0]", 1), r.now);
  r.hub.onClientMessage(c, sub(3, "no/such[0]", 1), r.now);
  r.tick();
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  REQUIRE(frames.size() == 3);
  CHECK(frames[0].find("\"code\":\"unsupported\"") != std::string::npos);
  CHECK(frames[1].find("\"code\":\"unknown_name\"") != std::string::npos);
  CHECK(frames[2].find("\"code\":\"unknown_name\"") != std::string::npos);
}

TEST_CASE("a malformed index is a bad request, before the sim is asked") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, "arr/float[a]", 1), r.now);
  r.hub.onClientMessage(c, sub(2, "arr/float[1][2]", 1), r.now);
  r.tick();
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  REQUIRE(frames.size() == 2);
  CHECK(frames[0].find("\"code\":\"bad_request\"") != std::string::npos);
  CHECK(frames[1].find("\"code\":\"bad_request\"") != std::string::npos);
  CHECK(r.source.resolveCount.empty());
}

TEST_CASE("a range is one subscription and one list of values") {
  Rig r;
  r.source.arrays["arr/int"] = {1, 1, 1, 0, 0};
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(5, "arr/int[0..3]", 2), r.now);
  r.tick();
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  REQUIRE(frames.size() == 2);
  CHECK(frames[0] == "{\"op\":\"subscribed\",\"id\":5}");
  CHECK(frames[1].find("\"v\":{\"5\":[1,1,1,0]}") != std::string::npos);
  CHECK(r.source.rangeResolves == 1);
  CHECK(r.source.wrongThread == 0);
}

TEST_CASE("a byte of a byte dataref is read like an array element") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, "data/bytes[2]", 1), r.now);
  r.hub.onClientMessage(c, sub(2, "data/bytes[0..3]", 1), r.now);
  r.tick();
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  CHECK(count(frames, "subscribed") == 2);
  for (const std::string& f : frames) {
    if (f.find("\"op\":\"values\"") == std::string::npos) continue;
    CHECK(f.find("\"1\":160") != std::string::npos);
    CHECK(f.find("\"2\":[4,2,160,2]") != std::string::npos);
  }
}

TEST_CASE("a bit of a byte is 0 or 1, and a byte past the end is null") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, "data/bytes[3].1", 1), r.now);  // 2 = 0b10: bit 1 set
  r.hub.onClientMessage(c, sub(2, "data/bytes[3].0", 1), r.now);
  r.hub.onClientMessage(c, sub(3, "data/bytes[2].7", 1), r.now);  // 160 = 0b10100000
  r.hub.onClientMessage(c, sub(4, "data/bytes[9].0", 1), r.now);
  r.tick();
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  CHECK(count(frames, "subscribed") == 4);
  bool found = false;
  for (const std::string& f : frames) {
    if (f.find("\"op\":\"values\"") == std::string::npos) continue;
    found = true;
    CHECK(f.find("\"1\":1") != std::string::npos);
    CHECK(f.find("\"2\":0") != std::string::npos);
    CHECK(f.find("\"3\":1") != std::string::npos);
    CHECK(f.find("\"4\":null") != std::string::npos);
  }
  CHECK(found);
  CHECK(r.source.wrongThread == 0);
}

TEST_CASE("a bit of a name that is not a byte dataref is unknown_name, and a bad bit never reaches the sim") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, "arr/int[0].1", 1), r.now);
  r.hub.onClientMessage(c, sub(2, "no/such[0].1", 1), r.now);
  r.hub.onClientMessage(c, sub(3, "data/bytes[0].8", 1), r.now);
  r.hub.onClientMessage(c, sub(4, "data/bytes[0..1].1", 1), r.now);
  r.tick();
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  CHECK(count(frames, "error") == 4);
  CHECK(r.source.wrongThread == 0);
}

TEST_CASE("a range past the end of the array is cut short, and empty when it starts past the end") {
  Rig r;  // arr/float has two elements
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, "arr/float[0..4]", 1), r.now);
  r.hub.onClientMessage(c, sub(2, "arr/float[3..5]", 1), r.now);
  r.tick();
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  CHECK(count(frames, "subscribed") == 2);
  bool found = false;
  for (const std::string& f : frames) {
    if (f.find("\"op\":\"values\"") == std::string::npos) continue;
    found = true;
    CHECK(f.find("\"1\":[0.25,0.5]") != std::string::npos);
    CHECK(f.find("\"2\":[]") != std::string::npos);
  }
  CHECK(found);
}

TEST_CASE("a range on a name that is not an array is unknown_name") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(3, std::string(kOnGround) + "[0..1]", 1), r.now);
  r.hub.onClientMessage(c, sub(4, "no/such[0..1]", 1), r.now);
  r.tick();
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  CHECK(count(frames, "error") == 2);
  CHECK(frames[0].find("\"code\":\"unknown_name\"") != std::string::npos);
}

TEST_CASE("a malformed range is bad_request and never reaches the sim") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(6, "arr/int[2..1]", 1), r.now);
  r.hub.onClientMessage(c, sub(7, "arr/int[0..128]", 1), r.now);
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  CHECK(count(frames, "error") == 2);
  CHECK(frames[0].find("\"code\":\"bad_request\"") != std::string::npos);
  r.tick();
  CHECK(r.source.rangeResolves == 0);
}

// Changed values only (PROTOCOL.md section 9).

TEST_CASE("an unchanged value is sent once and the link keeps its heartbeat") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, kOnGround, 10), r.now);
  const auto frames = run(r, c, 3500);
  CHECK(count(frames, "values") == 1);  // the first value only
  CHECK(count(frames, "hb") == 3);      // the link is alive, so the client is not stale
}

TEST_CASE("a changed value is sent at the next period, an unchanged one is not") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, kOnGround, 10), r.now);
  r.hub.onClientMessage(c, sub(2, kRunning, 10), r.now);
  CHECK(count(run(r, c, 500), "values") == 1);  // both first values, in one frame
  r.source.values[kOnGround] = 0;
  const auto frames = run(r, c, 500);
  REQUIRE(count(frames, "values") == 1);
  for (const std::string& f : frames) {
    if (f.find("\"op\":\"values\"") == std::string::npos) continue;
    CHECK(f.find("\"v\":{\"1\":0}") != std::string::npos);  // id 2 did not change
  }
}

TEST_CASE("a value that changes and returns inside one period sends nothing") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, kOnGround, 1), r.now);
  run(r, c, 100);
  r.source.values[kOnGround] = 0;
  r.tick();
  r.advance(100);
  r.source.values[kOnGround] = 1;
  CHECK(count(run(r, c, 1500), "values") == 0);
}

TEST_CASE("a subscription that replaces another with the same id sends its value at once") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, kOnGround, 10), r.now);
  CHECK(count(run(r, c, 300), "values") == 1);
  r.hub.onClientMessage(c, sub(1, kOnGround, 10), r.now);
  CHECK(count(run(r, c, 300), "values") == 1);
}

TEST_CASE("a value that is not a number is sent once, not at every period") {
  Rig r;
  r.source.values["bad/value"] = std::nan("");
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, "bad/value", 10), r.now);
  const auto frames = run(r, c, 1000);
  CHECK(count(frames, "values") == 1);
}

TEST_CASE("a range is sent whole when one element changes") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, "arr/float[0..1]", 10), r.now);
  CHECK(count(run(r, c, 300), "values") == 1);
  CHECK(count(run(r, c, 300), "values") == 0);
  r.source.arrays["arr/float"][1] = 0.75;
  const auto frames = run(r, c, 300);
  REQUIRE(count(frames, "values") == 1);
  for (const std::string& f : frames) {
    if (f.find("\"op\":\"values\"") != std::string::npos) {
      CHECK(f.find("[0.25,0.75]") != std::string::npos);
    }
  }
}

TEST_CASE("values that do not fit one frame are sent as several, each within 4 KB") {
  Rig r;
  std::vector<double> long17(128);
  for (size_t i = 0; i < long17.size(); ++i) long17[i] = 0.12345678901234567 + static_cast<double>(i);
  const auto c = r.hub.connect(r.now).value();
  for (int i = 0; i < 6; ++i) {
    const std::string name = "big/array" + std::to_string(i);
    r.source.arrays[name] = long17;
    r.hub.onClientMessage(c, sub(i + 1, name + "[0..127]", 10), r.now);
  }
  const auto frames = run(r, c, 100);
  CHECK(count(frames, "values") >= 3);
  std::set<std::string> ids;
  for (const std::string& f : frames) {
    CHECK(f.size() <= 4096);
    if (f.find("\"op\":\"values\"") == std::string::npos) continue;
    for (int i = 1; i <= 6; ++i) {
      if (f.find("\"" + std::to_string(i) + "\":[") != std::string::npos) {
        CHECK(ids.insert(std::to_string(i)).second);  // never in two frames
      }
    }
  }
  CHECK(ids.size() == 6);
}

TEST_CASE("the aircraft generation keeps coming at its period, changed or not") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, sub(1, "flightsim_aide/aircraft_generation", 2), r.now);
  CHECK(count(run(r, c, 2000), "values") == 4);  // at 0, 500, 1000 and 1500 ms
}

// Writes and commands (plugin/PROTOCOL.md section 12, D-107).

namespace {

std::string setFrame(int id, const std::string& name, double value) {
  return "{\"op\":\"set\",\"id\":" + std::to_string(id) + ",\"name\":\"" + name +
         "\",\"value\":" + std::to_string(value) + "}";
}

std::string commandFrame(int id, const std::string& name, const std::string& phase = "once") {
  return "{\"op\":\"command\",\"id\":" + std::to_string(id) + ",\"name\":\"" + name +
         "\",\"phase\":\"" + phase + "\"}";
}

bool has(const std::vector<std::string>& frames, const std::string& text) {
  for (const std::string& f : frames) {
    if (f.find(text) != std::string::npos) return true;
  }
  return false;
}

}  // namespace

TEST_CASE("without a write switch a set and a command are unsupported") {
  Rig r;
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, setFrame(1, kOnGround, 0), r.now);
  r.hub.onClientMessage(c, commandFrame(2, "cmd/a"), r.now);
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  REQUIRE(frames.size() == 2);
  CHECK(frames[0] == "{\"op\":\"error\",\"id\":1,\"code\":\"unsupported\",\"message\":\"Writes are not supported.\"}");
  CHECK(has(frames, "\"id\":2,\"code\":\"unsupported\""));
  r.tick();
  CHECK(r.source.written.empty());
}

TEST_CASE("with the switch off a write is forbidden at once and nothing reaches the sim") {
  Rig r;
  std::atomic<bool> on{false};
  r.hub.setWritesGate(&on);
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, setFrame(1, kOnGround, 0), r.now);
  r.hub.onClientMessage(c, commandFrame(2, "cmd/a"), r.now);
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  CHECK(has(frames, "\"id\":1,\"code\":\"forbidden\""));
  CHECK(has(frames, "\"id\":2,\"code\":\"forbidden\""));
  r.tick();
  CHECK(r.source.written.empty());
  CHECK(r.source.commandsRun.empty());
}

TEST_CASE("a denied name is forbidden even with the switch on") {
  Rig r;
  std::atomic<bool> on{true};
  r.hub.setWritesGate(&on);
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, setFrame(1, "sim/operation/anything", 1), r.now);
  r.hub.onClientMessage(c, commandFrame(2, "sim/operation/quit"), r.now);
  r.tick();
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  CHECK(has(frames, "\"id\":1,\"code\":\"forbidden\""));
  CHECK(has(frames, "\"id\":2,\"code\":\"forbidden\""));
  CHECK(r.source.written.empty());
  CHECK(r.source.commandsRun.empty());
}

TEST_CASE("a set runs on the next tick, in order, and is answered done") {
  Rig r;
  std::atomic<bool> on{true};
  r.hub.setWritesGate(&on);
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, setFrame(1, kOnGround, 0), r.now);
  r.hub.onClientMessage(c, setFrame(2, "arr/float[1]", 0.75), r.now);
  r.hub.onClientMessage(c, setFrame(3, kRunning, 5), r.now);
  CHECK(r.hub.collectOutgoing(c, r.now).frames.empty());  // nothing before the tick
  CHECK(r.source.written.empty());
  r.tick();
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  REQUIRE(r.source.written.size() == 3);
  CHECK(r.source.written[0].base == kOnGround);
  CHECK(r.source.written[0].index == -1);
  CHECK(r.source.written[1].base == "arr/float");
  CHECK(r.source.written[1].index == 1);
  CHECK(r.source.written[1].value == doctest::Approx(0.75));
  CHECK(r.source.written[2].value == doctest::Approx(5));
  CHECK(frames == std::vector<std::string>{"{\"op\":\"done\",\"id\":1}", "{\"op\":\"done\",\"id\":2}",
                                           "{\"op\":\"done\",\"id\":3}"});
}

TEST_CASE("a set of an unknown or read-only name is answered with an error") {
  Rig r;
  std::atomic<bool> on{true};
  r.hub.setWritesGate(&on);
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, setFrame(1, "no/such", 1), r.now);
  r.hub.onClientMessage(c, setFrame(2, "ro/dataref", 1), r.now);
  r.hub.onClientMessage(c, commandFrame(3, "no/such/command"), r.now);
  r.tick();
  const auto frames = r.hub.collectOutgoing(c, r.now).frames;
  CHECK(has(frames, "\"id\":1,\"code\":\"unknown_name\""));
  CHECK(has(frames, "\"id\":2,\"code\":\"unsupported\""));
  CHECK(has(frames, "\"id\":3,\"code\":\"unknown_name\""));
}

TEST_CASE("a switch turned off while a write waits makes it forbidden") {
  Rig r;
  std::atomic<bool> on{true};
  r.hub.setWritesGate(&on);
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, setFrame(1, kOnGround, 0), r.now);
  on = false;
  r.tick();
  CHECK(has(r.hub.collectOutgoing(c, r.now).frames, "\"id\":1,\"code\":\"forbidden\""));
  CHECK(r.source.written.empty());
}

TEST_CASE("more than 20 writes in a second are limited, and the limit lifts after a second") {
  Rig r;
  std::atomic<bool> on{true};
  r.hub.setWritesGate(&on);
  const auto c = r.hub.connect(r.now).value();
  for (int i = 0; i < 21; ++i) r.hub.onClientMessage(c, setFrame(i, kOnGround, 0), r.now);
  r.tick();
  auto frames = r.hub.collectOutgoing(c, r.now).frames;
  CHECK(r.source.written.size() == 20);
  CHECK(has(frames, "\"id\":20,\"code\":\"limit\""));
  r.advance(1001);
  r.hub.onClientMessage(c, setFrame(30, kOnGround, 0), r.now);
  r.tick();
  CHECK(has(r.hub.collectOutgoing(c, r.now).frames, "{\"op\":\"done\",\"id\":30}"));
}

TEST_CASE("the limit of writes is per client") {
  Rig r;
  std::atomic<bool> on{true};
  r.hub.setWritesGate(&on);
  const auto a = r.hub.connect(r.now).value();
  const auto b = r.hub.connect(r.now).value();
  for (int i = 0; i < 20; ++i) r.hub.onClientMessage(a, setFrame(i, kOnGround, 0), r.now);
  r.hub.onClientMessage(b, setFrame(1, kOnGround, 0), r.now);
  r.tick();
  CHECK(has(r.hub.collectOutgoing(b, r.now).frames, "{\"op\":\"done\",\"id\":1}"));
}

TEST_CASE("a command runs once, or begins and ends") {
  Rig r;
  std::atomic<bool> on{true};
  r.hub.setWritesGate(&on);
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, commandFrame(1, "cmd/a"), r.now);
  r.hub.onClientMessage(c, commandFrame(2, "cmd/b", "begin"), r.now);
  r.hub.onClientMessage(c, commandFrame(3, "cmd/b", "end"), r.now);
  r.tick();
  REQUIRE(r.source.commandsRun.size() == 3);
  CHECK(r.source.commandsRun[0] == std::make_pair(std::string("cmd/a"), CommandPhase::once));
  CHECK(r.source.commandsRun[1] == std::make_pair(std::string("cmd/b"), CommandPhase::begin));
  CHECK(r.source.commandsRun[2] == std::make_pair(std::string("cmd/b"), CommandPhase::end));
  r.advance(20000);
  r.tick();
  CHECK(r.source.commandsRun.size() == 3);  // an ended command is not ended again
}

TEST_CASE("a command left held is ended when its client leaves") {
  Rig r;
  std::atomic<bool> on{true};
  r.hub.setWritesGate(&on);
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, commandFrame(1, "cmd/b", "begin"), r.now);
  r.tick();
  REQUIRE(r.source.commandsRun.size() == 1);
  r.hub.disconnect(c);
  r.tick();
  REQUIRE(r.source.commandsRun.size() == 2);
  CHECK(r.source.commandsRun[1] == std::make_pair(std::string("cmd/b"), CommandPhase::end));
}

TEST_CASE("a command left held is ended after 10 seconds") {
  Rig r;
  std::atomic<bool> on{true};
  r.hub.setWritesGate(&on);
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, commandFrame(1, "cmd/b", "begin"), r.now);
  r.tick();
  r.advance(9000);
  r.tick();
  CHECK(r.source.commandsRun.size() == 1);
  r.advance(1001);
  r.tick();
  REQUIRE(r.source.commandsRun.size() == 2);
  CHECK(r.source.commandsRun[1].second == CommandPhase::end);
  r.advance(20000);
  r.tick();
  CHECK(r.source.commandsRun.size() == 2);
}

TEST_CASE("a command left held is ended even when writes are switched off") {
  Rig r;
  std::atomic<bool> on{true};
  r.hub.setWritesGate(&on);
  const auto c = r.hub.connect(r.now).value();
  r.hub.onClientMessage(c, commandFrame(1, "cmd/b", "begin"), r.now);
  r.tick();
  on = false;
  r.hub.disconnect(c);
  r.tick();
  CHECK(r.source.commandsRun.size() == 2);
}

TEST_CASE("with a per-device check, only the devices it names may write") {
  Rig r;
  std::atomic<bool> supported{true};
  std::string writer = "writer-token";
  r.hub.setWritesGate(&supported);
  r.hub.setWriteCheck([&writer](const std::string& token) { return token == writer; });
  const auto reader = r.hub.connect(r.now, "reader-token").value();
  const auto modifier = r.hub.connect(r.now, "writer-token").value();
  r.hub.onClientMessage(reader, setFrame(1, kOnGround, 0), r.now);
  r.hub.onClientMessage(modifier, setFrame(2, kOnGround, 0), r.now);
  r.tick();
  CHECK(has(r.hub.collectOutgoing(reader, r.now).frames, "\"id\":1,\"code\":\"forbidden\""));
  const auto frames = r.hub.collectOutgoing(modifier, r.now).frames;
  CHECK_FALSE(has(frames, "\"code\":\"forbidden\""));
  CHECK(r.source.written.size() == 1);
}

TEST_CASE("access taken away while a write waits for the next tick stops that write") {
  Rig r;
  std::atomic<bool> supported{true};
  bool allowed = true;
  r.hub.setWritesGate(&supported);
  r.hub.setWriteCheck([&allowed](const std::string&) { return allowed; });
  const auto c = r.hub.connect(r.now, "t").value();
  r.hub.onClientMessage(c, setFrame(1, kOnGround, 0), r.now);
  allowed = false;
  r.tick();
  CHECK(r.source.written.empty());
  CHECK(has(r.hub.collectOutgoing(c, r.now).frames, "\"id\":1,\"code\":\"forbidden\""));
}

TEST_CASE("a client whose device was forgotten is closed and gets nothing more") {
  Rig r;
  bool known = true;
  r.hub.setAccessCheck([&known](const std::string& token) { return known || token != "gone"; });
  const auto forgotten = r.hub.connect(r.now, "gone").value();
  const auto other = r.hub.connect(r.now, "kept").value();
  r.hub.onClientMessage(forgotten, sub(1, kOnGround, 10), r.now);
  r.hub.onClientMessage(other, sub(1, kOnGround, 10), r.now);
  r.tick();
  CHECK_FALSE(r.hub.collectOutgoing(forgotten, r.now).close);
  known = false;
  r.hub.onClientMessage(forgotten, "{\"op\":\"ping\"}", r.now);  // a frame is waiting
  const auto out = r.hub.collectOutgoing(forgotten, r.now);
  CHECK(out.close);
  CHECK(out.frames.empty());
  CHECK_FALSE(r.hub.collectOutgoing(other, r.now).close);
}
