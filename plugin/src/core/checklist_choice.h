#pragma once

#include <optional>
#include <string>
#include <vector>

namespace flightsim_aide {

/// The list of checklists and the person's pick for the loaded aircraft
/// (plugin/PROTOCOL.md section 11). Microsoft Flight Simulator: the checklists
/// of the checklists folder (D-90). X-Plane: the checklist files in the aircraft's
/// folder (D-91). Without an implementation `/v1/checklists` and
/// `/v1/checklist-choice` do not exist (404).
///
/// Called from HTTP server threads. An implementation must be safe for that.
class ChecklistChoice {
 public:
  virtual ~ChecklistChoice() = default;

  /// The checklist names (MSFS: the `<name>` of `<name>_clist.txt`; X-Plane: the
  /// file names) and the loaded
  /// aircraft's title and the folder, for `GET /v1/checklists`. [title] is empty
  /// when no aircraft is loaded.
  struct Listing {
    std::vector<std::string> checklists;
    std::string title;
    /// The folder the checklist files are in, as the sim's PC has it; empty when
    /// not known. Shown to the person, never opened by the app.
    std::string folder;
  };
  virtual Listing list() = 0;

  enum class Outcome { ok, unknownChecklist, noAircraft };

  /// `POST /v1/checklist-choice`: [checklist] is one of the listed names, or
  /// empty to take the person's earlier pick for the loaded title away.
  virtual Outcome choose(const std::optional<std::string>& checklist) = 0;
};

}  // namespace flightsim_aide
