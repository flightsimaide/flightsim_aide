import 'package:flightsim_aide/data/repositories/library/checklist_library_repository.dart';
import 'package:flightsim_aide/domain/models/library/aircraft_category.dart';
import 'package:flightsim_aide/domain/models/library/library_entry.dart';
import 'package:flightsim_aide/utils/result.dart';

/// One business jet from the simulator.
const fakeJet = LibraryEntry(
  aircraft: 'Challenger 650',
  code: 'CL650 CL60',
  manufacturer: 'Bombardier',
  categories: {AircraftCategory.generalAviation},
  source: LibrarySource.simulator,
);

/// One downloaded kit aircraft, in two categories.
const fakeKit = LibraryEntry(
  aircraft: 'Legacy',
  manufacturer: 'Lancair',
  categories: {AircraftCategory.experimental, AircraftCategory.generalAviation},
  source: LibrarySource.downloaded,
);

/// A library that holds what it is given.
class FakeChecklistLibraryRepository implements ChecklistLibraryRepository {
  /// Creates the fake.
  FakeChecklistLibraryRepository([this.installed = const []]);

  /// What is installed.
  final List<LibraryEntry> installed;

  @override
  Future<Result<List<LibraryEntry>>> entries() async => Ok(installed);
}
