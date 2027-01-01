#include <cstdio>
#include <filesystem>

#include "doctest.h"
#include "pairing.h"
#include "pairing_file.h"

using namespace flightsim_aide;

TEST_CASE("the allowed devices survive a restart through the file") {
  const std::string path =
      (std::filesystem::temp_directory_path() / "flightsim_aide_pairs_test.txt").string();
  std::remove(path.c_str());
  CHECK(loadPairingText(path).empty());
  int64_t now = 0;
  Pairing first([&now] { return now; });
  const PairOutcome ask = first.request("Tab", "Android 11", "192.168.1.9");
  REQUIRE(first.approve(ask.requestId, Access::write));
  const PairOutcome done = first.poll(ask.requestId);
  REQUIRE(savePairingText(path, first.serialize()));
  Pairing second([&now] { return now; });
  second.load(loadPairingText(path));
  CHECK(second.installId() == first.installId());
  CHECK(second.mayWrite(done.token));
  CHECK(second.devices()[0].details == "Android 11");
  std::remove(path.c_str());
}
