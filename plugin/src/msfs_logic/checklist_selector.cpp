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
  // 0. A pick that was not remembered, for this load only.
  if (override_ && contains(names, *override_)) {
    out.checklist = *override_;
    return out;
  }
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
  override_.reset();  // a new load forgets a pick that was not remembered
  return resolveLocked(title, true);
}

void ChecklistSelector::setNoAircraft() {
  std::lock_guard<std::mutex> lock(mutex_);
  loaded_ = false;
  override_.reset();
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

std::string ChecklistSelector::systemMatch() {
  std::lock_guard<std::mutex> lock(mutex_);
  const TitleBook book = TitleBook::parse(files_.readBook());
  const auto hit = book.findSystem(title_);
  return hit && contains(files_.checklistNames(), *hit) ? *hit : std::string();
}

Selection ChecklistSelector::current() {
  std::lock_guard<std::mutex> lock(mutex_);
  return resolveLocked(title_, false);
}

ChecklistSelector::Choice ChecklistSelector::choose(const std::optional<std::string>& checklist, bool remember) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (!loaded_ || title_.empty()) return Choice::noAircraft;
  if (checklist && !contains(files_.checklistNames(), *checklist)) return Choice::unknownChecklist;
  if (checklist && !remember) {
    override_ = *checklist;
    return Choice::ok;
  }
  override_.reset();
  TitleBook book = TitleBook::parse(files_.readBook());
  bool changed = false;
  if (checklist) {
    changed = book.addUserTitle(*checklist, title_);
  } else {
    changed = book.removeUserTitle(title_);
  }
  saveIfChanged(book, changed);
  return Choice::ok;
}

}  // namespace flightsim_aide
