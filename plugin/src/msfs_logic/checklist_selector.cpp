#include "checklist_selector.h"

#include <algorithm>

namespace flightsim_aide {

namespace {

bool contains(const std::vector<std::string>& list, const std::string& value) {
  return std::find(list.begin(), list.end(), value) != list.end();
}

}  // namespace

void ChecklistSelector::saveIfChanged(const TitleBook& book, bool changed) {
  if (changed) files_.writeBook(book.serialize());
}

Selection ChecklistSelector::resolveLocked(const std::string& title, bool scan) {
  Selection out;
  const std::vector<std::string> names = files_.checklistNames();
  TitleBook book = TitleBook::parse(files_.readBook());

  // 1. The lookup file, as it is.
  if (const auto hit = book.find(title)) {
    if (contains(names, *hit)) {
      out.checklist = *hit;
      return out;
    }
  }
  if (scan) {
    // 2. Read the packages again. New titles come in, system titles that are
    // gone go out, user titles stay.
    bool changed = book.keepOnly(names);
    for (const std::string& name : names) {
      const auto titles = files_.packageTitles(name);
      changed = book.setSystemTitles(name, titles ? *titles : std::vector<std::string>()) || changed;
    }
    saveIfChanged(book, changed);
    if (const auto hit = book.find(title)) {
      if (contains(names, *hit)) {
        out.checklist = *hit;
        return out;
      }
    }
  }
  // 3. Nothing matched: the person can pick, if there is anything to pick.
  out.needsChoice = !names.empty() && !title.empty();
  return out;
}

Selection ChecklistSelector::resolve(const std::string& title, const std::string& description) {
  std::lock_guard<std::mutex> lock(mutex_);
  loaded_ = true;
  title_ = title;
  description_ = description;
  return resolveLocked(title, true);
}

void ChecklistSelector::setNoAircraft() {
  std::lock_guard<std::mutex> lock(mutex_);
  loaded_ = false;
  title_.clear();
  description_.clear();
}

bool ChecklistSelector::aircraftLoaded() const {
  std::lock_guard<std::mutex> lock(mutex_);
  return loaded_;
}

std::string ChecklistSelector::title() const {
  std::lock_guard<std::mutex> lock(mutex_);
  return title_;
}

std::string ChecklistSelector::description() const {
  std::lock_guard<std::mutex> lock(mutex_);
  return description_;
}

std::vector<std::string> ChecklistSelector::names() {
  std::lock_guard<std::mutex> lock(mutex_);
  return files_.checklistNames();
}

Selection ChecklistSelector::current() {
  std::lock_guard<std::mutex> lock(mutex_);
  return resolveLocked(title_, false);
}

ChecklistSelector::Choice ChecklistSelector::choose(const std::optional<std::string>& checklist) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (!loaded_ || title_.empty()) return Choice::noAircraft;
  TitleBook book = TitleBook::parse(files_.readBook());
  bool changed = false;
  if (checklist) {
    if (!contains(files_.checklistNames(), *checklist)) return Choice::unknownChecklist;
    changed = book.addUserTitle(*checklist, title_);
  } else {
    changed = book.removeUserTitle(title_);
  }
  saveIfChanged(book, changed);
  return Choice::ok;
}

}  // namespace flightsim_aide
