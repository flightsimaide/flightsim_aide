import 'package:flightsim_aide/domain/models/checklist/checklist_item.dart';
import 'package:flightsim_aide/domain/models/checklist/colour_run.dart';
import 'package:flightsim_aide/domain/models/checklist/flight_mark.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FlightMark.find', () {
    test('reads the first-flight and the last-flight mark', () {
      expect(FlightMark.find('>*< FUEL SYSTEM'), FlightMark.first);
      expect(FlightMark.find('<*> FUEL CROSSFLOW VALVE'), FlightMark.last);
    });

    test('finds a mark inside brackets', () {
      expect(FlightMark.find('(>*<CHECK)/ARM'), FlightMark.first);
    });

    test('is null where there is no mark', () {
      expect(FlightMark.find('FUEL SYSTEM'), isNull);
      expect(FlightMark.find('A > B < C *'), isNull);
    });
  });

  group('FlightMark.strip', () {
    test('drops the mark and the spaces after it', () {
      expect(FlightMark.strip('>*< FUEL SYSTEM'), 'FUEL SYSTEM');
      expect(
        FlightMark.strip('<*> FUEL CROSSFLOW VALVE'),
        'FUEL CROSSFLOW VALVE',
      );
      expect(FlightMark.strip('(>*< TEST)/SET'), '(TEST)/SET');
      expect(FlightMark.strip('(>*<CHECK)/ARM'), '(CHECK)/ARM');
    });

    test('leaves text with no mark as it is', () {
      expect(FlightMark.strip('NAV LIGHTS'), 'NAV LIGHTS');
      expect(FlightMark.strip('Red '), 'Red ');
    });
  });

  group('ChecklistItem', () {
    test('finds the mark in the label or in the result', () {
      const inLabel = ChecklistItem(
        ChecklistItemType.check,
        '>*< TCAS',
        'TEST',
      );
      const inResult = ChecklistItem(
        ChecklistItemType.check,
        'EMER LIGHTS',
        '(>*<CHECK)/ARM',
      );
      const none = ChecklistItem(ChecklistItemType.check, 'TCAS', 'TEST');
      expect(inLabel.flightMark, FlightMark.first);
      expect(inResult.flightMark, FlightMark.first);
      expect(none.flightMark, isNull);
    });

    test('keeps the label as written and shows it without the mark', () {
      const item = ChecklistItem(ChecklistItemType.check, '<*> FUEL', 'CHECK');
      expect(item.label, '<*> FUEL');
      expect(item.displayLabelParts, const [ColourRun('FUEL')]);
      expect(item.displayResultParts, const [ColourRun('CHECK')]);
    });
  });
}
