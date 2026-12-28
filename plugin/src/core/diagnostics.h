#pragma once

#include <atomic>
#include <cstdint>
#include <functional>
#include <map>
#include <mutex>
#include <string>
#include <vector>

namespace flightsim_aide {

/// What the plugin saw on the network, kept so a person can tell, with no
/// network at all, whether a client ever reached it (plugin/PROTOCOL.md
/// section 13, D-110). Thread safe: CivetWeb's worker threads record events, the
/// sim thread reads the status. No file access and no simulator calls here (the core is
/// checked for both); the shell writes the text to Log.txt and to the status file.
class Diagnostics {
 public:
  /// Receives one line for the log. Called with the lock released.
  using Sink = std::function<void(const std::string&)>;
  /// Epoch milliseconds; a test replaces it.
  using Clock = std::function<int64_t()>;

  explicit Diagnostics(Sink sink = nullptr, Clock clock = nullptr);

  /// Every request is logged when on. Off, only the first request of each new
  /// peer, refused connections (at most one line per 5 seconds), stream clients
  /// and server messages are.
  void setVerbose(bool verbose);
  bool verbose() const;

  // ---- events, recorded by the server

  /// A port was tried: [ok], or [error] says why not.
  void onBindAttempt(const std::string& address, int port, bool ok, const std::string& error);
  void onServerStopped();
  /// A plain HTTP request was answered. [peer] is the client's address.
  void onRequest(const std::string& peer, const std::string& method, const std::string& path, int status);
  /// CivetWeb refused a connection before any request (the address filter).
  void onRefused(const std::string& message);
  /// Any other message CivetWeb logged (a socket error, a timeout).
  void onServerMessage(const std::string& message);
  void onStreamOpen(uint64_t id, const std::string& peer);
  void onStreamClose(uint64_t id);
  /// A stream client was turned away because four are already connected.
  void onStreamRefused(const std::string& peer);

  /// How many events have been recorded since the plugin started. The shell writes
  /// the status file only when this has moved since it last did.
  uint64_t changes() const { return changes_.load(); }

  /// Sets every counter back to zero. Open stream clients stay listed.
  void reset();

  // ---- reading

  /// Several lines of plain text for Log.txt and the status file. [header] is
  /// put first (the plugin version and the like), [network] last (the adapters).
  std::string statusText(const std::string& header, const std::string& network) const;

  /// The same facts as one compact JSON object, for `GET /v1/diag`.
  std::string statusJson() const;

 private:
  struct Peer {
    int64_t first = 0;
    int64_t last = 0;
    uint64_t requests = 0;
  };
  struct StreamEntry {
    std::string peer;
    int64_t since = 0;
  };
  struct LastRequest {
    int64_t at = 0;
    std::string peer;
    std::string method;
    std::string path;
    int status = 0;
  };

  int64_t now() const;
  void emit(const std::string& line) const;
  bool allowRefusalLine(int64_t at);

  Sink sink_;
  Clock clock_;
  mutable std::mutex mutex_;
  std::atomic<uint64_t> changes_{0};
  bool verbose_ = false;

  bool listening_ = false;
  std::string address_;
  int port_ = 0;
  int64_t listeningSince_ = 0;
  std::string lastBindError_;
  uint64_t bindFailures_ = 0;

  uint64_t requests_ = 0;
  std::map<int, uint64_t> byStatus_;
  LastRequest last_;
  std::map<std::string, Peer> peers_;

  uint64_t refused_ = 0;
  int64_t lastRefusedAt_ = 0;
  std::string lastRefusedMessage_;
  int64_t lastRefusalLineAt_ = 0;
  uint64_t suppressedRefusals_ = 0;

  uint64_t serverMessages_ = 0;
  std::string lastServerMessage_;
  int64_t lastServerMessageAt_ = 0;
  int64_t lastServerMessageLineAt_ = 0;

  uint64_t streamOpened_ = 0;
  uint64_t streamClosed_ = 0;
  uint64_t streamRefused_ = 0;
  std::map<uint64_t, StreamEntry> streams_;
};

}  // namespace flightsim_aide
