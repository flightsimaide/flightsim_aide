#include "pairing.h"

#include <random>
#include <sstream>

namespace flightsim_aide {

namespace {

std::string systemRandomHex(int n) {
  static const char* digits = "0123456789abcdef";
  std::random_device device;
  std::string out;
  out.reserve(static_cast<size_t>(n));
  while (static_cast<int>(out.size()) < n) {
    const unsigned int word = device();
    for (int shift = 0; shift < 32 && static_cast<int>(out.size()) < n; shift += 4) {
      out.push_back(digits[(word >> shift) & 0xF]);
    }
  }
  return out;
}

// Text kept as one clean line: no separators, no control characters, bounded.
std::string cleanText(const std::string& text, size_t maxLength, const std::string& fallback) {
  std::string out;
  for (const char c : text) {
    const unsigned char u = static_cast<unsigned char>(c);
    if (u < 0x20 || u == 0x7f || c == '|') continue;
    out.push_back(c);
    if (out.size() >= maxLength) break;
  }
  while (!out.empty() && out.back() == ' ') out.pop_back();
  size_t start = 0;
  while (start < out.size() && out[start] == ' ') ++start;
  out = out.substr(start);
  return out.empty() ? fallback : out;
}

bool isHex(const std::string& s) {
  if (s.empty()) return false;
  for (const char c : s) {
    if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))) return false;
  }
  return true;
}

std::vector<std::string> splitBar(const std::string& text, size_t parts) {
  std::vector<std::string> out;
  size_t start = 0;
  while (out.size() + 1 < parts) {
    const size_t bar = text.find('|', start);
    if (bar == std::string::npos) return {};
    out.push_back(text.substr(start, bar - start));
    start = bar + 1;
  }
  out.push_back(text.substr(start));
  return out;
}

}  // namespace

Pairing::Pairing(Clock clock, RandomHex random)
    : clock_(std::move(clock)), random_(random ? std::move(random) : RandomHex(systemRandomHex)) {
  installId_ = random_(16);
}

std::string Pairing::installId() const {
  std::lock_guard<std::mutex> lock(mutex_);
  return installId_;
}

void Pairing::purgeLocked() {
  const int64_t now = clock_();
  for (auto it = entries_.begin(); it != entries_.end();) {
    int64_t limit = kPendingMs;
    if (it->state == Entry::State::approved) limit = kCollectMs;
    if (it->state == Entry::State::denied) limit = kDeniedMs;
    const int64_t from = it->state == Entry::State::pending ? it->request.since : it->decidedAt;
    it = now - from >= limit ? entries_.erase(it) : it + 1;
  }
}

Pairing::Entry* Pairing::findLocked(const std::string& requestId) {
  for (Entry& e : entries_) {
    if (e.request.id == requestId) return &e;
  }
  return nullptr;
}

PairOutcome Pairing::request(const std::string& name, const std::string& details, const std::string& address) {
  std::lock_guard<std::mutex> lock(mutex_);
  purgeLocked();
  const std::string cleanedName = cleanText(name, kMaxName, "Unknown device");
  const std::string cleanedAddress = cleanText(address, kMaxAddress, "unknown address");
  PairOutcome out;
  size_t waiting = 0;
  for (auto it = entries_.begin(); it != entries_.end(); ++it) {
    const Entry& e = *it;
    if (e.request.name == cleanedName && e.request.address == cleanedAddress) {
      if (e.state == Entry::State::approved) {
        // The device lost track of its request (it restarted its attempt) and asks again:
        // hand over the approval it is owed instead of asking the user a second time.
        out.state = PairOutcome::State::approved;
        out.requestId = e.request.id;
        out.token = e.token;
        out.id = e.deviceId;
        out.name = e.request.name;
        out.access = e.access;
        entries_.erase(it);
        return out;
      }
      if (e.state == Entry::State::denied) {
        out.state = PairOutcome::State::denied;
        return out;
      }
      if (e.state == Entry::State::pending) {
        out.state = PairOutcome::State::pending;
        out.requestId = e.request.id;
        return out;
      }
    }
    if (e.state == Entry::State::pending) ++waiting;
  }
  if (waiting >= kMaxPending) {
    out.state = PairOutcome::State::busy;
    return out;
  }
  Entry entry;
  entry.request.id = random_(16);
  entry.request.name = cleanedName;
  entry.request.details = cleanText(details, kMaxDetails, "");
  entry.request.address = cleanedAddress;
  entry.request.since = clock_();
  entries_.push_back(entry);
  out.state = PairOutcome::State::pending;
  out.requestId = entry.request.id;
  return out;
}

PairOutcome Pairing::poll(const std::string& requestId) {
  std::lock_guard<std::mutex> lock(mutex_);
  purgeLocked();
  PairOutcome out;
  out.requestId = requestId;
  Entry* e = findLocked(requestId);
  if (e == nullptr) return out;  // expired
  switch (e->state) {
    case Entry::State::pending:
      out.state = PairOutcome::State::pending;
      break;
    case Entry::State::denied:
      out.state = PairOutcome::State::denied;
      break;
    case Entry::State::approved: {
      out.state = PairOutcome::State::approved;
      out.token = e->token;
      out.id = e->deviceId;
      out.name = e->request.name;
      out.access = e->access;
      // The token is handed over once; the denial cooldown does not apply.
      for (auto it = entries_.begin(); it != entries_.end(); ++it) {
        if (&*it == e) {
          entries_.erase(it);
          break;
        }
      }
      break;
    }
  }
  return out;
}

std::vector<PairRequest> Pairing::pending() {
  std::lock_guard<std::mutex> lock(mutex_);
  purgeLocked();
  std::vector<PairRequest> out;
  for (const Entry& e : entries_) {
    if (e.state == Entry::State::pending) out.push_back(e.request);
  }
  return out;
}

bool Pairing::approve(const std::string& requestId, Access access) {
  std::lock_guard<std::mutex> lock(mutex_);
  purgeLocked();
  Entry* e = findLocked(requestId);
  if (e == nullptr || e->state != Entry::State::pending) return false;
  PairedDevice device;
  device.id = random_(6);
  device.name = e->request.name;
  device.details = e->request.details;
  device.address = e->request.address;
  device.token = random_(32);
  device.access = access;
  devices_.push_back(device);
  if (devices_.size() > kMaxDevices) devices_.erase(devices_.begin());
  e->state = Entry::State::approved;
  e->token = device.token;
  e->deviceId = device.id;
  e->access = access;
  e->decidedAt = clock_();
  ++changes_;
  return true;
}

bool Pairing::deny(const std::string& requestId) {
  std::lock_guard<std::mutex> lock(mutex_);
  purgeLocked();
  Entry* e = findLocked(requestId);
  if (e == nullptr || e->state != Entry::State::pending) return false;
  e->state = Entry::State::denied;
  e->decidedAt = clock_();
  return true;
}

std::optional<Access> Pairing::accessOf(const std::string& token) const {
  if (token.size() != 32) return std::nullopt;
  std::lock_guard<std::mutex> lock(mutex_);
  // Compared in full, so the time does not say how much of a guess was right.
  std::optional<Access> found;
  for (const PairedDevice& d : devices_) {
    if (d.token.size() != token.size()) continue;
    unsigned char diff = 0;
    for (size_t i = 0; i < token.size(); ++i) {
      diff |= static_cast<unsigned char>(d.token[i] ^ token[i]);
    }
    if (diff == 0) found = d.access;
  }
  return found;
}

void Pairing::touch(const std::string& token, const std::string& address) {
  if (token.size() != 32) return;
  const std::string clean = cleanText(address, kMaxAddress, "");
  if (clean.empty()) return;
  std::lock_guard<std::mutex> lock(mutex_);
  for (PairedDevice& d : devices_) {
    if (d.token == token && d.address != clean) {
      d.address = clean;
      ++changes_;
    }
  }
}

std::vector<PairedDevice> Pairing::devices() const {
  std::lock_guard<std::mutex> lock(mutex_);
  return devices_;
}

size_t Pairing::deviceCount() const {
  std::lock_guard<std::mutex> lock(mutex_);
  return devices_.size();
}

bool Pairing::setAccess(const std::string& deviceId, Access access) {
  std::lock_guard<std::mutex> lock(mutex_);
  for (PairedDevice& d : devices_) {
    if (d.id == deviceId) {
      if (d.access != access) {
        d.access = access;
        ++changes_;
      }
      return true;
    }
  }
  return false;
}

bool Pairing::forget(const std::string& deviceId) {
  std::lock_guard<std::mutex> lock(mutex_);
  for (auto it = devices_.begin(); it != devices_.end(); ++it) {
    if (it->id == deviceId) {
      devices_.erase(it);
      ++changes_;
      return true;
    }
  }
  return false;
}

void Pairing::forgetAll() {
  std::lock_guard<std::mutex> lock(mutex_);
  if (devices_.empty()) return;
  devices_.clear();
  ++changes_;
}

uint64_t Pairing::changeCount() const {
  std::lock_guard<std::mutex> lock(mutex_);
  return changes_;
}

std::string Pairing::serialize() const {
  std::lock_guard<std::mutex> lock(mutex_);
  std::string out = "install=" + installId_ + "\n";
  for (const PairedDevice& d : devices_) {
    out += "device=" + d.id + "|" + d.token + "|" + (d.access == Access::write ? "write" : "read") + "|" + d.name +
           "|" + d.details + "|" + d.address + "\n";
  }
  return out;
}

void Pairing::load(const std::string& text) {
  std::lock_guard<std::mutex> lock(mutex_);
  std::istringstream in(text);
  std::string line;
  std::vector<PairedDevice> devices;
  while (std::getline(in, line)) {
    while (!line.empty() && (line.back() == '\r' || line.back() == ' ')) line.pop_back();
    if (line.rfind("install=", 0) == 0) {
      const std::string id = line.substr(8);
      if (id.size() == 16 && isHex(id)) installId_ = id;
    } else if (line.rfind("device=", 0) == 0) {
      const std::vector<std::string> f = splitBar(line.substr(7), 6);
      if (f.empty()) continue;
      PairedDevice d;
      d.id = f[0];
      d.token = f[1];
      if (f[2] != "read" && f[2] != "write") continue;
      d.access = f[2] == "write" ? Access::write : Access::read;
      d.name = cleanText(f[3], kMaxName, "Unknown device");
      d.details = cleanText(f[4], kMaxDetails, "");
      d.address = cleanText(f[5], kMaxAddress, "");
      if (d.token.size() == 32 && isHex(d.token) && !d.id.empty()) devices.push_back(d);
    }
  }
  devices_ = devices;
}

std::string bearerToken(const std::string& header) {
  static const std::string prefix = "bearer ";
  if (header.size() <= prefix.size()) return "";
  for (size_t i = 0; i < prefix.size(); ++i) {
    char c = header[i];
    if (c >= 'A' && c <= 'Z') c = static_cast<char>(c - 'A' + 'a');
    if (c != prefix[i]) return "";
  }
  std::string token = header.substr(prefix.size());
  while (!token.empty() && (token.back() == ' ' || token.back() == '\r')) token.pop_back();
  return token;
}

bool isLocalAddress(const std::string& address) {
  int part[4] = {0, 0, 0, 0};
  int count = 0;
  bool digits = false;
  bool plain = !address.empty();
  for (const char ch : address) {
    if (ch >= '0' && ch <= '9') {
      part[count] = part[count] * 10 + (ch - '0');
      digits = true;
      if (part[count] > 255) plain = false;
    } else if (ch == '.' && digits && count < 3) {
      ++count;
      digits = false;
    } else {
      plain = false;
      break;
    }
  }
  if (plain && digits && count == 3) {
    const int a = part[0], b = part[1];
    return a == 10 || a == 127 || (a == 192 && b == 168) || (a == 172 && b >= 16 && b <= 31) || (a == 169 && b == 254);
  }
  return address == "::1" || address.rfind("fe80:", 0) == 0 || address.rfind("fd", 0) == 0 || address.rfind("fc", 0) == 0;
}

}  // namespace flightsim_aide
