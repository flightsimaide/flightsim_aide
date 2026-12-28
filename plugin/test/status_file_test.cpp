#include <cstdio>
#include <filesystem>
#include <fstream>
#include <string>

#include "doctest.h"
#include "status_file.h"

using namespace flightsim_aide;

namespace {
std::string tempPath() {
  static int n = 0;
  return (std::filesystem::temp_directory_path() / ("flightsim_aide_status_test_" + std::to_string(++n) + ".txt")).string();
}
std::string slurp(const std::string& path) {
  std::ifstream in(path, std::ios::binary);
  return std::string(std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>());
}
}  // namespace

TEST_CASE("the status file is replaced, not appended to") {
  const std::string path = tempPath();
  REQUIRE(writeStatusFile(path, "first\nsecond\n"));
  CHECK(slurp(path) == "first\nsecond\n");
  REQUIRE(writeStatusFile(path, "x\n"));
  CHECK(slurp(path) == "x\n");
  std::remove(path.c_str());
}

TEST_CASE("an unwritable path is reported") { CHECK_FALSE(writeStatusFile("no/such/folder/status.txt", "x")); }

TEST_CASE("the verbose choice starts off and is read back") {
  CHECK_FALSE(loadVerboseSetting("this/path/does/not/exist.txt"));
  const std::string path = tempPath();
  std::ofstream(path) << "verbose=yes\n";
  CHECK_FALSE(loadVerboseSetting(path));
  REQUIRE(saveVerboseSetting(path, true));
  CHECK(loadVerboseSetting(path));
  REQUIRE(saveVerboseSetting(path, false));
  CHECK_FALSE(loadVerboseSetting(path));
  std::remove(path.c_str());
}
