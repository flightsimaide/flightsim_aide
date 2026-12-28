#include <string>
#include <vector>

#include "address_filter.h"
#include "doctest.h"
#include "network_info.h"

using namespace flightsim_aide;

TEST_CASE("the adapter list holds valid IPv4 addresses") {
  const std::vector<NetAdapter> list = listNetAdapters();
  for (const NetAdapter& a : list) {
    CAPTURE(a.address);
    CHECK(parseIpv4(a.address).has_value());
  }
}

TEST_CASE("an adapter with a LAN address that is up is a good sign, with no warning") {
  const std::string t = describeNetAdapters({{"Ethernet 2", "192.168.50.116", true, false},
                                             {"Loopback", "127.0.0.1", true, true}});
  CHECK(t.find("  Ethernet 2  192.168.50.116  up\n") != std::string::npos);
  CHECK(t.find("  Loopback  127.0.0.1  up  (loopback)\n") != std::string::npos);
  CHECK(t.find("WARNING") == std::string::npos);
}

TEST_CASE("an address outside the LAN ranges is marked, and no LAN adapter gives a warning") {
  const std::string t = describeNetAdapters({{"Wi-Fi", "169.254.3.4", true, false}, {"Cellular", "100.64.1.2", true, false}});
  CHECK(t.find("169.254.3.4  up  (not a LAN address)") != std::string::npos);
  CHECK(t.find("100.64.1.2  up  (not a LAN address)") != std::string::npos);
  CHECK(t.find("WARNING: no adapter is up with a LAN address") != std::string::npos);
}

TEST_CASE("a LAN adapter that is down does not count") {
  const std::string t = describeNetAdapters({{"Ethernet", "10.1.2.3", false, false}});
  CHECK(t.find("10.1.2.3  down") != std::string::npos);
  CHECK(t.find("WARNING") != std::string::npos);
}

TEST_CASE("172.16 to 172.31 are LAN, 172.32 is not") {
  CHECK(describeNetAdapters({{"a", "172.17.96.1", true, false}}).find("WARNING") == std::string::npos);
  CHECK(describeNetAdapters({{"a", "172.32.0.1", true, false}}).find("WARNING") != std::string::npos);
}

TEST_CASE("an empty list says the system call failed") {
  const std::string t = describeNetAdapters({});
  CHECK(t.find("none found") != std::string::npos);
  CHECK(t.find("WARNING") != std::string::npos);
}
