#pragma once

#include <optional>
#include <string>
#include <vector>

namespace flightsim_aide {

/// What the Microsoft Flight Simulator companion adds to the protocol
/// (plugin/PROTOCOL.md section 11): the list of checklists and the person's pick
/// for the loaded aircraft. The X-Plane plugin has none, so for it
/// `/v1/checklists` and `/v1/checklist-choice` do not exist (404).
///
/// Called from HTTP server threads. An implementation must be safe for that.
class ChecklistChoice {
 public:
  virtual ~ChecklistChoice() = default;

  /// The checklist names (`<name>` of `<name>_clist.txt`) and the loaded
  /// aircraft's title, for `GET /v1/checklists`. [title] is empty when no
  /// aircraft is loaded.
  struct Listing {
    std::vector<std::string> checklists;
    std::string title;
  };
  virtual Listing list() = 0;

  enum class Outcome { ok, unknownChecklist, noAircraft };

  /// `POST /v1/checklist-choice`: [checklist] is one of the listed names, or
  /// empty to take the person's earlier pick for the loaded title away.
  virtual Outcome choose(const std::optional<std::string>& checklist) = 0;
};

}  // namespace flightsim_aide
