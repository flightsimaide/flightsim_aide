#include "aircraft_titles.h"
#include "doctest.h"

using namespace flightsim_aide;

TEST_CASE("a title compares trimmed and in lower case") {
  CHECK(normalizeTitle("  Hello World \t") == "hello world");
  CHECK(normalizeTitle("ABC") == normalizeTitle("abc"));
  CHECK(normalizeTitle("   ").empty());
}

TEST_CASE("the titles of an aircraft.cfg are the Title lines of the FLTSIM sections") {
  const std::string cfg =
      "[VERSION]\r\nmajor = 1\r\n\r\n"
      "[GENERAL]\r\natc_model = \"X1\"\r\ntitle = \"not a livery\"\r\n\r\n"
      "[FLTSIM.0]\r\nTitle=\"Test Plane Red\"\r\nmodel = \"a\"\r\n\r\n"
      "[fltsim.1]\r\n title = \"Test Plane Blue\" ; a comment\r\n\r\n"
      "[FLTSIM.2]\r\nTITLE=Test Plane Plain // trailing\r\n\r\n"
      "[FLTSIM.3]\r\nTitle=\"Test Plane Red\"\r\n"
      "[FLTSIM.4]\r\nTitle=\"\"\r\n";
  const std::vector<std::string> titles = parseCfgTitles(cfg);
  REQUIRE(titles.size() == 3);
  CHECK(titles[0] == "Test Plane Red");
  CHECK(titles[1] == "Test Plane Blue");
  CHECK(titles[2] == "Test Plane Plain");
}

TEST_CASE("a cfg with a byte order mark, no sections or junk gives what it can") {
  CHECK(parseCfgTitles("\xEF\xBB\xBF[FLTSIM.0]\nTitle=\"Bom Plane\"\n") == std::vector<std::string>{"Bom Plane"});
  CHECK(parseCfgTitles("").empty());
  CHECK(parseCfgTitles("Title=\"outside\"\n").empty());
  CHECK(parseCfgTitles("[FLTSIM.0]\nTitle\n=\n\x01\x02 garbage").empty());
}

TEST_CASE("the book round-trips through its text") {
  TitleBook book;
  book.setSystemTitles("alpha", {"One", "Two"});
  book.addUserTitle("alpha", "Three");
  book.ensure("beta");
  const TitleBook again = TitleBook::parse(book.serialize());
  CHECK(again.checklists() == std::vector<std::string>{"alpha", "beta"});
  CHECK(again.systemTitles("alpha") == std::vector<std::string>{"One", "Two"});
  CHECK(again.userTitles("alpha") == std::vector<std::string>{"Three"});
  CHECK(again.systemTitles("beta").empty());
  CHECK(again.serialize() == book.serialize());
}

TEST_CASE("the book reads a hand-edited file") {
  const TitleBook book = TitleBook::parse(
      "# a comment\r\n\r\nstray: before any section\r\n[alpha]\r\nSystem:  Plane A \r\nuser: Plane B\r\nnonsense\r\n"
      "[]\r\nuser: dropped\r\n[beta]\r\nuser:\r\n");
  CHECK(book.checklists() == std::vector<std::string>{"alpha", "beta"});
  CHECK(book.systemTitles("alpha") == std::vector<std::string>{"Plane A"});
  CHECK(book.userTitles("alpha") == std::vector<std::string>{"Plane B"});
  CHECK(book.userTitles("beta").empty());
  CHECK(TitleBook::parse("").checklists().empty());
}

TEST_CASE("find ignores case and blanks, and a user title beats a system title") {
  TitleBook book;
  book.setSystemTitles("alpha", {"Shared Livery"});
  book.setSystemTitles("beta", {"Beta Only"});
  CHECK(book.find("  shared LIVERY ") == std::optional<std::string>("alpha"));
  CHECK(book.find("beta only") == std::optional<std::string>("beta"));
  CHECK_FALSE(book.find("nothing").has_value());
  CHECK_FALSE(book.find("").has_value());
  book.addUserTitle("beta", "Shared Livery");
  CHECK(book.find("Shared Livery") == std::optional<std::string>("beta"));
}

TEST_CASE("the first checklist in file order wins when two list the same system title") {
  TitleBook book;
  book.setSystemTitles("alpha", {"Same"});
  book.setSystemTitles("beta", {"Same"});
  CHECK(book.find("Same") == std::optional<std::string>("alpha"));
}

TEST_CASE("a scan replaces the system titles and never touches the user titles") {
  TitleBook book;
  CHECK(book.setSystemTitles("alpha", {"Old", "Keep"}));
  book.addUserTitle("alpha", "Picked");
  CHECK_FALSE(book.setSystemTitles("alpha", {"Old", "Keep"}));
  CHECK(book.setSystemTitles("alpha", {"Keep", "New"}));
  CHECK(book.systemTitles("alpha") == std::vector<std::string>{"Keep", "New"});
  CHECK(book.userTitles("alpha") == std::vector<std::string>{"Picked"});
  CHECK(book.setSystemTitles("alpha", {}));
  CHECK(book.userTitles("alpha") == std::vector<std::string>{"Picked"});
}

TEST_CASE("a new pick replaces an earlier pick of the same title") {
  TitleBook book;
  book.ensure("alpha");
  book.ensure("beta");
  CHECK(book.addUserTitle("alpha", "Plane"));
  CHECK_FALSE(book.addUserTitle("alpha", "plane"));
  CHECK(book.addUserTitle("beta", "Plane"));
  CHECK(book.userTitles("alpha").empty());
  CHECK(book.userTitles("beta") == std::vector<std::string>{"Plane"});
  CHECK(book.removeUserTitle("PLANE"));
  CHECK_FALSE(book.removeUserTitle("Plane"));
  CHECK(book.userTitles("beta").empty());
}

TEST_CASE("keepOnly drops the entries of checklists that are gone") {
  TitleBook book;
  book.addUserTitle("alpha", "A");
  book.addUserTitle("beta", "B");
  CHECK(book.keepOnly({"beta", "gamma"}));
  CHECK(book.checklists() == std::vector<std::string>{"beta"});
  CHECK_FALSE(book.keepOnly({"beta"}));
}
