#include "diagnostics.h"

#include <chrono>
#include <sstream>

#include "json_writer.h"

namespace flightsim_aide {

namespace {

constexpr size_t kMaxPeers = 32;
constexpr int64_t kRefusalLineEveryMs = 5000;

std::string ago(int64_t nowMs, int64_t thenMs) {
  if (thenMs <= 0) return "never";
  int64_t s = (nowMs - thenMs) / 1000;
  if (s < 0) s = 0;
  if (s < 120) return std::to_string(s) + " s ago";
  if (s < 7200) return std::to_string(s / 60) + " min ago";
  return std::to_string(s / 3600) + " h ago";
}

// A path with the query cut off and no control characters, for a log line.
std::string cleanPath(const std::string& path) {
  std::string p = path.substr(0, path.find('?'));
  if (p.size() > 80) p.resize(80);
  for (char& c : p) {
    if (static_cast<unsigned char>(c) < 0x20 || c == 0x7f) c = '?';
  }
  return p;
}

std::string cleanText(std::string s) {
  if (s.size() > 200) s.resize(200);
  for (char& c : s) {
    if (static_cast<unsigned char>(c) < 0x20 || c == 0x7f) c = ' ';
  }
  return s;
}

int64_t systemNow() {
  return std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::system_clock::now().time_since_epoch())
      .count();
}

}  // namespace

Diagnostics::Diagnostics(Sink sink, Clock clock) : sink_(std::move(sink)), clock_(std::move(clock)) {}

int64_t Diagnostics::now() const { return clock_ ? clock_() : systemNow(); }

void Diagnostics::emit(const std::string& line) const {
  if (sink_) sink_(line);
}

void Diagnostics::setVerbose(bool verbose) {
  std::lock_guard<std::mutex> lock(mutex_);
  ++changes_;
  verbose_ = verbose;
}

bool Diagnostics::verbose() const {
  std::lock_guard<std::mutex> lock(mutex_);
  return verbose_;
}

void Diagnostics::onBindAttempt(const std::string& address, int port, bool ok, const std::string& error) {
  std::string line;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    ++changes_;
    if (ok) {
      listening_ = true;
      address_ = address;
      port_ = port;
      listeningSince_ = now();
      line = "listening on " + address + ":" + std::to_string(port);
    } else {
      ++bindFailures_;
      lastBindError_ = cleanText(error);
      line = "could not listen on " + address + ":" + std::to_string(port) +
             (lastBindError_.empty() ? std::string() : " (" + lastBindError_ + ")");
    }
  }
  emit(line);
}

void Diagnostics::onServerStopped() {
  {
    std::lock_guard<std::mutex> lock(mutex_);
    ++changes_;
    listening_ = false;
    streams_.clear();
  }
  emit("server stopped");
}

void Diagnostics::onRequest(const std::string& peer, const std::string& method, const std::string& path,
                            int status) {
  std::string line;
  bool verbose = false;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    ++changes_;
    const int64_t at = now();
    ++requests_;
    ++byStatus_[status];
    last_ = LastRequest{at, peer, method, cleanPath(path), status};
    auto it = peers_.find(peer);
    const bool isNew = it == peers_.end();
    if (isNew) {
      if (peers_.size() >= kMaxPeers) {
        auto oldest = peers_.begin();
        for (auto p = peers_.begin(); p != peers_.end(); ++p) {
          if (p->second.last < oldest->second.last) oldest = p;
        }
        peers_.erase(oldest);
      }
      it = peers_.emplace(peer, Peer{at, at, 0}).first;
    }
    it->second.last = at;
    ++it->second.requests;
    verbose = verbose_;
    if (isNew || verbose) {
      line = (isNew ? "first request from " : "request from ") + peer + ": " + method + " " + last_.path + " -> " +
             std::to_string(status);
    }
  }
  if (!line.empty()) emit(line);
}

bool Diagnostics::allowRefusalLine(int64_t at) {
  if (lastRefusalLineAt_ != 0 && at - lastRefusalLineAt_ < kRefusalLineEveryMs) {
    ++suppressedRefusals_;
    return false;
  }
  lastRefusalLineAt_ = at;
  return true;
}

void Diagnostics::onRefused(const std::string& message) {
  std::string line;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    ++changes_;
    const int64_t at = now();
    ++refused_;
    lastRefusedAt_ = at;
    lastRefusedMessage_ = cleanText(message);
    if (allowRefusalLine(at)) {
      line = "refused a connection: " + lastRefusedMessage_;
      if (suppressedRefusals_ > 0) {
        line += " (" + std::to_string(suppressedRefusals_) + " more since the last line)";
        suppressedRefusals_ = 0;
      }
    }
  }
  if (!line.empty()) emit(line);
}

void Diagnostics::onServerMessage(const std::string& message) {
  std::string line;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    ++changes_;
    const int64_t at = now();
    ++serverMessages_;
    lastServerMessage_ = cleanText(message);
    lastServerMessageAt_ = at;
    if (lastServerMessageLineAt_ == 0 || at - lastServerMessageLineAt_ >= kRefusalLineEveryMs) {
      lastServerMessageLineAt_ = at;
      line = "server message: " + lastServerMessage_;
    }
  }
  if (!line.empty()) emit(line);
}

void Diagnostics::onStreamOpen(uint64_t id, const std::string& peer) {
  {
    std::lock_guard<std::mutex> lock(mutex_);
    ++changes_;
    ++streamOpened_;
    streams_[id] = StreamEntry{peer, now()};
  }
  emit("stream client " + std::to_string(id) + " connected from " + peer);
}

void Diagnostics::onStreamClose(uint64_t id) {
  std::string line;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    const auto it = streams_.find(id);
    if (it == streams_.end()) return;
    ++changes_;
    ++streamClosed_;
    const int64_t secs = (now() - it->second.since) / 1000;
    line = "stream client " + std::to_string(id) + " from " + it->second.peer + " closed after " +
           std::to_string(secs < 0 ? 0 : secs) + " s";
    streams_.erase(it);
  }
  emit(line);
}

void Diagnostics::onStreamRefused(const std::string& peer) {
  {
    std::lock_guard<std::mutex> lock(mutex_);
    ++changes_;
    ++streamRefused_;
  }
  emit("stream client from " + peer + " turned away: four are already connected");
}

void Diagnostics::reset() {
  std::lock_guard<std::mutex> lock(mutex_);
  ++changes_;
  requests_ = 0;
  byStatus_.clear();
  last_ = LastRequest();
  peers_.clear();
  refused_ = 0;
  lastRefusedAt_ = 0;
  lastRefusedMessage_.clear();
  lastRefusalLineAt_ = 0;
  suppressedRefusals_ = 0;
  serverMessages_ = 0;
  lastServerMessage_.clear();
  lastServerMessageAt_ = 0;
  lastServerMessageLineAt_ = 0;
  streamOpened_ = 0;
  streamClosed_ = 0;
  streamRefused_ = 0;
  bindFailures_ = 0;
  lastBindError_.clear();
}

std::string Diagnostics::statusText(const std::string& header, const std::string& network) const {
  std::lock_guard<std::mutex> lock(mutex_);
  const int64_t at = now();
  std::ostringstream o;
  if (!header.empty()) o << header << "\n";
  if (listening_) {
    o << "server: listening on " << address_ << ":" << port_ << ", up since " << ago(at, listeningSince_) << "\n";
  } else {
    o << "server: NOT listening";
    if (!lastBindError_.empty()) o << " (last error: " << lastBindError_ << ")";
    o << "\n";
  }
  o << "requests: " << requests_;
  if (!byStatus_.empty()) {
    o << " (";
    bool first = true;
    for (const auto& s : byStatus_) {
      o << (first ? "" : ", ") << s.first << ": " << s.second;
      first = false;
    }
    o << ")";
  }
  o << "\n";
  if (last_.at != 0) {
    o << "last request: " << ago(at, last_.at) << " from " << last_.peer << " " << last_.method << " " << last_.path
      << " -> " << last_.status << "\n";
  } else {
    o << "last request: none since the plugin started or the counters were reset\n";
  }
  o << "refused connections: " << refused_;
  if (refused_ > 0) o << " (last " << ago(at, lastRefusedAt_) << ": " << lastRefusedMessage_ << ")";
  o << "\n";
  o << "server messages: " << serverMessages_;
  if (serverMessages_ > 0) o << " (last " << ago(at, lastServerMessageAt_) << ": " << lastServerMessage_ << ")";
  o << "\n";
  o << "stream clients: " << streams_.size() << " open, " << streamOpened_ << " opened, " << streamClosed_
    << " closed, " << streamRefused_ << " turned away\n";
  for (const auto& s : streams_) {
    o << "  stream " << s.first << " from " << s.second.peer << ", open " << (at - s.second.since) / 1000 << " s\n";
  }
  if (peers_.empty()) {
    o << "clients seen: none\n";
  } else {
    o << "clients seen:\n";
    for (const auto& p : peers_) {
      o << "  " << p.first << ": " << p.second.requests << " requests, last " << ago(at, p.second.last) << "\n";
    }
  }
  o << "verbose connection log: " << (verbose_ ? "on" : "off") << "\n";
  if (!network.empty()) o << network;
  return o.str();
}

std::string Diagnostics::statusJson() const {
  std::lock_guard<std::mutex> lock(mutex_);
  const int64_t at = now();
  std::ostringstream o;
  o << "{\"listening\":" << (listening_ ? "true" : "false");
  if (listening_) {
    o << ",\"address\":" << jsonString(address_) << ",\"port\":" << port_
      << ",\"upSeconds\":" << (at - listeningSince_) / 1000;
  }
  o << ",\"bindFailures\":" << bindFailures_;
  o << ",\"requests\":" << requests_ << ",\"byStatus\":{";
  bool first = true;
  for (const auto& s : byStatus_) {
    o << (first ? "" : ",") << "\"" << s.first << "\":" << s.second;
    first = false;
  }
  o << "}";
  if (last_.at != 0) {
    o << ",\"lastRequest\":{\"secondsAgo\":" << (at - last_.at) / 1000 << ",\"peer\":" << jsonString(last_.peer)
      << ",\"method\":" << jsonString(last_.method) << ",\"path\":" << jsonString(last_.path)
      << ",\"status\":" << last_.status << "}";
  }
  o << ",\"refused\":" << refused_;
  if (refused_ > 0) o << ",\"lastRefusedSecondsAgo\":" << (at - lastRefusedAt_) / 1000;
  o << ",\"serverMessages\":" << serverMessages_;
  o << ",\"stream\":{\"open\":" << streams_.size() << ",\"opened\":" << streamOpened_
    << ",\"closed\":" << streamClosed_ << ",\"turnedAway\":" << streamRefused_ << "}";
  o << ",\"clients\":[";
  first = true;
  for (const auto& p : peers_) {
    o << (first ? "" : ",") << "{\"peer\":" << jsonString(p.first) << ",\"requests\":" << p.second.requests
      << ",\"secondsAgo\":" << (at - p.second.last) / 1000 << "}";
    first = false;
  }
  o << "],\"verbose\":" << (verbose_ ? "true" : "false") << "}";
  return o.str();
}

}  // namespace flightsim_aide
