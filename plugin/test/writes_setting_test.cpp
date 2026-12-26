#include <cstdio>
#include <filesystem>
#include <fstream>
#include <string>

#include "doctest.h"
#include "writes_setting.h"

using namespace flightsim_aide;

namespace {
std::string tempPath() {
  static int n = 0;
  return (std::filesystem::temp_directory_path() / ("flightsim_aide_writes_test_" + std::to_string(++n) + ".txt")).string();
}
}  // namespace

TEST_CASE("writes start off: no file, no content, or other content") {
  CHECK_FALSE(loadWritesSetting("this/path/does/not/exist.txt"));
  const std::string path = tempPath();
  std::ofstream(path) << "";
  CHECK_FALSE(loadWritesSetting(path));
  std::ofstream(path) << "allow_writes=yes\n";
  CHECK_FALSE(loadWritesSetting(path));
  std::remove(path.c_str());
}

TEST_CASE("the choice is saved and read back") {
  const std::string path = tempPath();
  REQUIRE(saveWritesSetting(path, true));
  CHECK(loadWritesSetting(path));
  REQUIRE(saveWritesSetting(path, false));
  CHECK_FALSE(loadWritesSetting(path));
  std::ofstream(path, std::ios::trunc) << "allow_writes=1\r\n";  // a file edited on Windows
  CHECK(loadWritesSetting(path));
  std::remove(path.c_str());
}
