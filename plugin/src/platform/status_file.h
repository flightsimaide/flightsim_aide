#pragma once

#include <string>

namespace flightsim_aide {

/// The file the plugin rewrites, when something happened and at most every 2 seconds,
/// with its network status,
/// next to X-Plane's preferences, so it can be read when nothing can connect.
inline const char* statusFileName() { return "flightsim_aide_status.txt"; }

/// The remembered "Verbose connection log" menu choice.
inline const char* diagSettingFileName() { return "flightsim_aide_diag.txt"; }

/// Replaces the whole file with [text]. False on failure.
bool writeStatusFile(const std::string& path, const std::string& text);

/// True only when [path] holds the line `verbose=1`.
bool loadVerboseSetting(const std::string& path);

/// Writes `verbose=1` or `verbose=0`. False on failure.
bool saveVerboseSetting(const std::string& path, bool verbose);

}  // namespace flightsim_aide
