#pragma once

#include <cstdint>
#include <string>
#include <vector>

namespace flightsim_aide {

/// One aircraft of the simulator that has a checklist file (plugin/PROTOCOL.md
/// section 15).
struct CatalogAircraft {
  std::string aircraftPath;  // the `.acf`, spelled as the sim reports a loaded one
  std::string icao;
  std::string description;
  std::string name;
  std::string manufacturer;
  std::string developer;
  std::vector<std::string> categories;
  int64_t checklistModified = 0;  // epoch milliseconds UTC
  int64_t checklistSize = 0;
};

struct CatalogChecklist {
  enum class Status { ok, unknownAircraft, tooLarge, unreadable };
  Status status = Status::unknownAircraft;
  std::string text;  // raw bytes of the file
  int64_t modifiedMs = 0;
  int64_t size = 0;
};

/// The installed aircraft and their checklists. Without an implementation
/// `/v1/installed` and `/v1/installed-checklist` do not exist (404).
///
/// Called from HTTP server threads. An implementation must be safe for that.
class AircraftCatalog {
 public:
  virtual ~AircraftCatalog() = default;

  /// Every aircraft that has a checklist file, sorted by path.
  virtual std::vector<CatalogAircraft> list() = 0;

  /// The checklist of the aircraft [list] names [aircraftPath]. Any other text
  /// is unknownAircraft: the text is compared, never opened.
  virtual CatalogChecklist checklist(const std::string& aircraftPath) = 0;
};

}  // namespace flightsim_aide
