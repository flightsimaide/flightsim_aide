#pragma once

#include <functional>
#include <map>
#include <mutex>
#include <optional>
#include <string>
#include <vector>

#include "cache.h"
#include "checklist_choice.h"

namespace flightsim_aide {

/// Which checklist file of the loaded X-Plane aircraft is used (D-91). The
/// default is the XChecklist order (`<acf name>_clist.txt`, then `clist.txt`);
/// when the aircraft's folder has more files that end in `_clist.txt`, the
/// person can pick one. The pick is kept per `.acf` path in a file on the
/// simulator's PC, never in the app.
///
/// Thread rules: [resolve] runs on the sim thread, [list] and [choose] on
/// server threads. All of them take the same mutex.
class AircraftChecklists : public ChecklistChoice {
 public:
  using Log = std::function<void(const std::string&)>;

  /// [bookPath] is the file the picks are kept in (UTF-8); it need not exist.
  AircraftChecklists(Cache& cache, std::string bookPath, Log log = nullptr);

  /// The checklist file for [acfPath] after the aircraft was loaded: the picked
  /// file when it still exists, otherwise the first default that exists,
  /// otherwise empty. Full path in the separator style of [acfPath]. Forgets a
  /// pick that was not remembered.
  std::string resolve(const std::string& acfPath);

  /// The same answer for an aircraft that was not loaded: nothing is forgotten.
  std::string peek(const std::string& acfPath);

  /// The file names in the loaded aircraft's folder that can be picked
  /// (`*_clist.txt` and `clist.txt`), sorted without case; the aircraft's
  /// description; and the folder.
  Listing list() override;

  Outcome choose(const std::optional<std::string>& checklist, bool remember = true) override;

  /// The picks file's name.
  static const char* bookFileName() { return "flightsim_aide_checklists.txt"; }

 private:
  std::vector<std::string> namesIn(const std::string& acfPath) const;
  std::string resolveLocked(const std::string& acfPath);
  void loadLocked();
  bool saveLocked() const;

  Cache& cache_;
  std::string bookPath_;
  Log log_;
  mutable std::mutex mutex_;
  bool loaded_ = false;
  std::map<std::string, std::string> picks_;  // acf path -> file name
  std::map<std::string, std::string> temporary_;  // picks not remembered, until the aircraft loads again
};

}  // namespace flightsim_aide
