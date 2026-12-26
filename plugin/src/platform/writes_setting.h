#pragma once

#include <string>

namespace flightsim_aide {

/// The file next to X-Plane's preferences that remembers the "Allow writes"
/// menu choice (D-107).
inline const char* writesSettingFileName() { return "flightsim_aide_writes.txt"; }

/// True only when [path] holds the line `allow_writes=1`. A missing or
/// unreadable file, or any other content, is false: writes start off.
bool loadWritesSetting(const std::string& path);

/// Writes `allow_writes=1` or `allow_writes=0` to [path]. False on failure.
bool saveWritesSetting(const std::string& path, bool allowed);

}  // namespace flightsim_aide
