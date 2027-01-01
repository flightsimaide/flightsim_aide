import 'package:flightsim_aide/data/parsers/aircraft_workflow_parser.dart';
import 'package:flightsim_aide/domain/models/checklist/checklist_item.dart';
import 'package:flightsim_aide/domain/models/checklist/first_officer_action.dart';
import 'package:flutter_test/flutter_test.dart';

// First-officer action lines (GRAMMAR.md section 5e, D-108): FA1 to FA7.

({List<ChecklistItem> items, List<String> warnings}) run(String body) {
  final doc = const AircraftWorkflowParser().parse('sw_checklist:A\n$body');
  return (items: doc.checklists.single.items, warnings: doc.warnings);
}

const gear = 'sw_item:LDG GEAR|UP:CL650/pedestal/gear/ldg_value:0\n';

void main() {
  group('sw_item_action (FA1, FA2)', () {
    test('a set and a command attach to the item above, in file order', () {
      final r = run(
        '${gear}sw_item_action:set CL650/pedestal/gear/ldg 0\n'
        'sw_item_action:command CL650/pedestal/gear/horn',
      );
      expect(r.warnings, isEmpty);
      expect(r.items, hasLength(1));
      expect(r.items.single.actions, const [
        FirstOfficerAction.set('CL650/pedestal/gear/ldg', 0),
        FirstOfficerAction.command('CL650/pedestal/gear/horn'),
      ]);
      expect(r.items.single.needsConfirm, isFalse);
    });

    test('a command takes once, begin or end in any case; once by default', () {
      final r = run(
        '${gear}sw_item_action:COMMAND a/b BEGIN\n'
        'sw_item_action:command a/b end\n'
        'sw_item_action:command a/b once',
      );
      expect(r.warnings, isEmpty);
      expect(r.items.single.actions.map((a) => a.phase), [
        ActionPhase.begin,
        ActionPhase.end,
        ActionPhase.once,
      ]);
    });

    test('a set takes an array element and a negative or decimal number', () {
      final r = run('${gear}sw_item_action:set arr/float[3] -0.5');
      expect(r.warnings, isEmpty);
      expect(
        r.items.single.actions.single,
        const FirstOfficerAction.set('arr/float[3]', -0.5),
      );
    });

    test('the line is not an item and details lines may sit between', () {
      final r = run(
        '${gear}sw_item_details:Move the lever\n'
        'sw_item_action:set a/b 1\n'
        'sw_item:NEXT|ON',
      );
      expect(r.warnings, isEmpty);
      expect(r.items.map((i) => i.label), [
        'LDG GEAR',
        'Move the lever',
        'NEXT',
      ]);
      expect(r.items.first.actions, hasLength(1));
      expect(r.items.last.actions, isEmpty);
    });

    test('a quoted name may hold & and spaces', () {
      final r = run(
        '${gear}sw_item_action:set "CL650/CB/A&B x" 1\n'
        "sw_item_action:command 'a b/c' begin",
      );
      expect(r.warnings, isEmpty);
      expect(r.items.single.actions, const [
        FirstOfficerAction.set('CL650/CB/A&B x', 1),
        FirstOfficerAction.command('a b/c', ActionPhase.begin),
      ]);
    });

    test('a file without the lines is unchanged', () {
      final r = run('${gear}sw_item:FLAPS|0');
      expect(r.warnings, isEmpty);
      expect(
        r.items.every((i) => i.actions.isEmpty && !i.needsConfirm),
        isTrue,
      );
    });
  });

  group('sw_item_confirm (FA3)', () {
    test('marks the item above; text and repeats change nothing', () {
      final r = run(
        '${gear}sw_item_confirm:\n'
        'sw_item_confirm:please\n'
        'sw_item_action:set a/b 0\n'
        'sw_item:NEXT|ON',
      );
      expect(r.warnings, isEmpty);
      expect(r.items.first.needsConfirm, isTrue);
      expect(r.items.last.needsConfirm, isFalse);
    });

    test('the bare keyword works too', () {
      final r = run('${gear}sw_item_confirm');
      expect(r.warnings, isEmpty);
      expect(r.items.single.needsConfirm, isTrue);
    });

    test('with no item above it warns', () {
      final doc = const AircraftWorkflowParser().parse(
        'sw_checklist:A\nsw_item_confirm:',
      );
      expect(doc.warnings, [
        'Line 2: sw_item_confirm has no item above',
        'Line 1: checklist "A" has no items; dropped',
        'No checklists found',
      ]);
    });
  });

  group('warnings (FA4, FA5)', () {
    test('an item with actions and no condition warns once and keeps them', () {
      final r = run(
        'sw_item:LDG GEAR|UP\n'
        'sw_item_action:set a/b 0\n'
        'sw_item_action:set a/c 1',
      );
      expect(r.warnings, [
        'Line 3: sw_item_action has no condition to verify with',
      ]);
      expect(r.items.single.actions, hasLength(2));
    });

    test('no item above: a heading, a note and the start of the list', () {
      final r = run(
        'sw_item_action:set a/b 1\n'
        'sw_item_heading:Head\n'
        'sw_item_action:set a/b 1\n'
        'sw_iteminfo:A note\n'
        'sw_item_action:set a/b 1\n'
        'sw_itemvoid:Void\n'
        'sw_item_action:set a/b 1',
      );
      expect(
        r.warnings.where((w) => w.contains('has no item above')),
        hasLength(4),
      );
      expect(r.items.every((i) => i.actions.isEmpty), isTrue);
    });

    test('bad forms are skipped with their own warning', () {
      final r = run(
        '$gear'
        'sw_item_action:toggle a/b\n'
        'sw_item_action:\n'
        'sw_item_action:set a/b\n'
        'sw_item_action:set a/b high\n'
        'sw_item_action:set a/b 1 2\n'
        'sw_item_action:set a/b nan\n'
        'sw_item_action:set "a/b 1\n'
        'sw_item_action:command\n'
        'sw_item_action:command a/b hold\n'
        'sw_item_action:command a/b once extra',
      );
      expect(r.warnings, [
        'Line 3: sw_item_action needs set or command',
        'Line 4: sw_item_action needs set or command',
        'Line 5: sw_item_action set needs a name and a number',
        'Line 6: sw_item_action set needs a name and a number',
        'Line 7: sw_item_action set needs a name and a number',
        'Line 8: sw_item_action set needs a name and a number',
        'Line 9: sw_item_action set needs a name and a number',
        'Line 10: sw_item_action command needs a name',
        'Line 11: sw_item_action phase must be once, begin or end',
        'Line 12: sw_item_action phase must be once, begin or end',
      ]);
      expect(r.items.single.actions, isEmpty);
    });
  });

  group('blocks (FA7)', () {
    test('a challenge row keeps its actions and stays a challenge row', () {
      final r = run(
        'sw_challenge: ON\n'
        '${gear}sw_item_action:set a/b 0\n'
        'sw_challenge: OFF',
      );
      expect(r.warnings, isEmpty);
      expect(r.items.single.challenge, isTrue);
      expect(r.items.single.actions, hasLength(1));
    });

    test('a gated row keeps its actions when the switch is defined', () {
      final r = run(
        'sw_switch:Icing|ice|ON\n'
        'sw_if|ice|ON\n'
        '${gear}sw_item_action:set a/b 0\n'
        'sw_item_confirm:\n'
        'sw_end',
      );
      final gated = r.items.firstWhere((i) => i.label == 'LDG GEAR');
      expect(gated.gate, isNotNull);
      expect(gated.actions, hasLength(1));
      expect(gated.needsConfirm, isTrue);
    });

    test('equal items with different actions are not equal', () {
      final a = run('${gear}sw_item_action:set a/b 0').items.single;
      final b = run('${gear}sw_item_action:set a/b 1').items.single;
      expect(a, isNot(b));
    });
  });
}
