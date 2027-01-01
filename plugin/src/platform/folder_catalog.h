#pragma once

#include <functional>
#include <string>
#include <vector>

#include "aircraft_catalog.h"

namespace flightsim_aide {

/// [AircraftCatalog] over the simulator's aircraft folder: every `.acf` below
/// it whose checklist [resolve] finds.
class FolderCatalog : public AircraftCatalog {
 public:
  /// The checklist file of an `.acf`, empty when it has none.
  using Resolve = std::function<std::string(const std::string&)>;

  /// [root] is the aircraft folder (UTF-8). Paths are `root/<relative>` with
  /// `/` below the root, which is how X-Plane spells a loaded aircraft.
  FolderCatalog(std::string root, Resolve resolve);

  std::vector<CatalogAircraft> list() override;
  CatalogChecklist checklist(const std::string& aircraftPath) override;

  /// How many folders below the root are searched.
  static constexpr int kMaxDepth = 5;

 private:
  /// The `.acf` files below the root, sorted.
  std::vector<std::string> acfFiles() const;

  std::string root_;
  Resolve resolve_;
};

}  // namespace flightsim_aide
