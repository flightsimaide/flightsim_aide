#pragma once

#include <cstdint>
#include <functional>
#include <mutex>
#include <optional>
#include <string>
#include <vector>

namespace flightsim_aide {

/// What a device may do (plugin/PROTOCOL.md section 14, D-118).
enum class Access {
  read,   // read the state of the simulator
  write,  // read it and change it (`set`, `command`)
};

/// One device the user approved.
struct PairedDevice {
  std::string id;       // short; names the device in the menu and the log
  std::string name;     // what the user knows it by, such as "Samsung SM-T380"
  std::string details;  // its system, such as "Android 11"
  std::string address;  // the network address it last asked from
  std::string token;    // 32 hex characters; the secret the device sends
  Access access = Access::read;
};

/// A device waiting for the user's answer.
struct PairRequest {
  std::string id;       // 16 hex characters; the device polls with it
  std::string name;
  std::string details;
  std::string address;
  int64_t since = 0;    // the clock when it asked
};

/// The answer to a request or a poll.
struct PairOutcome {
  enum class State {
    pending,   // the user has not answered yet
    approved,  // [token], [id], [name] and [access] are set (once)
    denied,    // the user said no
    expired,   // nobody answered in time, or the request is not known
    busy,      // too many requests are waiting
  };
  State state = State::expired;
  std::string requestId;  // pending: poll with it
  std::string token;
  std::string id;
  std::string name;
  Access access = Access::read;
};

/// Which devices may use the plugin, and what each may do (D-118). Nothing
/// here touches a file, the simulator or the screen: the shell shows [pending]
/// to the user, passes the answer to [approve] or [deny], and saves
/// [serialize] whenever [changeCount] moves.
///
/// A device asks with [request]; nothing is served to it until the user
/// approves. An approved device sends its token as `Authorization: Bearer
/// <token>`. Thread safe: the server threads ask, the sim thread (the menu
/// and the pop-up) answers.
class Pairing {
 public:
  /// Milliseconds on a monotonic clock.
  using Clock = std::function<int64_t()>;
  /// Returns [n] random hex characters.
  using RandomHex = std::function<std::string(int n)>;

  /// A request nobody answers is dropped after this long.
  static constexpr int64_t kPendingMs = 120000;
  /// A device the user said no to cannot ask again for this long.
  static constexpr int64_t kDeniedMs = 300000;
  /// An approved token waits this long for its device to collect it.
  static constexpr int64_t kCollectMs = 600000;
  /// At most this many requests wait at once.
  static constexpr size_t kMaxPending = 4;
  static constexpr size_t kMaxName = 40;
  static constexpr size_t kMaxDetails = 60;
  static constexpr size_t kMaxAddress = 45;
  /// The most devices kept; the oldest goes when another is approved.
  static constexpr size_t kMaxDevices = 16;

  /// [random] defaults to the operating system's random device.
  explicit Pairing(Clock clock, RandomHex random = nullptr);

  /// Random text that names this plugin install; it never changes once saved.
  /// The app files its token under it.
  std::string installId() const;

  /// A device asks. The same name from the same address, while its request
  /// waits, gets the same request back.
  PairOutcome request(const std::string& name, const std::string& details, const std::string& address);
  /// The device asks again how its request went. An approved answer carries the
  /// token once; the next poll says expired.
  PairOutcome poll(const std::string& requestId);

  /// The requests waiting for the user, oldest first.
  std::vector<PairRequest> pending();
  /// The user's answer. False when the request is gone.
  bool approve(const std::string& requestId, Access access);
  bool deny(const std::string& requestId);

  /// What the holder of [token] may do; empty when the token is not known.
  std::optional<Access> accessOf(const std::string& token) const;
  bool valid(const std::string& token) const { return accessOf(token).has_value(); }
  bool mayWrite(const std::string& token) const { return accessOf(token) == Access::write; }
  /// Notes the address a known token came from (shown in the menu).
  void touch(const std::string& token, const std::string& address);

  std::vector<PairedDevice> devices() const;
  size_t deviceCount() const;
  bool setAccess(const std::string& deviceId, Access access);
  bool forget(const std::string& deviceId);
  void forgetAll();

  /// Counts every change that should be saved.
  uint64_t changeCount() const;

  /// Text for a file: `install=...` and one `device=id|token|access|name|details|address` line each.
  std::string serialize() const;
  /// Reads [serialize]'s text. Lines it does not understand are skipped.
  void load(const std::string& text);

 private:
  struct Entry {
    PairRequest request;
    enum class State { pending, approved, denied } state = State::pending;
    std::string token;  // approved, until collected
    std::string deviceId;
    Access access = Access::read;
    int64_t decidedAt = 0;
  };

  void purgeLocked();
  Entry* findLocked(const std::string& requestId);

  Clock clock_;
  RandomHex random_;
  mutable std::mutex mutex_;
  std::string installId_;
  std::vector<PairedDevice> devices_;
  std::vector<Entry> entries_;
  uint64_t changes_ = 0;
};

/// The token of `Authorization: Bearer <token>`, or empty.
std::string bearerToken(const std::string& authorizationHeader);

/// Whether [address] is one of a local network (private IPv4, link-local or
/// loopback), as the menu says it.
bool isLocalAddress(const std::string& address);

}  // namespace flightsim_aide
