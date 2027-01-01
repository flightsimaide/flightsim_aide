#include "acf_metadata.h"

#include <algorithm>

namespace flightsim_aide {

namespace {

// Longer than any real name; a value past it is not worth sending.
constexpr size_t kMaxValue = 200;

const char* const kCategories[] = {"airliner", "general_aviation", "military", "experimental",
                                   "ultralight", "helicopter", "glider"};

}  // namespace

AcfMetadata readAcfMetadata(std::istream& in) {
  AcfMetadata found;
  bool flags[sizeof(kCategories) / sizeof(kCategories[0])] = {};
  const std::string prefix = "P acf/_";
  std::string line;
  std::string author;
  while (std::getline(in, line)) {
    if (line.compare(0, prefix.size(), prefix) != 0) continue;
    if (!line.empty() && line.back() == '\r') line.pop_back();
    const size_t space = line.find(' ', prefix.size());
    if (space == std::string::npos) continue;
    const std::string key = line.substr(prefix.size(), space - prefix.size());
    const std::string value = line.substr(space + 1);
    if (key == "name" && value.size() <= kMaxValue) {
      found.name = value;
    } else if (key == "manufacturer" && value.size() <= kMaxValue) {
      found.manufacturer = value;
    } else if (key == "studio" && value.size() <= kMaxValue) {
      found.developer = value;
    } else if (key == "ICAO" && value.size() <= kMaxValue) {
      found.icao = value;
    } else if (key == "descrip" && value.size() <= kMaxValue) {
      found.description = value;
    } else if (key == "author" && value.size() <= kMaxValue) {
      author = value;
    } else if (key.compare(0, 3, "is_") == 0 && value == "1") {
      for (size_t i = 0; i < std::size(kCategories); ++i) {
        if (key.compare(3, std::string::npos, kCategories[i]) == 0) flags[i] = true;
      }
    }
  }
  for (size_t i = 0; i < std::size(kCategories); ++i) {
    if (flags[i]) found.categories.emplace_back(kCategories[i]);
  }
  if (found.developer.empty()) found.developer = author;
  return found;
}

}  // namespace flightsim_aide
