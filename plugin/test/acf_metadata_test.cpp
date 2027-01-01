#include <sstream>

#include "acf_metadata.h"
#include "doctest.h"

using flightsim_aide::AcfMetadata;
using flightsim_aide::readAcfMetadata;

TEST_CASE("an .acf gives its name, manufacturer and set category flags") {
  std::istringstream in(
      "I\r\n"
      "P acf/_ICAO CL60\r\n"
      "P acf/_is_airliner 0\r\n"
      "P acf/_is_experimental 1\r\n"
      "P acf/_is_general_aviation 1\r\n"
      "P acf/_is_glossy 1\r\n"
      "P acf/_manufacturer Bombardier\r\n"
      "P acf/_name Challenger 650\r\n"
      "P acf/_studio Hot Start\r\n"
      "P acf/_author Somebody Else\r\n");
  const AcfMetadata m = readAcfMetadata(in);
  CHECK(m.name == "Challenger 650");
  CHECK(m.developer == "Hot Start");
  CHECK(m.manufacturer == "Bombardier");
  CHECK(m.categories.size() == 2);
  CHECK(m.categories[0] == "general_aviation");
  CHECK(m.categories[1] == "experimental");
}

TEST_CASE("the author stands in for a missing studio") {
  std::istringstream in("P acf/_author Somebody\n");
  CHECK(readAcfMetadata(in).developer == "Somebody");
}

TEST_CASE("an .acf without the properties gives nothing") {
  std::istringstream in("P _wing/0/_dihedral 3.0\n");
  const AcfMetadata m = readAcfMetadata(in);
  CHECK(m.name.empty());
  CHECK(m.manufacturer.empty());
  CHECK(m.developer.empty());
  CHECK(m.categories.empty());
}
