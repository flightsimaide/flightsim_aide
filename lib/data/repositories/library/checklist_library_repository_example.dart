import '../../../domain/models/library/aircraft_category.dart';
import '../../../domain/models/library/library_entry.dart';
import '../../../utils/result.dart';
import 'checklist_library_repository.dart';

/// PROTOTYPE (D-120): example entries, so the home page can be tried before
/// the library on the device exists. They hold no checklist.
class ExampleChecklistLibraryRepository implements ChecklistLibraryRepository {
  /// Creates the repository.
  const ExampleChecklistLibraryRepository();

  @override
  Future<Result<List<LibraryEntry>>> entries() async => const Ok([
    LibraryEntry(
      aircraft: 'Challenger 650',
      code: 'CL650 CL60',
      manufacturer: 'Bombardier',
      categories: {AircraftCategory.generalAviation},
      source: LibrarySource.simulator,
    ),
    LibraryEntry(
      aircraft: 'PC-12',
      code: 'PC12',
      manufacturer: 'Pilatus',
      categories: {AircraftCategory.generalAviation},
      source: LibrarySource.downloaded,
    ),
    LibraryEntry(
      aircraft: 'Legacy',
      manufacturer: 'Lancair',
      categories: {AircraftCategory.experimental},
      source: LibrarySource.downloaded,
    ),
  ]);
}
