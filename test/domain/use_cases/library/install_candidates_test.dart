import 'package:flightsim_aide/domain/models/aircraft/aircraft_identity.dart';
import 'package:flightsim_aide/domain/models/library/aircraft_category.dart';
import 'package:flightsim_aide/domain/models/library/library_entry.dart';
import 'package:flightsim_aide/domain/use_cases/library/install_candidates.dart';
import 'package:flutter_test/flutter_test.dart';

AircraftIdentity _aircraft(String path, String name, {int modified = 1}) =>
    AircraftIdentity(
      icao: '',
      description: name,
      aircraftPath: path,
      checklistModified: modified,
      checklistSize: 10,
      name: name,
      categories: const {AircraftCategory.glider},
    );

const _installed = LibraryEntry(
  id: 'a',
  aircraft: 'Mine',
  manufacturer: 'Maker',
  category: AircraftCategory.other,
  source: LibrarySource.simulator,
  aircraftPath: 'a',
  checklistModified: 1,
  checklistSize: 10,
);

void main() {
  test('one installed with the same file is left out, and the rest sorted', () {
    final list = installCandidates(
      [_aircraft('z', 'Zulu'), _aircraft('a', 'Alpha'), _aircraft('b', 'Bee')],
      [_installed],
    );
    expect(list.map((c) => c.path), ['b', 'z']);
    expect(list.first.category, AircraftCategory.glider);
    expect(list.first.update, isFalse);
    expect(list.first.isComplete, isFalse, reason: 'no manufacturer');
  });

  test('a changed file is an update that keeps how it was filed', () {
    final update = installCandidates(
      [_aircraft('a', 'Alpha', modified: 2)],
      [_installed],
    ).single;
    expect(update.update, isTrue);
    expect(update.name, 'Mine');
    expect(update.manufacturer, 'Maker');
    expect(update.category, AircraftCategory.other);
    expect(update.isComplete, isTrue);
  });
}
