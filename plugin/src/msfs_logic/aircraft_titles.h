#pragma once

#include <optional>
#include <string>
#include <vector>

namespace flightsim_aide {

/// A title as it is compared: trimmed, and ASCII letters in lower case.
std::string normalizeTitle(const std::string& title);

/// The `Title=` values of an `aircraft.cfg` (one per `[FLTSIM.n]` section), in
/// file order, without the quotes. Never throws: a line it does not understand
/// is skipped. A UTF-8 byte order mark and CR LF line ends are accepted.
std::vector<std::string> parseCfgTitles(const std::string& cfgText);

/// The lookup file `aircraft_titles.txt` (plugin/PROTOCOL.md section 11,
/// D-90): for each checklist file (named for its package folder, without
/// `_clist.txt`) the titles of the aircraft that use it, in two kinds.
///
/// * **system** titles are found by the companion in the package folder's
///   `aircraft.cfg` files; the companion rewrites them on every scan, so one
///   that is no longer in the package disappears.
/// * **user** titles are picked by the person in the app and are never removed
///   except by the person.
///
/// Text format, UTF-8, one entry per line:
///
///     [sws-aircraft-pc12]
///     system: Pilatus PC-12/47 White Executive
///     user: C208B Passengers
///
/// A line that starts with `#`, a blank line and anything unknown are ignored.
class TitleBook {
 public:
  /// Never fails: an unreadable text gives an empty book.
  static TitleBook parse(const std::string& text);

  /// The file text, with a short comment on top. `parse(serialize())` is the
  /// same book.
  std::string serialize() const;

  /// The checklist a title belongs to, or none. A user title beats a system
  /// one (the person said so); within a kind the first checklist in file
  /// order wins. Titles compare by [normalizeTitle].
  std::optional<std::string> find(const std::string& title) const;

  /// Like [find] but looks at system titles only: what the sim's own rules say.
  std::optional<std::string> findSystem(const std::string& title) const;

  bool hasChecklist(const std::string& name) const;

  /// The checklists in file order.
  std::vector<std::string> checklists() const;

  /// Adds an empty entry when [name] is not there yet. True when the book changed.
  bool ensure(const std::string& name);

  /// Replaces the system titles of [name] (the entry is added if needed).
  /// Duplicates are dropped. True when the book changed.
  bool setSystemTitles(const std::string& name, const std::vector<std::string>& titles);

  /// Adds [title] as a user title of [name] (the entry is added if needed) and
  /// takes the same title away from every other checklist's user titles, so a
  /// new pick replaces an earlier one. True when the book changed.
  bool addUserTitle(const std::string& name, const std::string& title);

  /// Removes [title] from every checklist's user titles. True when one was removed.
  bool removeUserTitle(const std::string& title);

  /// Drops the entries of checklists that are not in [names]. True when one was dropped.
  bool keepOnly(const std::vector<std::string>& names);

  /// The titles of [name], for tests and for the app's list.
  std::vector<std::string> systemTitles(const std::string& name) const;
  std::vector<std::string> userTitles(const std::string& name) const;

 private:
  struct Entry {
    std::string name;
    std::vector<std::string> system;
    std::vector<std::string> user;
  };
  Entry* entry(const std::string& name);
  const Entry* entry(const std::string& name) const;

  std::vector<Entry> entries_;
};

}  // namespace flightsim_aide
