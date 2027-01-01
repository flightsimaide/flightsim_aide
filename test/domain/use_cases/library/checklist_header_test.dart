import 'package:flightsim_aide/domain/models/library/aircraft_category.dart';
import 'package:flightsim_aide/domain/models/library/imported_checklist.dart';
import 'package:flightsim_aide/domain/models/library/manufacturer_lists.dart';
import 'package:flightsim_aide/domain/use_cases/library/checklist_header.dart';
import 'package:flightsim_aide/domain/use_cases/library/imported_candidate.dart';
import 'package:flutter_test/flutter_test.dart';

const _lists = ManufacturerLists();

ChecklistHeader _read(String text) => readChecklistHeader(text, _lists);

void main() {
  test('the maker and the words after it', () {
    expect(
      _read('# Pilatus PC-12 (Legacy) Normal Operations Checklist\n'),
      const ChecklistHeader(manufacturer: 'Pilatus', name: 'PC-12'),
    );
    expect(
      _read('### Lancair Legacy RG550 checklist. Not approved.\n'),
      const ChecklistHeader(manufacturer: 'Lancair', name: 'Legacy RG550'),
    );
    expect(
      _read('# by Someone\r\n# Diamond DA40 for X-Plane'),
      const ChecklistHeader(manufacturer: 'Diamond Aircraft', name: 'DA40'),
    );
    expect(
      _read('# De Havilland Canada Dash 8').manufacturer,
      'De Havilland Canada',
    );
  });

  test('without a maker, what the checklist is for', () {
    expect(
      _read('# A checklist for the Hot Start Challenger 650 (X-Plane).'),
      const ChecklistHeader(name: 'Hot Start Challenger 650'),
    );
  });

  test('only comments above the first checklist are read', () {
    expect(
      _read('sw_define_colour:red:1,0,0\nsw_checklist:A\n# Cessna 172'),
      const ChecklistHeader(),
    );
    expect(_read('####\n# PREFLIGHT\n'), const ChecklistHeader());
    expect(_read('# The epiperal Piperish one'), const ChecklistHeader());
  });

  test('a maker the user added is found', () {
    final lists = _lists.adding(AircraftCategory.experimental, 'Sonex');
    expect(
      readChecklistHeader('# Sonex Xenos checklist', lists).manufacturer,
      'Sonex',
    );
    final candidate = importedCandidate(
      const ImportedChecklist(
        fileName: 'clist.txt',
        text: '# Sonex Xenos checklist',
      ),
      lists,
    );
    expect(candidate.category, AircraftCategory.experimental);
    expect(candidate.name, 'Xenos');
  });

  test('a maker of two categories leaves the category unchosen', () {
    final candidate = importedCandidate(
      const ImportedChecklist(
        fileName: 'clist.txt',
        text: '# Boeing 737-800 checklist',
      ),
    );
    expect(candidate.manufacturer, 'Boeing');
    expect(candidate.name, '737-800');
    expect(candidate.category, isNull);
  });
}
