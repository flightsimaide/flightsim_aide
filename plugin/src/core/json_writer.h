#pragma once

#include "aircraft_catalog.h"
#include <cstdint>
#include <string>
#include <vector>

namespace flightsim_aide {

/// Fields of GET /v1/hello (plugin/PROTOCOL.md section 2).
struct HelloInfo {
  /// Says which product answered: other plugins use the same ports and an almost
  /// identical hello (D-119).
  std::string product = "flightsim_aide";
  std::string simKind = "xplane";
  std::string simVersion;
  /// `windows`, `macos` or `linux`; left out of the answer when empty.
  std::string os;
  std::string pluginVersion;
  /// Random text picked when X-Plane starts; the app tells a restart from a dropped link by it.
  std::string runId;
  int port = 0;
  /// Subscriptions one stream connection may hold (section 9); 0 leaves the field out.
  int maxSubscriptions = 0;
  /// Whether clients may write right now: 1 yes, 0 no, -1 this companion cannot write (field left out).
  int writes = -1;
  /// Pairing (D-118): 1 the request carried a valid token, 0 it did not, -1 this companion does not pair (fields left out).
  int paired = -1;
  /// What the token allows: `read` or `write`; empty when not paired.
  std::string access;
  std::string installId;
};

/// Fields of GET /v1/aircraft (section 4). The three checklist fields are
/// written only when [hasChecklist] is true.
struct AircraftInfo {
  int64_t generation = 0;
  std::string icao;
  std::string description;
  std::string aircraftPath;
  bool hasChecklist = false;
  std::string checklistPath;
  int64_t checklistModified = 0;  // epoch milliseconds UTC
  int64_t checklistSize = 0;
  /// Microsoft Flight Simulator only: no checklist matched the loaded aircraft
  /// and the person can pick one (section 11). Written only when true.
  bool choiceNeeded = false;
  /// X-Plane, from the `.acf` (section 4); written only when not empty.
  std::string name;
  std::string manufacturer;
  std::string developer;
  std::vector<std::string> categories;
};

/// A JSON string literal with quotes. Escapes `"`, `\` and C0 control
/// characters; bytes of 0x80 and above (UTF-8) pass through unchanged.
std::string jsonString(const std::string& s);

std::string helloJson(const HelloInfo& h);
std::string aircraftJson(const AircraftInfo& a);

/// `{"checklists":["a","b"],"title":"<loaded title>","folder":"<path>"}` (section 11);
/// `folder`, `current` and `system` are left out when empty.
std::string checklistsJson(const std::vector<std::string>& checklists, const std::string& title,
                           const std::string& folder = "", const std::string& current = "",
                           const std::string& system = "");

/// `{"error":"<code>","message":"<text>"}`.
std::string errorJson(const std::string& code, const std::string& message);

/// The body of `GET /v1/installed`.
std::string installedJson(const std::vector<CatalogAircraft>& aircraft);

}  // namespace flightsim_aide
