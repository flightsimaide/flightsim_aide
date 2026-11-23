#include <algorithm>
#include <chrono>
#include <filesystem>
#include <fstream>

#include "doctest.h"
#include "folder_selector_files.h"

using namespace flightsim_aide;
namespace fs = std::filesystem;

namespace {

// A fresh folder under the system temp folder, removed again at the end.
struct TempTree {
  fs::path root;
  TempTree() {
    root = fs::temp_directory_path() /
           ("fsaide_selector_" + std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
    fs::create_directories(root / "checklists");
    fs::create_directories(root / "community");
  }
  ~TempTree() {
    std::error_code ec;
    fs::remove_all(root, ec);
  }
  std::string checklists() const { return (root / "checklists").u8string(); }
  std::string community() const { return (root / "community").u8string(); }

  void write(const fs::path& relative, const std::string& text) const {
    const fs::path path = root / relative;
    fs::create_directories(path.parent_path());
    std::ofstream out(path, std::ios::binary);
    out << text;
  }
};

}  // namespace

TEST_CASE("the checklist names are the files that end in _clist.txt, sorted") {
  TempTree tree;
  tree.write("checklists/beta-package_clist.txt", "x");
  tree.write("checklists/Alpha-package_clist.txt", "x");
  tree.write("checklists/clist.txt", "x");
  tree.write("checklists/notes.txt", "x");
  tree.write("checklists/_clist.txt", "x");
  tree.write("checklists/aircraft_titles.txt", "x");
  fs::create_directories(tree.root / "checklists" / "folder_clist.txt");
  FolderSelectorFiles files(tree.checklists(), tree.community());
  CHECK(files.checklistNames() == std::vector<std::string>{"Alpha-package", "beta-package"});
}

TEST_CASE("a missing checklists folder has no checklists") {
  TempTree tree;
  FolderSelectorFiles files((tree.root / "nope").u8string(), tree.community());
  CHECK(files.checklistNames().empty());
  CHECK(files.readBook().empty());
}

TEST_CASE("the titles of a package are read from every airplane folder") {
  TempTree tree;
  tree.write("community/test-package/SimObjects/Airplanes/Plane_A/aircraft.cfg",
             "[GENERAL]\natc_model=\"T1\"\n[FLTSIM.0]\nTitle=\"Test Plane Red\"\n[FLTSIM.1]\nTitle=\"Test Plane Blue\"\n");
  tree.write("community/test-package/SimObjects/Airplanes/Plane_B/aircraft.cfg",
             "[FLTSIM.0]\nTitle=\"Test Plane Cargo\"\n[FLTSIM.1]\nTitle=\"Test Plane Red\"\n");
  tree.write("community/test-package/SimObjects/Airplanes/Plane_C/readme.txt", "no cfg here");
  FolderSelectorFiles files(tree.checklists(), tree.community());
  const auto titles = files.packageTitles("test-package");
  REQUIRE(titles.has_value());
  CHECK(*titles == std::vector<std::string>{"Test Plane Red", "Test Plane Blue", "Test Plane Cargo"});
}

TEST_CASE("a package that is not in Community has no readable titles") {
  TempTree tree;
  FolderSelectorFiles files(tree.checklists(), tree.community());
  CHECK_FALSE(files.packageTitles("asobo-aircraft-test").has_value());
}

TEST_CASE("a package folder without SimObjects has an empty list, not none") {
  TempTree tree;
  fs::create_directories(tree.root / "community" / "empty-package");
  FolderSelectorFiles files(tree.checklists(), tree.community());
  const auto titles = files.packageTitles("empty-package");
  REQUIRE(titles.has_value());
  CHECK(titles->empty());
}

TEST_CASE("a name can never leave the Community folder") {
  TempTree tree;
  tree.write("outside/SimObjects/Airplanes/P/aircraft.cfg", "[FLTSIM.0]\nTitle=\"Outside\"\n");
  FolderSelectorFiles files(tree.checklists(), tree.community());
  CHECK_FALSE(files.packageTitles("..").has_value());
  CHECK_FALSE(files.packageTitles("../outside").has_value());
  CHECK_FALSE(files.packageTitles("..\\outside").has_value());
  CHECK_FALSE(files.packageTitles("").has_value());
}

TEST_CASE("the lookup file is written whole and read back") {
  TempTree tree;
  FolderSelectorFiles files(tree.checklists(), tree.community());
  CHECK(files.readBook().empty());
  CHECK(files.writeBook("[alpha]\nuser: Caf\xC3\xA9 Plane\n"));
  CHECK(files.readBook() == "[alpha]\nuser: Caf\xC3\xA9 Plane\n");
  CHECK(files.writeBook("[beta]\n"));
  CHECK(files.readBook() == "[beta]\n");
  CHECK_FALSE(fs::exists(tree.root / "checklists" / "aircraft_titles.txt.tmp"));
}

TEST_CASE("the lookup file cannot be written into a folder that is not there") {
  TempTree tree;
  FolderSelectorFiles files((tree.root / "nope").u8string(), tree.community());
  CHECK_FALSE(files.writeBook("x"));
}

TEST_CASE("titles are found at any depth, as in an MSFS 2024 package with presets") {
  TempTree tree;
  const std::string base = "community/test-package/SimObjects/Airplanes/plane";
  tree.write(base + "/common/config/aircraft.cfg",
             "[GENERAL]\natc_model=\"$$:Test\"\n[FLTSIM.0]\ntitle = \"Test Plane \" ; Variation name\n");
  tree.write(base + "/presets/vendor/stock/config/aircraft.cfg", "[FLTSIM.0]\ntitle = Test Plane Stock\n");
  tree.write(base + "/presets/vendor/stock_gps/config/AIRCRAFT.CFG", "[FLTSIM.0]\ntitle = Test Plane_(GPS)\n");
  tree.write(base + "/liveries/red/aircraft.cfg", "[FLTSIM.0]\ntitle = Test Plane Red\n");
  tree.write(base + "/presets/vendor/stock/config/notes.cfg", "[FLTSIM.0]\ntitle = Not An Aircraft\n");
  FolderSelectorFiles files(tree.checklists(), tree.community());
  const auto titles = files.packageTitles("test-package");
  REQUIRE(titles.has_value());
  auto sorted = *titles;
  std::sort(sorted.begin(), sorted.end());
  CHECK(sorted == std::vector<std::string>{"Test Plane", "Test Plane Red", "Test Plane Stock", "Test Plane_(GPS)"});
}
