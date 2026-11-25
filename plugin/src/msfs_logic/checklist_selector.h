#pragma once

#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <vector>

#include "aircraft_titles.h"

namespace flightsim_aide {

/// What the selector needs from the disk. Real folders in
/// [FolderSelectorFiles]; a fake in tests.
class SelectorFiles {
 public:
  virtual ~SelectorFiles() = default;

  /// The checklists that exist: the `<name>` of every `<name>_clist.txt` in the
  /// checklists folder, sorted.
  virtual std::vector<std::string> checklistNames() = 0;

  /// Every `Title=` of the `aircraft.cfg` files in the package folder `<name>`
  /// (`SimObjects/Airplanes/**/aircraft.cfg`, at any depth), or none when that folder cannot
  /// be read (not in Community, or an Official package, which is packed).
  virtual std::optional<std::vector<std::string>> packageTitles(const std::string& name) = 0;

  /// The text of `aircraft_titles.txt`, empty when there is none.
  virtual std::string readBook() = 0;

  /// Replaces `aircraft_titles.txt`. False when it could not be written.
  virtual bool writeBook(const std::string& text) = 0;
};

/// The result of looking for the checklist of the loaded aircraft.
struct Selection {
  /// The checklist's name (`<name>_clist.txt`), empty when none matched.
  std::string checklist;
  /// No match, and checklists exist that the person could pick.
  bool needsChoice = false;
};

/// Decides which checklist belongs to the loaded aircraft (D-90). Safe to call
/// from more than one thread: the sim thread resolves, a server thread chooses.
class ChecklistSelector {
 public:
  explicit ChecklistSelector(SelectorFiles& files) : files_(files) {}

  /// Looks [title] up in the lookup file; on a miss rescans the packages and
  /// looks again (D-90 (3)). Remembers [title] and [description] as the loaded
  /// aircraft until [setNoAircraft].
  Selection resolve(const std::string& title, const std::string& description);

  /// No aircraft is loaded.
  void setNoAircraft();

  bool aircraftLoaded() const;
  std::string title() const;
  std::string description() const;

  /// The checklists the person can pick from.
  std::vector<std::string> names();

  enum class Choice { ok, unknownChecklist, noAircraft };

  /// A pick for the loaded aircraft's title: a user title of [checklist]. An
  /// empty optional removes the user title again. With [remember] false the
  /// checklist is only used until the next [resolve] (the next load) and nothing
  /// is written (D-93). The name must be one of
  /// [names]; a pick never holds a path.
  Choice choose(const std::optional<std::string>& checklist, bool remember = true);

  /// The checklist the system titles give for the loaded title, whatever the
  /// person picked; empty when none.
  std::string systemMatch();

  /// What the loaded title resolves to now, with no scan.
  Selection current();

 private:
  Selection resolveLocked(const std::string& title, bool scan);
  void saveIfChanged(const TitleBook& book, bool changed);

  SelectorFiles& files_;
  mutable std::mutex mutex_;
  bool loaded_ = false;
  std::optional<std::string> override_;  // a pick that is not remembered
  std::string title_;
  std::string description_;
};

}  // namespace flightsim_aide
