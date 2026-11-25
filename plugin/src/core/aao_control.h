#pragma once

#include <string>

namespace flightsim_aide {

/// Axis and Ohs (AAO), the program the Stream Deck keys and profiles talk to
/// (plugin/PROTOCOL.md section 12). Microsoft Flight Simulator companion only:
/// without an implementation `/v1/aao` and `/v1/aao-start` do not exist (404).
///
/// Called from HTTP server threads. An implementation must be safe for that.
class AaoControl {
 public:
  virtual ~AaoControl() = default;

  /// Whether AAO is running: its web API accepts a connection.
  virtual bool running() = 0;

  /// Runs the start script, which asks Windows for the administrator
  /// permission (a prompt on the sim PC). Returns false and fills [error]
  /// when the script could not be run. It does not wait for AAO.
  virtual bool start(std::string* error) = 0;
};

}  // namespace flightsim_aide
