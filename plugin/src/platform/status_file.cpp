#include "status_file.h"

#include <fstream>

namespace flightsim_aide {

bool writeStatusFile(const std::string& path, const std::string& text) {
  std::ofstream out(path, std::ios::trunc | std::ios::binary);
  out << text;
  return static_cast<bool>(out);
}

bool loadVerboseSetting(const std::string& path) {
  std::ifstream in(path);
  std::string line;
  while (std::getline(in, line)) {
    while (!line.empty() && (line.back() == '\r' || line.back() == ' ')) line.pop_back();
    if (line == "verbose=1") return true;
  }
  return false;
}

bool saveVerboseSetting(const std::string& path, bool verbose) {
  std::ofstream out(path, std::ios::trunc);
  out << "verbose=" << (verbose ? 1 : 0) << "\n";
  return static_cast<bool>(out);
}

}  // namespace flightsim_aide
