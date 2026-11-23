#include "folder_selector_files.h"

#include <algorithm>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <system_error>

namespace flightsim_aide {

namespace fs = std::filesystem;

namespace {

constexpr const char* kSuffix = "_clist.txt";
constexpr std::uintmax_t kMaxCfgBytes = 4 * 1024 * 1024;
// A package holds a few hundred files at most under SimObjects/Airplanes; a bound
// keeps a strange folder from holding the sim thread's helper for long.
constexpr int kMaxEntries = 200000;

fs::path toPath(const std::string& utf8) { return fs::u8path(utf8); }

bool readText(const fs::path& path, std::uintmax_t maxBytes, std::string* out) {
  std::error_code ec;
  const std::uintmax_t size = fs::file_size(path, ec);
  if (ec || size > maxBytes) return false;
  std::ifstream in(path, std::ios::binary);
  if (!in) return false;
  out->assign(std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>());
  return true;
}

std::string lower(std::string s) {
  for (char& c : s) {
    if (c >= 'A' && c <= 'Z') c = static_cast<char>(c - 'A' + 'a');
  }
  return s;
}

}  // namespace

std::vector<std::string> FolderSelectorFiles::checklistNames() {
  std::vector<std::string> names;
  std::error_code ec;
  const std::string suffix = kSuffix;
  for (fs::directory_iterator it(toPath(checklists_), ec), end; !ec && it != end; it.increment(ec)) {
    std::error_code fileEc;
    if (!it->is_regular_file(fileEc)) continue;
    const std::string file = it->path().filename().u8string();
    if (file.size() <= suffix.size()) continue;
    if (lower(file.substr(file.size() - suffix.size())) != suffix) continue;
    names.push_back(file.substr(0, file.size() - suffix.size()));
  }
  std::sort(names.begin(), names.end(), [](const std::string& a, const std::string& b) {
    const std::string la = lower(a);
    const std::string lb = lower(b);
    return la != lb ? la < lb : a < b;
  });
  return names;
}

std::optional<std::vector<std::string>> FolderSelectorFiles::packageTitles(const std::string& name) {
  // A name is a file name stem: it never holds a separator.
  if (name.empty() || name.find_first_of("/\\") != std::string::npos || name == "." || name == "..") {
    return std::nullopt;
  }
  std::error_code ec;
  const fs::path package = toPath(community_) / toPath(name);
  if (!fs::is_directory(package, ec)) return std::nullopt;

  std::vector<std::string> titles;
  // MSFS 2024 keeps its aircraft.cfg files at several depths (`common/config`,
  // `presets/<vendor>/<name>/config`, `liveries/...`), so every folder under
  // SimObjects/Airplanes is searched.
  const fs::path airplanes = package / "SimObjects" / "Airplanes";
  std::vector<fs::path> cfgs;
  int visited = 0;
  for (fs::recursive_directory_iterator it(airplanes, fs::directory_options::skip_permission_denied, ec), end;
       !ec && it != end && visited < kMaxEntries; it.increment(ec)) {
    ++visited;
    std::error_code fileEc;
    if (!it->is_regular_file(fileEc)) continue;
    if (lower(it->path().filename().u8string()) == "aircraft.cfg") cfgs.push_back(it->path());
  }
  std::sort(cfgs.begin(), cfgs.end());
  for (const fs::path& cfg : cfgs) {
    std::string text;
    if (!readText(cfg, kMaxCfgBytes, &text)) continue;
    for (const std::string& t : parseCfgTitles(text)) {
      if (std::find(titles.begin(), titles.end(), t) == titles.end()) titles.push_back(t);
    }
  }
  return titles;
}

std::string FolderSelectorFiles::readBook() {
  std::string text;
  if (!readText(toPath(checklists_) / bookFileName(), 4 * 1024 * 1024, &text)) return std::string();
  return text;
}

bool FolderSelectorFiles::writeBook(const std::string& text) {
  const fs::path target = toPath(checklists_) / bookFileName();
  const fs::path temp = toPath(checklists_) / (std::string(bookFileName()) + ".tmp");
  {
    std::ofstream out(temp, std::ios::binary | std::ios::trunc);
    if (!out) return false;
    out.write(text.data(), static_cast<std::streamsize>(text.size()));
    if (!out) return false;
  }
  std::error_code ec;
  fs::rename(temp, target, ec);
  if (ec) {
    fs::remove(temp, ec);
    return false;
  }
  return true;
}

}  // namespace flightsim_aide
