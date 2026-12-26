#include "writes_setting.h"

#include <fstream>

namespace flightsim_aide {

bool loadWritesSetting(const std::string& path) {
  std::ifstream in(path);
  std::string line;
  while (std::getline(in, line)) {
    while (!line.empty() && (line.back() == '\r' || line.back() == ' ')) line.pop_back();
    if (line == "allow_writes=1") return true;
  }
  return false;
}

bool saveWritesSetting(const std::string& path, bool allowed) {
  std::ofstream out(path, std::ios::trunc);
  out << "allow_writes=" << (allowed ? 1 : 0) << "\n";
  return static_cast<bool>(out);
}

}  // namespace flightsim_aide
