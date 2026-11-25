#include <chrono>
#include <filesystem>
#include <fstream>

#include "aircraft_checklists.h"
#include "doctest.h"

using namespace flightsim_aide;
namespace fs = std::filesystem;

namespace {

struct Tree {
  fs::path root;
  Tree() {
    root = fs::temp_directory_path() /
           ("fsaide_xpchoice_" + std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
    fs::create_directories(root / "plane");
    fs::create_directories(root / "prefs");
  }
  ~Tree() {
    std::error_code ec;
    fs::remove_all(root, ec);
  }
  void write(const std::string& relative, const std::string& text) const {
    std::ofstream out(root / relative, std::ios::binary);
    out << text;
  }
  std::string acf() const { return (root / "plane" / "Cessna_172SP.acf").u8string(); }
  std::string folder() const { return (root / "plane").u8string(); }
  std::string book() const { return (root / "prefs" / "picks.txt").u8string(); }
  std::string file(const std::string& name) const { return (root / "plane" / name).u8string(); }
};

void load(Cache& cache, const Tree& tree, const std::string& acf = "") {
  CacheData data;
  data.aircraftPath = acf.empty() ? tree.acf() : acf;
  data.description = "Cessna 172";
  cache.update(data);
}

}  // namespace

TEST_CASE("the default is the XChecklist order") {
  Tree tree;
  Cache cache;
  AircraftChecklists checklists(cache, tree.book());
  CHECK(checklists.resolve(tree.acf()).empty());
  tree.write("plane/clist.txt", "x");
  CHECK(checklists.resolve(tree.acf()) == tree.file("clist.txt"));
  tree.write("plane/Cessna_172SP_clist.txt", "x");
  CHECK(checklists.resolve(tree.acf()) == tree.file("Cessna_172SP_clist.txt"));
}

TEST_CASE("the list holds the checklist files of the aircraft folder, sorted without case") {
  Tree tree;
  tree.write("plane/b_clist.txt", "x");
  tree.write("plane/A_clist.txt", "x");
  tree.write("plane/clist.txt", "x");
  tree.write("plane/notes.txt", "x");
  tree.write("plane/_clist.txt", "x");
  fs::create_directories(tree.root / "plane" / "dir_clist.txt");
  Cache cache;
  load(cache, tree);
  AircraftChecklists checklists(cache, tree.book());
  const auto listing = checklists.list();
  CHECK(listing.checklists == std::vector<std::string>{"A_clist.txt", "b_clist.txt", "clist.txt"});
  CHECK(listing.title == "Cessna 172");
  CHECK(listing.folder == tree.folder());
}

TEST_CASE("without an aircraft the list is empty and a pick is refused") {
  Tree tree;
  Cache cache;
  AircraftChecklists checklists(cache, tree.book());
  CHECK(checklists.list().checklists.empty());
  CHECK(checklists.choose(std::string("a_clist.txt")) == ChecklistChoice::Outcome::noAircraft);
}

TEST_CASE("a pick is used, kept in the file and survives a new object") {
  Tree tree;
  tree.write("plane/Cessna_172SP_clist.txt", "x");
  tree.write("plane/short_clist.txt", "y");
  Cache cache;
  load(cache, tree);
  const int64_t before = cache.generation();
  {
    AircraftChecklists checklists(cache, tree.book());
    CHECK(checklists.choose(std::string("short_clist.txt")) == ChecklistChoice::Outcome::ok);
    CHECK(checklists.resolve(tree.acf()) == tree.file("short_clist.txt"));
    CHECK(cache.snapshot().checklistPath == tree.file("short_clist.txt"));
    CHECK(cache.generation() != before);
  }
  AircraftChecklists again(cache, tree.book());
  CHECK(again.resolve(tree.acf()) == tree.file("short_clist.txt"));
  // Taking the pick back returns to the default.
  CHECK(again.choose(std::nullopt) == ChecklistChoice::Outcome::ok);
  CHECK(again.resolve(tree.acf()) == tree.file("Cessna_172SP_clist.txt"));
  AircraftChecklists third(cache, tree.book());
  CHECK(third.resolve(tree.acf()) == tree.file("Cessna_172SP_clist.txt"));
}

TEST_CASE("a name that is not in the list is refused, and a path never is a name") {
  Tree tree;
  tree.write("plane/a_clist.txt", "x");
  tree.write("plane/b_clist.txt", "x");
  Cache cache;
  load(cache, tree);
  AircraftChecklists checklists(cache, tree.book());
  CHECK(checklists.choose(std::string("nope_clist.txt")) == ChecklistChoice::Outcome::unknownChecklist);
  CHECK(checklists.choose(std::string("../a_clist.txt")) == ChecklistChoice::Outcome::unknownChecklist);
  CHECK(checklists.choose(std::string("notes.txt")) == ChecklistChoice::Outcome::unknownChecklist);
  CHECK_FALSE(fs::exists(tree.book()));
}

TEST_CASE("a picked file that is gone falls back to the default") {
  Tree tree;
  tree.write("plane/Cessna_172SP_clist.txt", "x");
  tree.write("plane/other_clist.txt", "y");
  Cache cache;
  load(cache, tree);
  AircraftChecklists checklists(cache, tree.book());
  REQUIRE(checklists.choose(std::string("other_clist.txt")) == ChecklistChoice::Outcome::ok);
  fs::remove(tree.root / "plane" / "other_clist.txt");
  CHECK(checklists.resolve(tree.acf()) == tree.file("Cessna_172SP_clist.txt"));
}

TEST_CASE("a pick belongs to one aircraft") {
  Tree tree;
  tree.write("plane/a_clist.txt", "x");
  tree.write("plane/b_clist.txt", "y");
  fs::create_directories(tree.root / "plane2");
  tree.write("plane2/Other.acf", "");
  tree.write("plane2/Other_clist.txt", "z");
  Cache cache;
  load(cache, tree);
  AircraftChecklists checklists(cache, tree.book());
  REQUIRE(checklists.choose(std::string("b_clist.txt")) == ChecklistChoice::Outcome::ok);
  const std::string other = (tree.root / "plane2" / "Other.acf").u8string();
  CHECK(checklists.resolve(other) == (tree.root / "plane2" / "Other_clist.txt").u8string());
}

TEST_CASE("an unreadable pick file means no picks, and a bad line is skipped") {
  Tree tree;
  tree.write("plane/a_clist.txt", "x");
  tree.write("plane/b_clist.txt", "y");
  tree.write("prefs/picks.txt", "# comment\nno tab here\n../b_clist.txt\t" + tree.acf() + "\nb_clist.txt\t" + tree.acf() + "\n");
  Cache cache;
  load(cache, tree);
  AircraftChecklists checklists(cache, tree.book());
  CHECK(checklists.resolve(tree.acf()) == tree.file("b_clist.txt"));
}

TEST_CASE("a pick that cannot be saved is reported and still used") {
  Tree tree;
  tree.write("plane/a_clist.txt", "x");
  tree.write("plane/b_clist.txt", "y");
  Cache cache;
  load(cache, tree);
  std::string logged;
  AircraftChecklists checklists(cache, (tree.root / "missing" / "picks.txt").u8string(),
                                [&](const std::string& s) { logged += s; });
  CHECK(checklists.choose(std::string("b_clist.txt")) == ChecklistChoice::Outcome::ok);
  CHECK(logged.find("could not write") != std::string::npos);
  CHECK(checklists.resolve(tree.acf()) == tree.file("b_clist.txt"));
}

TEST_CASE("a pick that is not remembered is used, not written, and ends at the next load") {
  Tree tree;
  tree.write("plane/Cessna_172SP_clist.txt", "x");
  tree.write("plane/other_clist.txt", "y");
  Cache cache;
  load(cache, tree);
  AircraftChecklists checklists(cache, tree.book());
  CHECK(checklists.list().current == "Cessna_172SP_clist.txt");
  CHECK(checklists.choose(std::string("other_clist.txt"), false) == ChecklistChoice::Outcome::ok);
  CHECK(cache.snapshot().checklistPath == tree.file("other_clist.txt"));
  CHECK(checklists.list().current == "other_clist.txt");
  CHECK_FALSE(fs::exists(tree.book()));
  // The aircraft loads again: the default is back.
  CHECK(checklists.resolve(tree.acf()) == tree.file("Cessna_172SP_clist.txt"));
  CHECK(checklists.list().current == "Cessna_172SP_clist.txt");
}

TEST_CASE("a remembered pick wins over one that was not, and is written") {
  Tree tree;
  tree.write("plane/a_clist.txt", "x");
  tree.write("plane/b_clist.txt", "y");
  tree.write("plane/c_clist.txt", "z");
  Cache cache;
  load(cache, tree);
  AircraftChecklists checklists(cache, tree.book());
  REQUIRE(checklists.choose(std::string("b_clist.txt"), false) == ChecklistChoice::Outcome::ok);
  REQUIRE(checklists.choose(std::string("c_clist.txt"), true) == ChecklistChoice::Outcome::ok);
  CHECK(fs::exists(tree.book()));
  CHECK(checklists.resolve(tree.acf()) == tree.file("c_clist.txt"));
}

TEST_CASE("the list names the default file as the system's match, whatever is picked") {
  Tree tree;
  tree.write("plane/Cessna_172SP_clist.txt", "x");
  tree.write("plane/other_clist.txt", "y");
  Cache cache;
  load(cache, tree);
  AircraftChecklists checklists(cache, tree.book());
  REQUIRE(checklists.choose(std::string("other_clist.txt")) == ChecklistChoice::Outcome::ok);
  const auto listing = checklists.list();
  CHECK(listing.current == "other_clist.txt");
  CHECK(listing.system == "Cessna_172SP_clist.txt");
}
