import 'package:flightsim_aide/domain/models/library/aircraft_category.dart';
import 'package:flightsim_aide/domain/models/library/imported_checklist.dart';
import 'package:flightsim_aide/domain/use_cases/library/imported_candidate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the name comes from the file, else from its folder', () {
    expect(nameFromFile('Cessna_172SP_clist.txt'), 'Cessna 172SP');
    expect(nameFromFile('pack/Lancair Legacy/clist.txt'), 'Lancair Legacy');
    expect(nameFromFile('clist.txt'), '');
    expect(nameFromFile('My list.TXT'), 'My list');
  });

  test('a maker in the name is guessed and taken off it', () {
    final c = importedCandidate(
      const ImportedChecklist(fileName: 'Pilatus_PC-12_clist.txt', text: ''),
    );
    expect(c.manufacturer, 'Pilatus');
    expect(c.name, 'PC-12');
    // Only General Aviation lists Pilatus.
    expect(c.category, AircraftCategory.generalAviation);
    expect(c.isComplete, isTrue);
  });

  test('a bare clist.txt has no name to offer', () {
    final c = importedCandidate(
      const ImportedChecklist(fileName: 'clist.txt', text: ''),
    );
    expect(c.name, isEmpty);
    expect(c.manufacturer, isEmpty);
  });
}
