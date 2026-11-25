#include <map>

#include "checklist_selector.h"
#include "doctest.h"

using namespace flightsim_aide;

namespace {

// Folders in memory: which checklists exist, what each package folder holds,
// and the text of the lookup file.
class FakeFiles : public SelectorFiles {
 public:
  std::vector<std::string> checklists;
  std::map<std::string, std::vector<std::string>> packages;  // missing key: not readable
  std::string book;
  int scans = 0;
  int writes = 0;
  bool writeOk = true;

  std::vector<std::string> checklistNames() override { return checklists; }
  std::optional<std::vector<std::string>> packageTitles(const std::string& name) override {
    ++scans;
    const auto it = packages.find(name);
    if (it == packages.end()) return std::nullopt;
    return it->second;
  }
  std::string readBook() override { return book; }
  bool writeBook(const std::string& text) override {
    ++writes;
    if (writeOk) book = text;
    return writeOk;
  }
};

}  // namespace

TEST_CASE("a title in the lookup file loads its checklist without a scan") {
  FakeFiles files;
  files.checklists = {"alpha", "beta"};
  files.book = "[beta]\nsystem: Plane B\n";
  ChecklistSelector selector(files);
  const Selection s = selector.resolve("plane b", "Plane B");
  CHECK(s.checklist == "beta");
  CHECK_FALSE(s.needsChoice);
  CHECK(files.scans == 0);
  CHECK(files.writes == 0);
}

TEST_CASE("a miss scans the packages, finds the title and saves it as a system title") {
  FakeFiles files;
  files.checklists = {"alpha", "beta"};
  files.packages["alpha"] = {"Plane A1", "Plane A2"};
  files.packages["beta"] = {"Plane B"};
  ChecklistSelector selector(files);
  const Selection s = selector.resolve("Plane A2", "Plane A2");
  CHECK(s.checklist == "alpha");
  CHECK(files.scans == 2);
  const TitleBook saved = TitleBook::parse(files.book);
  CHECK(saved.systemTitles("alpha") == std::vector<std::string>{"Plane A1", "Plane A2"});
  CHECK(saved.systemTitles("beta") == std::vector<std::string>{"Plane B"});
}

TEST_CASE("a new livery added to a package is found by the second search") {
  FakeFiles files;
  files.checklists = {"alpha"};
  files.packages["alpha"] = {"Plane A1"};
  ChecklistSelector selector(files);
  CHECK(selector.resolve("Plane A1", "").checklist == "alpha");
  files.packages["alpha"] = {"Plane A1", "Plane A3"};
  CHECK(selector.resolve("Plane A3", "").checklist == "alpha");
  CHECK(TitleBook::parse(files.book).systemTitles("alpha").size() == 2);
}

TEST_CASE("a system title that left its package is removed, a user title stays") {
  FakeFiles files;
  files.checklists = {"alpha"};
  files.packages["alpha"] = {"Plane A1"};
  files.book = "[alpha]\nsystem: Gone\nsystem: Plane A1\nuser: Picked\n";
  ChecklistSelector selector(files);
  const Selection s = selector.resolve("Something Else", "");
  CHECK(s.checklist.empty());
  const TitleBook saved = TitleBook::parse(files.book);
  CHECK(saved.systemTitles("alpha") == std::vector<std::string>{"Plane A1"});
  CHECK(saved.userTitles("alpha") == std::vector<std::string>{"Picked"});
}

TEST_CASE("entries of checklists that no longer exist are dropped by the scan") {
  FakeFiles files;
  files.checklists = {"alpha"};
  files.packages["alpha"] = {"Plane A"};
  files.book = "[old]\nuser: Plane X\n[alpha]\n";
  ChecklistSelector selector(files);
  CHECK(selector.resolve("Nothing", "").needsChoice);
  CHECK(TitleBook::parse(files.book).checklists() == std::vector<std::string>{"alpha"});
}

TEST_CASE("no match with checklists to pick from asks for a choice") {
  FakeFiles files;
  files.checklists = {"asobo-aircraft-test"};  // an Official package: nothing to scan
  ChecklistSelector selector(files);
  const Selection s = selector.resolve("C208B Passengers", "C208B Passengers");
  CHECK(s.checklist.empty());
  CHECK(s.needsChoice);
  CHECK(TitleBook::parse(files.book).checklists() == std::vector<std::string>{"asobo-aircraft-test"});
}

TEST_CASE("no checklists at all means nothing to choose from") {
  FakeFiles files;
  ChecklistSelector selector(files);
  const Selection s = selector.resolve("Plane", "Plane");
  CHECK(s.checklist.empty());
  CHECK_FALSE(s.needsChoice);
}

TEST_CASE("an empty title never matches and never asks") {
  FakeFiles files;
  files.checklists = {"alpha"};
  files.book = "[alpha]\nuser: x\n";
  ChecklistSelector selector(files);
  const Selection s = selector.resolve("", "No title");
  CHECK(s.checklist.empty());
  CHECK_FALSE(s.needsChoice);
}

TEST_CASE("a pick is kept as a user title and found next time") {
  FakeFiles files;
  files.checklists = {"alpha", "beta"};
  ChecklistSelector selector(files);
  REQUIRE(selector.resolve("Plane X", "Plane X").needsChoice);
  CHECK(selector.choose(std::string("beta")) == ChecklistSelector::Choice::ok);
  CHECK(selector.current().checklist == "beta");
  CHECK(TitleBook::parse(files.book).userTitles("beta") == std::vector<std::string>{"Plane X"});

  // A new run reads the same file.
  ChecklistSelector again(files);
  const int scans = files.scans;
  CHECK(again.resolve("Plane X", "").checklist == "beta");
  CHECK(files.scans == scans);
}

TEST_CASE("a pick must name a listed checklist") {
  FakeFiles files;
  files.checklists = {"alpha"};
  ChecklistSelector selector(files);
  selector.resolve("Plane X", "");
  CHECK(selector.choose(std::string("zeta")) == ChecklistSelector::Choice::unknownChecklist);
  CHECK(selector.choose(std::string("..\\alpha")) == ChecklistSelector::Choice::unknownChecklist);
  CHECK(selector.choose(std::string("alpha_clist.txt")) == ChecklistSelector::Choice::unknownChecklist);
  CHECK(files.writes == 1);  // only the scan's write
}

TEST_CASE("a pick with no aircraft loaded is refused") {
  FakeFiles files;
  files.checklists = {"alpha"};
  ChecklistSelector selector(files);
  CHECK(selector.choose(std::string("alpha")) == ChecklistSelector::Choice::noAircraft);
  selector.resolve("Plane X", "");
  selector.setNoAircraft();
  CHECK(selector.choose(std::string("alpha")) == ChecklistSelector::Choice::noAircraft);
  CHECK_FALSE(selector.aircraftLoaded());
}

TEST_CASE("taking a pick back asks for a choice again") {
  FakeFiles files;
  files.checklists = {"alpha"};
  ChecklistSelector selector(files);
  selector.resolve("Plane X", "");
  selector.choose(std::string("alpha"));
  REQUIRE(selector.current().checklist == "alpha");
  CHECK(selector.choose(std::nullopt) == ChecklistSelector::Choice::ok);
  const Selection s = selector.current();
  CHECK(s.checklist.empty());
  CHECK(s.needsChoice);
}

TEST_CASE("a pick beats a system title of another checklist") {
  FakeFiles files;
  files.checklists = {"alpha", "beta"};
  files.packages["alpha"] = {"Plane X"};
  ChecklistSelector selector(files);
  REQUIRE(selector.resolve("Plane X", "").checklist == "alpha");
  selector.choose(std::string("beta"));
  CHECK(selector.resolve("Plane X", "").checklist == "beta");
  selector.choose(std::nullopt);
  CHECK(selector.resolve("Plane X", "").checklist == "alpha");
}

TEST_CASE("a lookup entry whose checklist file is gone is a miss") {
  FakeFiles files;
  files.checklists = {"alpha"};
  files.book = "[gone]\nuser: Plane X\n";
  ChecklistSelector selector(files);
  const Selection s = selector.resolve("Plane X", "");
  CHECK(s.checklist.empty());
  CHECK(s.needsChoice);
}

TEST_CASE("names lists the checklists and the loaded aircraft is remembered") {
  FakeFiles files;
  files.checklists = {"alpha", "beta"};
  ChecklistSelector selector(files);
  CHECK(selector.names() == std::vector<std::string>{"alpha", "beta"});
  selector.resolve("Plane X", "Plane X (Red)");
  CHECK(selector.aircraftLoaded());
  CHECK(selector.title() == "Plane X");
  CHECK(selector.description() == "Plane X (Red)");
}

TEST_CASE("a lookup file that cannot be written does not stop the match") {
  FakeFiles files;
  files.checklists = {"alpha"};
  files.packages["alpha"] = {"Plane A"};
  files.writeOk = false;
  ChecklistSelector selector(files);
  CHECK(selector.resolve("Plane A", "").checklist == "alpha");
}

TEST_CASE("a pick that is not remembered is used, writes nothing and ends at the next load") {
  FakeFiles files;
  files.checklists = {"alpha", "beta"};
  files.book = "[alpha]\nsystem: Plane A\n";
  ChecklistSelector selector(files);
  REQUIRE(selector.resolve("Plane A", "Plane A").checklist == "alpha");
  const std::string before = files.book;
  const int writes = files.writes;
  CHECK(selector.choose(std::string("beta"), false) == ChecklistSelector::Choice::ok);
  CHECK(selector.current().checklist == "beta");
  CHECK(files.book == before);
  CHECK(files.writes == writes);
  // The next load forgets it.
  CHECK(selector.resolve("Plane A", "Plane A").checklist == "alpha");
  CHECK(selector.current().checklist == "alpha");
}

TEST_CASE("a pick that is not remembered still has to name a listed checklist") {
  FakeFiles files;
  files.checklists = {"alpha"};
  ChecklistSelector selector(files);
  selector.resolve("Plane A", "");
  CHECK(selector.choose(std::string("nope"), false) == ChecklistSelector::Choice::unknownChecklist);
  CHECK(selector.current().needsChoice);
}

TEST_CASE("a remembered pick replaces a pick that was not remembered") {
  FakeFiles files;
  files.checklists = {"alpha", "beta"};
  ChecklistSelector selector(files);
  selector.resolve("Plane X", "");
  REQUIRE(selector.choose(std::string("alpha"), false) == ChecklistSelector::Choice::ok);
  REQUIRE(selector.choose(std::string("beta"), true) == ChecklistSelector::Choice::ok);
  CHECK(selector.current().checklist == "beta");
  CHECK(selector.resolve("Plane X", "").checklist == "beta");
}

TEST_CASE("the system match ignores a user pick") {
  FakeFiles files;
  files.checklists = {"alpha", "beta"};
  files.book = "[alpha]\nsystem: Plane A\n[beta]\nuser: Plane A\n";
  ChecklistSelector selector(files);
  CHECK(selector.resolve("Plane A", "Plane A").checklist == "beta");
  CHECK(selector.systemMatch() == "alpha");
  files.book = "[alpha]\nuser: Plane A\n";
  CHECK(selector.systemMatch().empty());
}
