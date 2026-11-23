#pragma once

#include <string>

#include "checklist_selector.h"

namespace flightsim_aide {

/// [SelectorFiles] on real folders (UTF-8 paths).
///
///   checklists/<name>_clist.txt          the checklists
///   checklists/aircraft_titles.txt       the lookup file (this class writes it)
///   community/<name>/SimObjects/Airplanes/**/aircraft.cfg   (any depth)
///
/// `community` is the sim's Community folder. A package folder that is not
/// there (an Official package is packed, with no readable `aircraft.cfg`)
/// has no titles to scan.
class FolderSelectorFiles : public SelectorFiles {
 public:
  FolderSelectorFiles(std::string checklistsFolder, std::string communityFolder)
      : checklists_(std::move(checklistsFolder)), community_(std::move(communityFolder)) {}

  std::vector<std::string> checklistNames() override;
  std::optional<std::vector<std::string>> packageTitles(const std::string& name) override;
  std::string readBook() override;
  bool writeBook(const std::string& text) override;

  /// The lookup file's name.
  static const char* bookFileName() { return "aircraft_titles.txt"; }

 private:
  std::string checklists_;
  std::string community_;
};

}  // namespace flightsim_aide
