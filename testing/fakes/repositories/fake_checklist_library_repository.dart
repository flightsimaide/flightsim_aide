import 'dart:async';

import 'package:flightsim_aide/data/repositories/library/checklist_library_repository.dart';
import 'package:flightsim_aide/domain/models/aircraft/aircraft_identity.dart';
import 'package:flightsim_aide/domain/models/library/aircraft_category.dart';
import 'package:flightsim_aide/domain/models/library/checklist_download.dart';
import 'package:flightsim_aide/domain/models/library/imported_checklist.dart';
import 'package:flightsim_aide/domain/models/library/library_entry.dart';
import 'package:flightsim_aide/domain/models/library/manufacturer_lists.dart';
import 'package:flightsim_aide/utils/app_exception.dart';
import 'package:flightsim_aide/utils/result.dart';

/// One business jet from the simulator.
const fakeJet = LibraryEntry(
  id: 'jet.acf',
  aircraft: 'Challenger 650',
  code: 'CL650 CL60',
  manufacturer: 'Bombardier',
  category: AircraftCategory.generalAviation,
  source: LibrarySource.simulator,
  aircraftPath: 'jet.acf',
  checklistModified: 1,
  checklistSize: 10,
);

/// One downloaded kit aircraft.
const fakeKit = LibraryEntry(
  id: 'kit',
  aircraft: 'Legacy',
  manufacturer: 'Lancair',
  category: AircraftCategory.experimental,
  source: LibrarySource.downloaded,
);

/// A library held in memory.
class FakeChecklistLibraryRepository implements ChecklistLibraryRepository {
  /// Creates the fake; [installFails] makes every install fail.
  FakeChecklistLibraryRepository([List<LibraryEntry> installed = const []])
    : installed = [...installed];

  /// What is installed.
  final List<LibraryEntry> installed;

  /// The text of every entry.
  String fileText = 'sw_checklist:A\nsw_item:one|CHECK\n';

  /// What [simulatorAircraft] answers.
  Result<List<AircraftIdentity>> catalog = const Ok([]);

  /// The manufacturers.
  ManufacturerLists lists = const ManufacturerLists();

  @override
  Future<Result<ManufacturerLists>> manufacturers() async => Ok(lists);

  @override
  Future<Result<void>> addManufacturer(
    AircraftCategory category,
    String name,
  ) async {
    lists = lists.adding(category, name);
    _changes.add(null);
    return const Ok(null);
  }

  @override
  Future<Result<void>> renameManufacturer(String from, String to) async {
    lists = lists.renaming(from, to);
    _changes.add(null);
    return const Ok(null);
  }

  @override
  Future<Result<void>> removeManufacturer(String name) async {
    lists = lists.removing(name);
    _changes.add(null);
    return const Ok(null);
  }

  /// What [pickImport] answers.
  Result<List<ImportedChecklist>> picked = Error(SourceCancelled());

  /// What [download] was last asked for.
  ChecklistDownload? wanted;

  @override
  Future<Result<List<ImportedChecklist>>> download(
    ChecklistDownload wanted,
  ) async {
    this.wanted = wanted;
    return picked;
  }

  /// The text last given to [installImported].
  final imported = <String, String>{};

  /// Paths whose install from the list fails.
  final unreadable = <String>{};

  /// The id last given to [select].
  String? selected;

  final _changes = StreamController<void>.broadcast();

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<Result<List<LibraryEntry>>> entries() async => Ok([...installed]);

  @override
  Future<Result<LibraryEntry>> install(LibraryEntry entry) async {
    installed
      ..removeWhere((e) => e.id == entry.id)
      ..add(entry);
    _changes.add(null);
    return Ok(entry);
  }

  @override
  Future<Result<List<AircraftIdentity>>> simulatorAircraft() async => catalog;

  @override
  Future<Result<LibraryEntry>> installListed(LibraryEntry entry) async =>
      unreadable.contains(entry.aircraftPath)
      ? Error(ParseFailure('No checklists found in the file'))
      : install(entry);

  @override
  Future<Result<List<ImportedChecklist>>> pickImport() async => picked;

  @override
  Future<Result<LibraryEntry>> installImported(
    LibraryEntry entry,
    String text,
  ) async {
    imported[entry.id] = text;
    return install(entry);
  }

  @override
  Future<Result<LibraryEntry>> refile(
    String id, {
    required AircraftCategory category,
    required String manufacturer,
    required String aircraft,
  }) async {
    final at = installed.indexWhere((e) => e.id == id);
    installed[at] = installed[at].filed(
      category: category,
      manufacturer: manufacturer,
      aircraft: aircraft,
    );
    _changes.add(null);
    return Ok(installed[at]);
  }

  @override
  Future<Result<void>> setFavorite(String id, bool favorite) async {
    final at = installed.indexWhere((e) => e.id == id);
    if (at >= 0) installed[at] = installed[at].withFavorite(favorite);
    _changes.add(null);
    return const Ok(null);
  }

  @override
  Future<Result<void>> remove(String id) async {
    installed.removeWhere((e) => e.id == id);
    _changes.add(null);
    return const Ok(null);
  }

  @override
  Future<Result<String>> text(String id) async => Ok(fileText);

  @override
  Future<String?> selectedId() async => selected;

  @override
  Future<void> select(String id) async => selected = id;
}
