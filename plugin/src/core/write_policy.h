#pragma once

#include <string>

namespace flightsim_aide {

/// Names a client may never write or run, whatever the switch says
/// (plugin/PROTOCOL.md section 12, D-107): the simulator's own operation,
/// system, replay and network areas, and the CL650's `_value` datarefs. Names are case sensitive, as in X-Plane.
bool isWriteDenied(const std::string& name);

/// Writes allowed per client in one second; the next is `limit`.
constexpr int kMaxWritesPerSecond = 20;

/// A command left in `begin` is ended after this long.
constexpr int kBeginTimeoutSeconds = 10;

}  // namespace flightsim_aide
