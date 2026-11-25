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
    /// The listed name of the checklist in use now, empty when none. The app
    /// leaves it out of the choices.
    std::string current;
    /// The listed name the sim's own rules give for the loaded aircraft (MSFS:
    /// the system titles, ignoring the person's picks; X-Plane: the default
    /// file order), empty when none. Picking it needs no question.
    std::string system;
  };
  virtual Listing list() = 0;

  enum class Outcome { ok, unknownChecklist, noAircraft };

  /// `POST /v1/checklist-choice`: [checklist] is one of the listed names, or
  /// empty to take the person's earlier pick for the loaded title away.
  ///
  /// [remember] false (a name only) uses the checklist for the loaded aircraft
  /// until it is loaded again, and writes nothing to disk (D-93).
  virtual Outcome choose(const std::optional<std::string>& checklist, bool remember = true) = 0;
};

}  // namespace flightsim_aide
