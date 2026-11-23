# Examples

A place for example checklist files (the XChecklist format, see `Documentation/Reference/GRAMMAR.md`) that you want to keep next to the documentation. **Git ignores everything in this folder except this README and the files named below**, so nothing else you put here can be committed by accident.

The author keeps a PC-12 checklist here (`Thranda_PC12_clist.txt`, for the Thranda PC-12/47 in X-Plane 12). It is not part of the repository. The commands guide in `Documentation/Reference/checklist_docs/xchecklist_commands.md` takes some of its example lines from it; the other examples come from `testing/fixtures/`.

`Lancair_Legacy_RG_clist.txt` is the exception: a checklist for the Lancair Legacy RG written by the project author, in their own words, and tracked in git. It has no datarefs yet (every item is ticked by hand). It is a sim aid, not an approved procedure.

`SWS_issues.md` is a list of faults found in the SWS PC-12 for MSFS while mapping its variables, with the values that were read.

To use a checklist with X-Plane, copy it into the aircraft's folder, next to the `.acf` file, named after that file with `_clist.txt` added (for example `Cessna_172SP_clist.txt`).

To use a checklist with Microsoft Flight Simulator, put it in the `checklists` folder of the FlightSim Aide package (`Community\flightsimaide-checklists\checklists`), named after the **package folder** of the aircraft with `_clist.txt` added: `a2a-aircraft-legacy_clist.txt` for `Community\a2a-aircraft-legacy` (so `Lancair_Legacy_RG_clist.txt` becomes that name for the A2A Legacy). One checklist serves every livery and variant of a package. For a package in Community the companion reads the aircraft titles from the package's `aircraft.cfg` files and finds the checklist by itself. An Official (Marketplace) package is packed and cannot be read, so the first time you load one the app asks which checklist to use and remembers the answer. The companion keeps these titles in `aircraft_titles.txt` in the same folder; it is rebuilt if you delete it, apart from your own picks. Details: `plugin/PROTOCOL.md` section 11.

Thranda, Pilatus and X-Plane are trademarks of their owners. FlightSim Aide is not affiliated with, or endorsed by, any of them.

When you write or change a checklist file, keep the result after `|` short (one or two words: the state to reach), put the rest in an `sw_item_details:` line under the item, and run the file through the app's parser to confirm it still reads with no new warnings.
