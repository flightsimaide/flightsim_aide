import '../../../domain/models/aircraft/aircraft_identity.dart';
import '../../../domain/models/library/aircraft_category.dart';
import '../../../domain/models/library/checklist_download.dart';
import '../../../domain/models/library/imported_checklist.dart';
import '../../../domain/models/library/library_entry.dart';
import '../../../domain/models/library/manufacturer_lists.dart';
import '../../../utils/app_exception.dart';
import '../../../utils/result.dart';

/// The checklists installed on this device (D-120).
abstract class ChecklistLibraryRepository {
  /// The installed checklists.
  Future<Result<List<LibraryEntry>>> entries();

  /// Emits after every install and removal.
  Stream<void> get changes;

  /// Installs or replaces [entry], taking the text from the aircraft the
  /// simulator has loaded now: the caller checks that it is the right one. A
  /// file with no checklist in it is refused. A replaced entry stays the
  /// favorite it was.
  Future<Result<LibraryEntry>> install(LibraryEntry entry);

  /// The aircraft in the simulator that have a checklist, loaded or not.
  Future<Result<List<AircraftIdentity>>> simulatorAircraft();

  /// As [install], taking the text of the aircraft at the entry's path, which
  /// need not be loaded. It is one [simulatorAircraft] returned.
  Future<Result<LibraryEntry>> installListed(LibraryEntry entry);

  /// Lets the user pick a file on the device and gives the checklists in it:
  /// at least one. [SourceCancelled] when none was picked.
  Future<Result<List<ImportedChecklist>>> pickImport();

  /// As [pickImport], with a file the in-app browser was asked to download.
  Future<Result<List<ImportedChecklist>>> download(ChecklistDownload wanted);

  /// As [install], with the text of a picked or downloaded file.
  Future<Result<LibraryEntry>> installImported(LibraryEntry entry, String text);

  /// The manufacturers to choose from.
  Future<Result<ManufacturerLists>> manufacturers();

  /// Adds [name] to [category]; [NameTaken] when a list has it already.
  Future<Result<void>> addManufacturer(AircraftCategory category, String name);

  /// Renames a manufacturer the user added, also on the installed checklists;
  /// [NameTaken] when another has that name. A built-in one stays.
  Future<Result<void>> renameManufacturer(String from, String to);

  /// Removes a manufacturer the user added. Installed checklists keep it.
  Future<Result<void>> removeManufacturer(String name);

  /// Lists and names the entry called [id] anew; refused when another entry
  /// would have the same title. A new manufacturer joins [category].
  Future<Result<LibraryEntry>> refile(
    String id, {
    required AircraftCategory category,
    required String manufacturer,
    required String aircraft,
  });

  /// Marks the entry called [id] as a favorite or not.
  Future<Result<void>> setFavorite(String id, bool favorite);

  /// Removes the entry called [id].
  Future<Result<void>> remove(String id);

  /// The checklist file of the entry called [id].
  Future<Result<String>> text(String id);

  /// The entry that was open last, or null.
  Future<String?> selectedId();

  /// Remembers the entry that is open.
  Future<void> select(String id);
}
