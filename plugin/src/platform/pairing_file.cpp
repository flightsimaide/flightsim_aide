#include "pairing_file.h"

#include <fstream>
#include <iterator>

namespace flightsim_aide {

std::string loadPairingText(const std::string& path) {
  std::ifstream in(path, std::ios::binary);
  if (!in) return "";
  return std::string(std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>());
}

bool savePairingText(const std::string& path, const std::string& text) {
  std::ofstream out(path, std::ios::trunc | std::ios::binary);
  out << text;
  return static_cast<bool>(out);
}

}  // namespace flightsim_aide
