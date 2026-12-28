#include "network_info.h"

#include <cstdint>
#include <cstdio>

#include "address_filter.h"

#if defined(_WIN32)
#include <winsock2.h>
#include <iphlpapi.h>
#include <ws2tcpip.h>
#include <windows.h>
#else
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>
#endif

namespace flightsim_aide {

namespace {

// True for an address a phone or tablet on the LAN can reach: private ranges,
// but not loopback and not link-local (169.254).
bool isLanAddress(const std::string& address) {
  const auto ip = parseIpv4(address);
  if (!ip) return false;
  const uint32_t a = *ip >> 24;
  const uint32_t b = (*ip >> 16) & 0xff;
  return a == 10 || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168);
}

}  // namespace

#if defined(_WIN32)

std::vector<NetAdapter> listNetAdapters() {
  std::vector<NetAdapter> out;
  ULONG size = 16 * 1024;
  std::vector<unsigned char> buffer(size);
  ULONG rc = GetAdaptersAddresses(AF_INET, GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER,
                                  nullptr, reinterpret_cast<IP_ADAPTER_ADDRESSES*>(buffer.data()), &size);
  if (rc == ERROR_BUFFER_OVERFLOW) {
    buffer.resize(size);
    rc = GetAdaptersAddresses(AF_INET, GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER,
                              nullptr, reinterpret_cast<IP_ADAPTER_ADDRESSES*>(buffer.data()), &size);
  }
  if (rc != NO_ERROR) return out;
  for (auto* a = reinterpret_cast<IP_ADAPTER_ADDRESSES*>(buffer.data()); a != nullptr; a = a->Next) {
    std::string name;
    if (a->FriendlyName != nullptr) {
      const int n = WideCharToMultiByte(CP_UTF8, 0, a->FriendlyName, -1, nullptr, 0, nullptr, nullptr);
      if (n > 1) {
        name.resize(static_cast<size_t>(n));
        WideCharToMultiByte(CP_UTF8, 0, a->FriendlyName, -1, &name[0], n, nullptr, nullptr);
        name.resize(static_cast<size_t>(n - 1));
      }
    }
    for (auto* u = a->FirstUnicastAddress; u != nullptr; u = u->Next) {
      if (u->Address.lpSockaddr == nullptr || u->Address.lpSockaddr->sa_family != AF_INET) continue;
      char text[INET_ADDRSTRLEN] = {0};
      const auto* sin = reinterpret_cast<const sockaddr_in*>(u->Address.lpSockaddr);
      if (InetNtopA(AF_INET, const_cast<IN_ADDR*>(&sin->sin_addr), text, sizeof text) == nullptr) continue;
      NetAdapter n;
      n.name = name;
      n.address = text;
      n.up = a->OperStatus == IfOperStatusUp;
      n.loopback = a->IfType == IF_TYPE_SOFTWARE_LOOPBACK;
      out.push_back(n);
    }
  }
  return out;
}

#else

std::vector<NetAdapter> listNetAdapters() {
  std::vector<NetAdapter> out;
  ifaddrs* list = nullptr;
  if (getifaddrs(&list) != 0) return out;
  for (ifaddrs* i = list; i != nullptr; i = i->ifa_next) {
    if (i->ifa_addr == nullptr || i->ifa_addr->sa_family != AF_INET) continue;
    char text[INET_ADDRSTRLEN] = {0};
    const auto* sin = reinterpret_cast<const sockaddr_in*>(i->ifa_addr);
    if (inet_ntop(AF_INET, &sin->sin_addr, text, sizeof text) == nullptr) continue;
    NetAdapter n;
    n.name = i->ifa_name != nullptr ? i->ifa_name : "";
    n.address = text;
    n.up = (i->ifa_flags & IFF_UP) != 0 && (i->ifa_flags & IFF_RUNNING) != 0;
    n.loopback = (i->ifa_flags & IFF_LOOPBACK) != 0;
    out.push_back(n);
  }
  freeifaddrs(list);
  return out;
}

#endif

std::string describeNetAdapters(const std::vector<NetAdapter>& adapters) {
  std::string out = "network adapters (IPv4):\n";
  bool lan = false;
  for (const NetAdapter& a : adapters) {
    out += "  " + (a.name.empty() ? std::string("(no name)") : a.name) + "  " + a.address + "  " +
           (a.up ? "up" : "down");
    if (a.loopback) {
      out += "  (loopback)";
    } else if (!isLanAddress(a.address)) {
      out += "  (not a LAN address)";
    } else if (a.up) {
      lan = true;
    }
    out += "\n";
  }
  if (adapters.empty()) out += "  none found: the system call failed\n";
  if (!lan) {
    out += "  WARNING: no adapter is up with a LAN address (10.x, 172.16-31.x or 192.168.x). The plugin will\n"
           "  refuse anything else, and no other device can reach it.\n";
  }
  return out;
}

}  // namespace flightsim_aide
