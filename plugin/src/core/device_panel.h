#pragma once

#include <string>
#include <vector>

#include "pairing.h"

namespace flightsim_aide {

/// What a click on the in-sim device window does (D-118).
struct PanelAction {
  enum class Kind {
    none,
    approveRead,   // [id] is a request id
    approveWrite,  // [id] is a request id
    deny,          // [id] is a request id
    makeRead,      // [id] is a device id
    makeWrite,     // [id] is a device id
    forget,        // [id] is a device id
    forgetAll,
    close,         // the shell closes the window
  };
  Kind kind = Kind::none;
  std::string id;
};

struct PanelButton {
  std::string label;
  PanelAction action;
};

/// One line of the window: [text], a smaller [detail] under it and buttons on the right.
struct PanelRow {
  enum class Style { title, heading, device, note, footer };
  Style style = Style::note;
  std::string text;
  std::string detail;
  std::vector<PanelButton> buttons;
};

/// "Samsung SM-T380 (Android 11)": what the person knows the device by.
std::string describeDevice(const std::string& name, const std::string& details);
/// "192.168.1.23, on your local network" or "203.0.113.5, not on your local network".
std::string describeAddress(const std::string& address);

/// The window's rows for the present state: requests waiting, then devices.
/// No drawing and no X-Plane here, so the shell only measures and paints.
std::vector<PanelRow> buildPanel(Pairing& pairing);

/// Carries out a click. False when it was [none] or [close], or the target is gone.
bool applyPanelAction(Pairing& pairing, const PanelAction& action);

}  // namespace flightsim_aide
