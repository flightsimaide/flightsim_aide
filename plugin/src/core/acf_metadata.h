#pragma once

#include <istream>
#include <string>
#include <vector>

namespace flightsim_aide {

/// What an X-Plane `.acf` file says about what kind of aircraft it is.
struct AcfMetadata {
  std::string name;          // `acf/_name`
  std::string manufacturer;  // `acf/_manufacturer`
  std::string developer;     // `acf/_studio`, else `acf/_author`
  std::string icao;          // `acf/_ICAO`
  std::string description;   // `acf/_descrip`
  /// The `acf/_is_*` flags that are 1, as the protocol names them (section 4).
  std::vector<std::string> categories;
};

/// Reads the `P acf/_...` property lines of an `.acf`. Anything it does not
/// find stays empty.
AcfMetadata readAcfMetadata(std::istream& in);

}  // namespace flightsim_aide
