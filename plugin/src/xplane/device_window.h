#pragma once

#include <functional>
#include <string>

namespace flightsim_aide {

class Pairing;

/// The window in the simulator where the user answers a device that asks to
/// connect and sees what each allowed device may do (D-118). It opens by itself
/// when a new request arrives and from the Plugins > FlightSim Aide menu.
/// All calls come from the sim thread (the flight loop, the menu, X-Plane's own
/// window callbacks).
class DeviceWindow {
 public:
  using Log = std::function<void(const std::string&)>;

  /// Creates the window, hidden. [pairing] must outlive it.
  static void create(Pairing* pairing, Log log);
  static void destroy();

  /// Opens it and brings it to the front.
  static void show();
  /// Once per flight loop: opens it for a request it has not shown yet and
  /// keeps its height to the rows.
  static void tick();
};

}  // namespace flightsim_aide
