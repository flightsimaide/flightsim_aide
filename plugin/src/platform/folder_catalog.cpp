#include "folder_catalog.h"

#include <algorithm>
#include <cctype>
#include <filesystem>
#include <fstream>

#include "acf_metadata.h"
#include "file_info.h"

namespace flightsim_aide {

namespace fs = std::filesystem;

namespace {

bool isAcf(const fs::path& path) {
  std::string ext = path.extension().u8string();
  for (char& c : ext) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
  return ext == ".acf";
}

}  // namespace

FolderCatalog::FolderCatalog(std::string root, Resolve resolve)
    : root_(std::move(root)), resolve_(std::move(resolve)) {
  while (!root_.empty() && (root_.back() == '/' || root_.back() == '\\')) root_.pop_back();
}

std::vector<std::string> FolderCatalog::acfFiles() const {
  std::vector<std::string> found;
  if (root_.empty()) return found;
  const fs::path root = fs::u8path(root_);
  std::error_code ec;
  // Aircraft folders are often links to another disk; the depth limit ends a loop.
  const auto options = fs::directory_options::follow_directory_symlink |
                       fs::directory_options::skip_permission_denied;
  for (fs::recursive_directory_iterator it(root, options, ec), end; !ec && it != end; it.increment(ec)) {
    if (it.depth() >= kMaxDepth) it.disable_recursion_pending();
    std::error_code fileEc;
    if (!it->is_regular_file(fileEc) || fileEc || !isAcf(it->path())) continue;
    found.push_back(root_ + "/" + it->path().lexically_relative(root).generic_u8string());
  }
  std::sort(found.begin(), found.end());
  return found;
}

std::vector<CatalogAircraft> FolderCatalog::list() {
  std::vector<CatalogAircraft> out;
  for (const std::string& acf : acfFiles()) {
    const std::string checklist = resolve_(acf);
    if (checklist.empty()) continue;
    const std::optional<FileStat> stat = statFile(checklist);
    if (!stat) continue;
    CatalogAircraft aircraft;
    aircraft.aircraftPath = acf;
    aircraft.checklistModified = stat->modifiedMs;
    aircraft.checklistSize = stat->size;
    std::ifstream in(fs::u8path(acf), std::ios::binary);
    if (in) {
      const AcfMetadata metadata = readAcfMetadata(in);
      aircraft.icao = metadata.icao;
      aircraft.description = metadata.description;
      aircraft.name = metadata.name;
      aircraft.manufacturer = metadata.manufacturer;
      aircraft.developer = metadata.developer;
      aircraft.categories = metadata.categories;
    }
    out.push_back(std::move(aircraft));
  }
  return out;
}

CatalogChecklist FolderCatalog::checklist(const std::string& aircraftPath) {
  CatalogChecklist result;
  const std::vector<std::string> known = acfFiles();
  const auto it = std::find(known.begin(), known.end(), aircraftPath);
  if (it == known.end()) return result;
  const std::string file = resolve_(*it);
  if (file.empty()) return result;
  FileRead read = readWholeFile(file);
  if (read.status == ReadStatus::tooLarge) {
    result.status = CatalogChecklist::Status::tooLarge;
  } else if (read.status != ReadStatus::ok) {
    result.status = CatalogChecklist::Status::unreadable;
  } else {
    result.status = CatalogChecklist::Status::ok;
    result.text = std::move(read.bytes);
    result.modifiedMs = read.modifiedMs;
    result.size = read.size;
  }
  return result;
}

}  // namespace flightsim_aide
