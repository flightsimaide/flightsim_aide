#pragma once

#include <string>
#include <vector>

namespace flightsim_aide {

/// One IPv4 address of this computer, as the operating system lists it.
struct NetAdapter {
  std::string name;     // "Ethernet 2", "en0", "eth0"
  std::string address;  // dotted quad
  bool up = false;      // the adapter reports itself operational
  bool loopback = false;
};

/// Every IPv4 address on this computer (Windows: GetAdaptersAddresses; macOS and
/// Linux: getifaddrs). Empty when the system call fails; never throws.
std::vector<NetAdapter> listNetAdapters();

/// One line per adapter, for Log.txt and the status file:
/// `  Ethernet 2  192.168.50.116  up` or `  vEthernet (Default Switch)  172.17.96.1  up  (not a LAN address)`.
/// Ends with a note when no adapter has a LAN address, which is the usual reason no
/// device can reach the plugin. [adapters] is a parameter so a test can pass its own.
std::string describeNetAdapters(const std::vector<NetAdapter>& adapters);

}  // namespace flightsim_aide
