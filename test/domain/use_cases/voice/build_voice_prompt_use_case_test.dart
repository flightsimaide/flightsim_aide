import 'package:flightsim_aide/data/parsers/aircraft_workflow_parser.dart';
import 'package:flightsim_aide/domain/models/checklist/checklist.dart';
import 'package:flightsim_aide/domain/models/checklist/checklist_progress.dart';
import 'package:flightsim_aide/domain/models/voice/fo_level.dart';
import 'package:flightsim_aide/domain/models/voice/voice_prompt.dart';
import 'package:flightsim_aide/domain/use_cases/voice/build_voice_prompt_use_case.dart';
import 'package:flutter_test/flutter_test.dart';

// The prompt after a step (D-132, GRAMMAR.md section 5d).
// AC-60

const useCase = BuildVoicePromptUseCase();

Checklist list(String body) => const AircraftWorkflowParser()
    .parse('sw_checklist:A\n$body')
    .checklists
    .single;

Checklist titled(String title) => const AircraftWorkflowParser()
    .parse('sw_checklist:A:$title\nsw_item:X')
    .checklists
    .single;

ChecklistProgress done(Iterable<int> indexes, {int cursor = 0}) =>
    ChecklistProgress.marks(
      checked: {'A': indexes.toSet()},
      cursor: {'A': cursor},
    );

VoicePrompt after(
  Checklist checklist,
  ChecklistProgress progress, {
  FoLevel level = FoLevel.reader,
  int? ticked,
  List<int> missed = const [],
}) => useCase.afterStep(
  checklist: checklist,
  progress: progress,
  level: level,
  done: ticked,
  missed: missed,
);

void main() {
  const challenge = 'sw_challenge: ON\n';
  const flow = 'sw_challenge: OFF\n';

  group('the next row', () {
    test('a flow row is read as its label only and waited for', () {
      final p = after(list('sw_item:Parking brake|SET'), done([]));
      expect(p.text, 'Parking brake');
      expect(p.waitingFor, 0);
      expect(p.waitingForChallenge, isFalse);
    });

    test('a challenge row is read as its challenge only', () {
      final p = after(
        list('${challenge}sw_item:Parking brake|SET\n$flow'),
        done([]),
      );
      expect(p.text, 'Parking brake');
      expect(p.waitingFor, 0);
      expect(p.waitingForChallenge, isTrue);
    });

    test('headings, notes, details and ticked or skipped rows are passed', () {
      final c = list(
        'sw_item:One|ON\nsw_iteminfo:Note\nsw_item_heading:Head\n'
        'sw_item_details:More\nsw_item:Two|ON\nsw_item:Three|ON',
      );
      final progress = ChecklistProgress.marks(
        checked: {
          'A': {0},
        },
        skipped: {
          'A': {4},
        },
      );
      expect(after(c, progress).waitingFor, 5);
    });

    test('an item hidden by a switch is passed', () {
      final c = list(
        'sw_switch:GPU|gpu|OFF\nsw_if|gpu|ON\nsw_item:Connect GPU|ON\nsw_else\n'
        'sw_item:Nothing|ON\nsw_end',
      );
      expect(after(c, done([0])).waitingFor, 2);
    });

    test('a flight mark is not read out', () {
      final p = after(list('sw_item:>*< FUEL SYSTEM|CHECK'), done([]));
      expect(p.text, 'fuel system');
    });

    test('a row with no result is read as its label', () {
      expect(after(list('sw_item:Doors'), done([])).text, 'Doors');
    });

    test('long capital words are read as words, short ones are kept', () {
      final p = after(list('sw_item:ENG FIRE test|AVAILABLE'), done([]));
      expect(p.text, 'ENG fire test');
    });
  });

  group('the response', () {
    final c = list(
      'sw_item:Parking brake|SET\nsw_item:Flaps|UP\nsw_item:Doors',
    );

    test('level 4 says it for the item it was waiting on', () {
      final p = after(c, done([0], cursor: 1), level: FoLevel.full, ticked: 0);
      expect(p.text, 'SET Flaps');
      expect(p.waitingFor, 1);
    });

    test('below level 4 it is not said', () {
      for (final level in [FoLevel.reader, FoLevel.assist]) {
        final p = after(c, done([0], cursor: 1), level: level, ticked: 0);
        expect(p.text, 'Flaps', reason: level.name);
      }
    });

    test('an item with no result gives nothing to say', () {
      final p = after(c, done([2]), level: FoLevel.full, ticked: 2);
      expect(p.text, 'Parking brake');
    });
  });

  group('missed items', () {
    final c = list(
      'sw_item:One|ON\nsw_item:Two|ON\nsw_item:Three|ON\nsw_item:Four|ON',
    );

    test('one or two are named, more are counted', () {
      String say(List<int> missed) =>
          after(c, done([3]), level: FoLevel.monitor, missed: missed).text;
      expect(say([0]), 'One missed');
      expect(say([0, 1]), 'One missed Two missed');
      expect(say([0, 1, 2]), '3 items missed');
    });

    test('passed over means open above a ticked item', () {
      expect(useCase.passedOver(c, done([2])), [0, 1]);
      expect(useCase.passedOver(c, done([])), isEmpty);
      final skipped = ChecklistProgress.marks(
        checked: {
          'A': {2},
        },
        skipped: {
          'A': {0},
        },
      );
      expect(useCase.passedOver(c, skipped), [1]);
      expect(useCase.openItems(c, skipped), [1, 3]);
    });
  });

  group('level 1', () {
    test('reads nothing and waits for nothing', () {
      final p = after(list('sw_item:One|ON'), done([]), level: FoLevel.monitor);
      expect(p.utterances, isEmpty);
      expect(p.waitingFor, isNull);
    });

    test('does not say the checklist is complete', () {
      final p = after(
        list('sw_item:One|ON'),
        done([0]),
        level: FoLevel.monitor,
      );
      expect(p.utterances, isEmpty);
    });
  });

  group('the levels', () {
    test('off is silent', () {
      final p = after(list('sw_item:One|ON'), done([]), level: FoLevel.off);
      expect(p, VoicePrompt.silent);
    });

    test('auto-check: the level decides, the pilot only while it is off', () {
      expect(FoLevel.off.autoChecks(userAuto: true), isTrue);
      expect(FoLevel.off.autoChecks(userAuto: false), isFalse);
      for (final level in [FoLevel.monitor, FoLevel.reader]) {
        expect(level.autoChecks(userAuto: true), isFalse, reason: level.name);
      }
      for (final level in [FoLevel.assist, FoLevel.full]) {
        expect(level.autoChecks(userAuto: false), isTrue, reason: level.name);
      }
    });
  });

  group('the ready question', () {
    test('the spoken title drops challenge and ends with checklist', () {
      String say(String title) =>
          BuildVoicePromptUseCase.spokenTitle(titled(title));
      expect(say('CHALLENGE BEFORE START'), 'before start checklist');
      expect(say('Challenge Taxi'), 'taxi checklist');
      expect(say('BEFORE TAKEOFF CHECKLIST'), 'before takeoff checklist');
      expect(say('Challenge'), 'checklist');
    });

    test('ready asks for the title', () {
      final c = titled('CHALLENGE AFTER START');
      expect(useCase.ready(c).text, 'Ready for after start checklist?');
    });

    test('a checklist starts with a challenge when its next row is one', () {
      final ch = list('sw_challenge: ON\nsw_item:Beacon|ON');
      final fl = list('sw_item:Beacon|ON');
      expect(useCase.startsWithChallenge(ch, done([])), isTrue);
      expect(useCase.startsWithChallenge(fl, done([])), isFalse);
      expect(useCase.startsWithChallenge(ch, done([0])), isFalse);
    });
  });

  group('the end', () {
    test('says the checklist is complete when every row is ticked', () {
      final c = list('sw_item:One|ON\nsw_item:Two|ON');
      final p = after(c, done([0, 1]));
      expect(p.text, 'Checklist complete');
      expect(p.complete, isTrue);
      expect(p.waitingFor, isNull);
    });

    test('a skipped row counts as done', () {
      final c = list('sw_item:One|ON\nsw_item:Two|ON');
      final progress = ChecklistProgress.marks(
        checked: {
          'A': {0},
        },
        skipped: {
          'A': {1},
        },
      );
      expect(after(c, progress).complete, isTrue);
    });
  });

  group('the other prompts', () {
    test('double check names the item', () {
      final item = list('sw_item:Parking brake|SET').items.single;
      expect(useCase.doubleCheck(item).text, 'Double check Parking brake');
    });

    test('did you mean reads the phrase back', () {
      expect(useCase.didYouMean('check').text, 'Did you mean check?');
    });
  });
}
