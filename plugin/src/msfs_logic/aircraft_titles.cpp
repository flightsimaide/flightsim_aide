#include "aircraft_titles.h"

#include <algorithm>

namespace flightsim_aide {

namespace {

bool isBlank(char c) { return c == ' ' || c == '\t' || c == '\r' || c == '\n'; }

std::string trim(const std::string& s) {
  size_t a = 0;
  size_t b = s.size();
  while (a < b && isBlank(s[a])) ++a;
  while (b > a && isBlank(s[b - 1])) --b;
  return s.substr(a, b - a);
}

std::string lowerAscii(std::string s) {
  for (char& c : s) {
    if (c >= 'A' && c <= 'Z') c = static_cast<char>(c - 'A' + 'a');
  }
  return s;
}

bool containsTitle(const std::vector<std::string>& list, const std::string& title) {
  const std::string key = normalizeTitle(title);
  for (const std::string& t : list) {
    if (normalizeTitle(t) == key) return true;
  }
  return false;
}

// The value of `Title = "..."`: the text inside the quotes, or the text up to a
// comment (`;` or `//`) when there are no quotes.
std::string cfgValue(const std::string& raw) {
  std::string v = trim(raw);
  if (!v.empty() && v[0] == '"') {
    const size_t close = v.find('"', 1);
    return trim(v.substr(1, close == std::string::npos ? std::string::npos : close - 1));
  }
  size_t cut = v.size();
  const size_t semi = v.find(';');
  if (semi != std::string::npos) cut = semi;
  const size_t slashes = v.find("//");
  if (slashes != std::string::npos && slashes < cut) cut = slashes;
  return trim(v.substr(0, cut));
}

}  // namespace

std::string normalizeTitle(const std::string& title) { return lowerAscii(trim(title)); }

std::vector<std::string> parseCfgTitles(const std::string& cfgText) {
  std::vector<std::string> out;
  bool inFltsim = false;
  size_t pos = 0;
  if (cfgText.compare(0, 3, "\xEF\xBB\xBF") == 0) pos = 3;
  while (pos <= cfgText.size()) {
    size_t end = cfgText.find('\n', pos);
    if (end == std::string::npos) end = cfgText.size();
    const std::string line = trim(cfgText.substr(pos, end - pos));
    pos = end + 1;
    if (line.empty()) continue;
    if (line[0] == '[') {
      const std::string head = lowerAscii(line.substr(0, line.find(']') == std::string::npos ? line.size() : line.find(']')));
      inFltsim = head.compare(0, 8, "[fltsim.") == 0;
      continue;
    }
    if (!inFltsim) continue;
    const size_t eq = line.find('=');
    if (eq == std::string::npos) continue;
    if (lowerAscii(trim(line.substr(0, eq))) != "title") continue;
    const std::string value = cfgValue(line.substr(eq + 1));
    if (!value.empty() && !containsTitle(out, value)) out.push_back(value);
  }
  return out;
}

TitleBook::Entry* TitleBook::entry(const std::string& name) {
  for (Entry& e : entries_) {
    if (e.name == name) return &e;
  }
  return nullptr;
}

const TitleBook::Entry* TitleBook::entry(const std::string& name) const {
  for (const Entry& e : entries_) {
    if (e.name == name) return &e;
  }
  return nullptr;
}

TitleBook TitleBook::parse(const std::string& text) {
  TitleBook book;
  Entry* current = nullptr;
  size_t pos = 0;
  if (text.compare(0, 3, "\xEF\xBB\xBF") == 0) pos = 3;
  while (pos <= text.size()) {
    size_t end = text.find('\n', pos);
    if (end == std::string::npos) end = text.size();
    const std::string line = trim(text.substr(pos, end - pos));
    pos = end + 1;
    if (line.empty() || line[0] == '#') continue;
    if (line[0] == '[' && line.back() == ']') {
      const std::string name = trim(line.substr(1, line.size() - 2));
      if (name.empty()) {
        current = nullptr;
        continue;
      }
      book.ensure(name);
      current = book.entry(name);
      continue;
    }
    if (current == nullptr) continue;
    const size_t colon = line.find(':');
    if (colon == std::string::npos) continue;
    const std::string kind = lowerAscii(trim(line.substr(0, colon)));
    const std::string title = trim(line.substr(colon + 1));
    if (title.empty()) continue;
    if (kind == "system" && !containsTitle(current->system, title)) current->system.push_back(title);
    if (kind == "user" && !containsTitle(current->user, title)) current->user.push_back(title);
  }
  return book;
}

std::string TitleBook::serialize() const {
  std::string out =
      "# FlightSim Aide: the aircraft titles of each checklist. Written by the companion.\n"
      "# system: found in the package folder, rebuilt on every scan.\n"
      "# user: picked in the app, kept until you remove the line.\n";
  for (const Entry& e : entries_) {
    out += "\n[" + e.name + "]\n";
    for (const std::string& t : e.system) out += "system: " + t + "\n";
    for (const std::string& t : e.user) out += "user: " + t + "\n";
  }
  return out;
}

std::optional<std::string> TitleBook::find(const std::string& title) const {
  if (normalizeTitle(title).empty()) return std::nullopt;
  for (const Entry& e : entries_) {
    if (containsTitle(e.user, title)) return e.name;
  }
  for (const Entry& e : entries_) {
    if (containsTitle(e.system, title)) return e.name;
  }
  return std::nullopt;
}

std::optional<std::string> TitleBook::findSystem(const std::string& title) const {
  if (normalizeTitle(title).empty()) return std::nullopt;
  for (const Entry& e : entries_) {
    if (containsTitle(e.system, title)) return e.name;
  }
  return std::nullopt;
}

bool TitleBook::hasChecklist(const std::string& name) const { return entry(name) != nullptr; }

std::vector<std::string> TitleBook::checklists() const {
  std::vector<std::string> out;
  for (const Entry& e : entries_) out.push_back(e.name);
  return out;
}

bool TitleBook::ensure(const std::string& name) {
  if (entry(name) != nullptr) return false;
  Entry e;
  e.name = name;
  entries_.push_back(e);
  return true;
}

bool TitleBook::setSystemTitles(const std::string& name, const std::vector<std::string>& titles) {
  bool changed = ensure(name);
  std::vector<std::string> unique;
  for (const std::string& t : titles) {
    const std::string clean = trim(t);
    if (!clean.empty() && !containsTitle(unique, clean)) unique.push_back(clean);
  }
  Entry* e = entry(name);
  if (e->system != unique) {
    e->system = unique;
    changed = true;
  }
  return changed;
}

bool TitleBook::addUserTitle(const std::string& name, const std::string& title) {
  const std::string clean = trim(title);
  if (clean.empty()) return false;
  bool changed = ensure(name);
  for (Entry& e : entries_) {
    if (e.name == name) continue;
    const size_t before = e.user.size();
    const std::string key = normalizeTitle(clean);
    e.user.erase(std::remove_if(e.user.begin(), e.user.end(), [&](const std::string& t) { return normalizeTitle(t) == key; }),
                 e.user.end());
    if (e.user.size() != before) changed = true;
  }
  Entry* e = entry(name);
  if (!containsTitle(e->user, clean)) {
    e->user.push_back(clean);
    changed = true;
  }
  return changed;
}

bool TitleBook::removeUserTitle(const std::string& title) {
  bool changed = false;
  const std::string key = normalizeTitle(title);
  for (Entry& e : entries_) {
    const size_t before = e.user.size();
    e.user.erase(std::remove_if(e.user.begin(), e.user.end(), [&](const std::string& t) { return normalizeTitle(t) == key; }),
                 e.user.end());
    if (e.user.size() != before) changed = true;
  }
  return changed;
}

bool TitleBook::keepOnly(const std::vector<std::string>& names) {
  const size_t before = entries_.size();
  entries_.erase(std::remove_if(entries_.begin(), entries_.end(),
                                [&](const Entry& e) { return std::find(names.begin(), names.end(), e.name) == names.end(); }),
                 entries_.end());
  return entries_.size() != before;
}

std::vector<std::string> TitleBook::systemTitles(const std::string& name) const {
  const Entry* e = entry(name);
  return e ? e->system : std::vector<std::string>();
}

std::vector<std::string> TitleBook::userTitles(const std::string& name) const {
  const Entry* e = entry(name);
  return e ? e->user : std::vector<std::string>();
}

}  // namespace flightsim_aide
