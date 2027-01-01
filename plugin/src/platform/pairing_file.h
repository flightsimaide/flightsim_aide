#pragma once

#include <string>

namespace flightsim_aide {

/// The file next to X-Plane's preferences that keeps the paired devices (D-117).
inline const char* pairingFileName() { return "flightsim_aide_pairs.txt"; }

/// The whole text of [path]; empty when the file is missing or unreadable.
std::string loadPairingText(const std::string& path);

/// Replaces [path] with [text]. False on failure.
bool savePairingText(const std::string& path, const std::string& text);

}  // namespace flightsim_aide
