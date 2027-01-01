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

  test('the page a file came from names it when the file does not', () {
    expect(
      nameFromTitle('Cessna 172 SP - XChecklist - X-Plane.Org Forum'),
      'Cessna 172 SP',
    );
    expect(nameFromTitle('Downloads | X-Plane.Org'), 'Downloads');
    expect(
      importedCandidate(
        const ImportedChecklist(
          fileName: 'Legacy_clist.txt',
          text: '',
          title: 'Another name - X-Plane.Org',
        ),
      ).name,
      'Legacy',
    );
  });

  test('text lines above the first item name the aircraft', () {
    final candidate = importedCandidate(
      const ImportedChecklist(
        fileName: 'Phenom300_clist.txt',
        text:
            '\uFEFF# Colors table:\n'
            'sw_checklist: CHECKLIST  - v1.2:Initial\n'
            'sw_itemvoid_c:\\white\\    For the Embraer Phenom 300\n'
            'sw_itemvoid_c:\\white\\                 (by Aerobask)\n',
      ),
    );
    expect((candidate.manufacturer, candidate.name), ('Embraer', 'Phenom 300'));
    // Embraer is in two categories, so the user picks.
    expect(candidate.category, isNull);
  });

  test('nothing is read from the first item on, or past line 100', () {
    for (final above in ['sw_item:Battery|ON\n', '\n' * 100]) {
      final candidate = importedCandidate(
        ImportedChecklist(
          fileName: 'clist.txt',
          text: 'sw_checklist:A\n${above}sw_itemvoid:Cessna 172\n',
        ),
      );
      expect(candidate.manufacturer, '');
    }
  });
}
