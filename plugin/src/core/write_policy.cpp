#include "write_policy.h"

#include <cstring>

namespace flightsim_aide {

bool isWriteDenied(const std::string& name) {
  static const char* const kDenied[] = {"sim/operation/", "sim/system/", "sim/replay/", "sim/network/"};
  for (const char* prefix : kDenied) {
    if (name.compare(0, std::strlen(prefix), prefix) == 0) return true;
  }
  // The Hot Start CL650 keeps each switch's raw state in a CL650/.../<switch>_value dataref. Writing it crashes the aircraft's
  // own plugin (an assertion in its switch code takes X-Plane down, seen live 2026-12-26). A switch is changed by its command.
  if (name.compare(0, 6, "CL650/") == 0) {
    const size_t bracket = name.find('[');
    const std::string base = bracket == std::string::npos ? name : name.substr(0, bracket);
    static const char kValue[] = "_value";
    const size_t n = sizeof(kValue) - 1;
    if (base.size() >= n && base.compare(base.size() - n, n, kValue) == 0) return true;
  }
  return false;
}

}  // namespace flightsim_aide
