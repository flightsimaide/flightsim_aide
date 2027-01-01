#include <chrono>
#include <filesystem>
#include <fstream>

#include "doctest.h"
#include "folder_catalog.h"
#include "router.h"

using namespace flightsim_aide;
namespace fs = std::filesystem;

namespace {

struct Hangar {
  fs::path root;
  Hangar() {
    root = fs::temp_directory_path() /
           ("fsaide_catalog_" + std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
    fs::create_directories(root / "Aircraft");
  }
  ~Hangar() {
    std::error_code ec;
    fs::remove_all(root, ec);
  }
  void write(const std::string& relative, const std::string& text) const {
    const fs::path file = root / "Aircraft" / relative;
    fs::create_directories(file.parent_path());
    std::ofstream out(file, std::ios::binary);
    out << text;
  }
  std::string folder() const { return (root / "Aircraft").u8string(); }
  // The test's own rule: `clist.txt` next to the aircraft.
  FolderCatalog catalog() const {
    return FolderCatalog(folder(), [](const std::string& acf) {
      const fs::path file = fs::u8path(acf).parent_path() / "clist.txt";
      return fs::exists(file) ? file.u8string() : std::string();
    });
  }
  std::string path(const std::string& relative) const { return folder() + "/" + relative; }
};

Request post(const std::string& body) {
  Request r;
  r.method = "POST";
  r.path = "/v1/installed-checklist";
  r.body = body;
  return r;
}

std::string quoted(const std::string& path) {
  std::string out = "{\"aircraftPath\":\"";
  for (char c : path) {
    if (c == '\\' || c == '"') out += '\\';
    out += c;
  }
  return out + "\"}";
}

}  // namespace

TEST_CASE("the catalog holds the aircraft that have a checklist") {
  Hangar hangar;
  hangar.write("Maker/Jet/Jet.acf",
               "P acf/_name Jet\nP acf/_manufacturer Maker\nP acf/_ICAO JET1\nP acf/_descrip A jet\n"
               "P acf/_is_airliner 1\n");
  hangar.write("Maker/Jet/clist.txt", "sw_checklist:A\n");
  hangar.write("Maker/Bare/Bare.acf", "P acf/_name Bare\n");
  FolderCatalog catalog = hangar.catalog();
  const std::vector<CatalogAircraft> list = catalog.list();
  REQUIRE(list.size() == 1);
  CHECK(list[0].aircraftPath == hangar.path("Maker/Jet/Jet.acf"));
  CHECK(list[0].name == "Jet");
  CHECK(list[0].manufacturer == "Maker");
  CHECK(list[0].icao == "JET1");
  CHECK(list[0].description == "A jet");
  CHECK(list[0].categories == std::vector<std::string>{"airliner"});
  CHECK(list[0].checklistSize == 15);
  CHECK(list[0].checklistModified > 0);
}

TEST_CASE("only a listed aircraft gets its checklist") {
  Hangar hangar;
  hangar.write("Jet/Jet.acf", "P acf/_name Jet\n");
  hangar.write("Jet/clist.txt", "sw_checklist:A\n");
  FolderCatalog catalog = hangar.catalog();
  CHECK(catalog.checklist(hangar.path("Jet/Jet.acf")).text == "sw_checklist:A\n");
  for (const std::string& other : {hangar.path("Jet/clist.txt"), std::string("Jet/Jet.acf"),
                                   hangar.path("Jet/../Jet/Jet.acf"), std::string()}) {
    CHECK(catalog.checklist(other).status == CatalogChecklist::Status::unknownAircraft);
  }
}

TEST_CASE("the installed paths answer only with a catalog") {
  Hangar hangar;
  hangar.write("Jet/Jet.acf", "P acf/_name Jet\n");
  hangar.write("Jet/clist.txt", "sw_checklist:A\n");
  FolderCatalog catalog = hangar.catalog();
  const CacheData cache;
  const ServerInfo info;
  Request get;
  get.method = "GET";
  get.path = "/v1/installed";
  CHECK(route(get, cache, info).status == 404);
  const Response listed = route(get, cache, info, nullptr, &catalog);
  CHECK(listed.status == 200);
  CHECK(listed.body.find("\"name\":\"Jet\"") != std::string::npos);

  const Response file = route(post(quoted(hangar.path("Jet/Jet.acf"))), cache, info, nullptr, &catalog);
  CHECK(file.status == 200);
  CHECK(file.body == "sw_checklist:A\n");
  CHECK(file.header("Content-Length") == "15");
  CHECK(route(post(quoted("nothing")), cache, info, nullptr, &catalog).status == 404);
  CHECK(route(post("{}"), cache, info, nullptr, &catalog).status == 400);
  CHECK(route(post("x"), cache, info, nullptr, &catalog).status == 400);
  Request wrong = get;
  wrong.path = "/v1/installed-checklist";
  CHECK(route(wrong, cache, info, nullptr, &catalog).status == 405);
}
