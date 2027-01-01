#include "aircraft_checklists.h"

#include <algorithm>
#include <cctype>
#include <chrono>
#include <filesystem>
#include <fstream>
#include <sstream>

#include "aircraft_paths.h"
#include "file_info.h"

namespace flightsim_aide {

namespace fs = std::filesystem;

namespace {

constexpr const char* kSuffix = "_clist.txt";
constexpr const char* kPlain = "clist.txt";

bool endsWith(const std::string& text, const std::string& tail) {
  return text.size() >= tail.size() && text.compare(text.size() - tail.size(), tail.size(), tail) == 0;
}

bool isChecklistFile(const std::string& name) {
  if (name == kPlain) return true;
  // `_clist.txt` alone has no name in front of it.
  return endsWith(name, kSuffix) && name.size() > std::string(kSuffix).size();
}

std::string lower(std::string s) {
  for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
  return s;
}

// The part of a path after its last separator.
std::string fileNameOf(const std::string& path) {
  const size_t cut = path.find_last_of("/\\\\");
  return cut == std::string::npos ? path : path.substr(cut + 1);
}

// A file name that holds no folder part: a pick never holds a path.
bool plainName(const std::string& name) {
  return !name.empty() && name.find('/') == std::string::npos && name.find('\\') == std::string::npos &&
         name != "." && name != "..";
}

// The separator style of [acfPath]: `/` unless it only has backslashes.
char separatorOf(const std::string& acfPath) {
  const size_t cut = acfPath.find_last_of("/\\");
  return cut == std::string::npos ? '/' : acfPath[cut];
}

std::string folderPrefix(const std::string& acfPath) {
  const std::string folder = aircraftFolder(acfPath);
  if (folder.empty()) return {};
  const char last = folder.back();
  return (last == '/' || last == '\\') ? folder : folder + separatorOf(acfPath);
}

}  // namespace

AircraftChecklists::AircraftChecklists(Cache& cache, std::string bookPath, Log log)
    : cache_(cache), bookPath_(std::move(bookPath)), log_(std::move(log)) {}

std::vector<std::string> AircraftChecklists::namesIn(const std::string& acfPath) const {
  std::vector<std::string> names;
  const std::string folder = aircraftFolder(acfPath);
  if (folder.empty()) return names;
  std::error_code ec;
  for (fs::directory_iterator it(fs::u8path(folder), ec), end; !ec && it != end; it.increment(ec)) {
    std::error_code fileEc;
    if (!it->is_regular_file(fileEc) || fileEc) continue;
    const std::string name = it->path().filename().u8string();
    if (isChecklistFile(name)) names.push_back(name);
  }
  std::sort(names.begin(), names.end(), [](const std::string& a, const std::string& b) {
    const std::string la = lower(a);
    const std::string lb = lower(b);
    return la != lb ? la < lb : a < b;
  });
  return names;
}

void AircraftChecklists::loadLocked() {
  if (loaded_) return;
  loaded_ = true;
  picks_.clear();
  std::ifstream in(fs::u8path(bookPath_), std::ios::binary);
  if (!in) return;
  std::string line;
  while (std::getline(in, line)) {
    if (!line.empty() && line.back() == '\r') line.pop_back();
    if (line.empty() || line[0] == '#') continue;
    const size_t tab = line.find('\t');
    if (tab == std::string::npos || tab == 0 || tab + 1 >= line.size()) continue;
    const std::string file = line.substr(0, tab);
    const std::string acf = line.substr(tab + 1);
    if (plainName(file)) picks_[acf] = file;
  }
}

bool AircraftChecklists::saveLocked() const {
  std::ostringstream text;
  text << "# FlightSim Aide: the checklist file picked for an aircraft (D-91). Written by the plugin.\n"
       << "# <file name><TAB><path of the .acf>; delete a line to go back to the default file.\n";
  for (const auto& pick : picks_) text << pick.second << '\t' << pick.first << '\n';
  const fs::path target = fs::u8path(bookPath_);
  fs::path temp = target;
  temp += ".tmp";
  {
    std::ofstream out(temp, std::ios::binary | std::ios::trunc);
    if (!out) return false;
    out << text.str();
    if (!out) return false;
  }
  std::error_code ec;
  fs::rename(temp, target, ec);
  if (ec) {
    fs::remove(target, ec);
    ec.clear();
    fs::rename(temp, target, ec);
  }
  if (ec) {
    fs::remove(temp, ec);
    return false;
  }
  return true;
}

std::string AircraftChecklists::resolve(const std::string& acfPath) {
  std::lock_guard<std::mutex> lock(mutex_);
  temporary_.erase(acfPath);  // the aircraft was loaded again
  return resolveLocked(acfPath);
}

std::string AircraftChecklists::peek(const std::string& acfPath) {
  std::lock_guard<std::mutex> lock(mutex_);
  return resolveLocked(acfPath);
}

std::string AircraftChecklists::resolveLocked(const std::string& acfPath) {
  const std::string prefix = folderPrefix(acfPath);
  if (prefix.empty()) return {};
  loadLocked();
  for (const std::map<std::string, std::string>* picks : {&temporary_, &picks_}) {
    const auto pick = picks->find(acfPath);
    if (pick != picks->end() && plainName(pick->second) && statFile(prefix + pick->second)) {
      return prefix + pick->second;
    }
  }
  for (const std::string& candidate : checklistCandidates(acfPath)) {
    if (statFile(candidate)) return candidate;
  }
  return {};
}

ChecklistChoice::Listing AircraftChecklists::list() {
  const CacheData data = cache_.snapshot();
  Listing listing;
  listing.title = data.description;
  if (data.aircraftPath.empty()) return listing;
  listing.checklists = namesIn(data.aircraftPath);
  listing.folder = aircraftFolder(data.aircraftPath);
  {
    std::lock_guard<std::mutex> lock(mutex_);
    listing.current = fileNameOf(resolveLocked(data.aircraftPath));
    for (const std::string& candidate : checklistCandidates(data.aircraftPath)) {
      if (statFile(candidate)) {
        listing.system = fileNameOf(candidate);
        break;
      }
    }
  }
  return listing;
}

ChecklistChoice::Outcome AircraftChecklists::choose(const std::optional<std::string>& checklist, bool remember) {
  CacheData data = cache_.snapshot();
  const std::string acf = data.aircraftPath;
  if (acf.empty()) return Outcome::noAircraft;
  if (checklist) {
    const std::vector<std::string> names = namesIn(acf);
    if (std::find(names.begin(), names.end(), *checklist) == names.end()) return Outcome::unknownChecklist;
  }
  std::string path;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    loadLocked();
    if (checklist && !remember) {
      temporary_[acf] = *checklist;  // until the aircraft loads again; nothing is written
    } else {
      temporary_.erase(acf);
      if (checklist) {
        picks_[acf] = *checklist;
      } else {
        picks_.erase(acf);
      }
      if (!saveLocked() && log_) log_("could not write " + bookPath_);
    }
    path = resolveLocked(acf);
  }
  // The aircraft stays; its checklist file changes. The sim thread rereads the
  // file when asked, and the generation moves last so a client that sees it
  // never gets the previous file.
  data.checklistPath = path;
  data.hasChecklist = false;
  data.checklistText.clear();
  data.checklistModified = 0;
  data.checklistSize = 0;
  cache_.update(data);
  cache_.requestRefresh(std::chrono::milliseconds(500));
  cache_.bumpGeneration();
  if (log_) {
    log_("checklist choice for " + acf + ": " + (checklist ? *checklist : std::string("(taken back)")));
  }
  return Outcome::ok;
}

}  // namespace flightsim_aide
