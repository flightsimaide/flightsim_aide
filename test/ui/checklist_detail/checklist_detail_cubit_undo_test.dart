import 'package:flightsim_aide/data/parsers/aircraft_workflow_parser.dart';
import 'package:flightsim_aide/domain/models/flight_sim/connection_status.dart';
import 'package:flightsim_aide/domain/models/settings/user_options.dart';
import 'package:flightsim_aide/ui/checklist_detail/cubit/checklist_detail_cubit.dart';
import 'package:flightsim_aide/ui/checklist_detail/cubit/checklist_detail_state.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/fakes/repositories/fake_checklist_progress_repository.dart';
import '../../../testing/fakes/repositories/fake_checklist_repository.dart';
import '../../../testing/fakes/repositories/fake_flight_sim_repository.dart';
import '../../../testing/fakes/repositories/fake_settings_repository.dart';
import '../../../testing/fakes/services/manual_clock.dart';

// Undo on untick (D-113): unticking an item puts back the datarefs that
// changed while it was the open item.

const _text = '''
sw_checklist:Start
sw_item:Gear|DOWN:a/gear:1
sw_item:Flaps|SET:a/flaps:1
sw_item:Manual|DONE
sw_item:Pump|ON:a/pump:1
''';

void main() {
  late FakeChecklistRepository checklists;
  late FakeChecklistProgressRepository progress;
  late FakeFlightSimRepository sim;
  late FakeSettingsRepository settings;
  late ManualClock clock;
  late ChecklistDetailCubit cubit;

  ChecklistDetailCubit open() => ChecklistDetailCubit(
    checklistName: 'Start',
    checklistRepository: checklists,
    progressRepository: progress,
    flightSim: sim,
    settings: settings,
  )..load();

  setUp(() {
    clock = ManualClock();
    settings = FakeSettingsRepository();
    sim = FakeFlightSimRepository(clock: clock, settings: settings)
      ..setStatus(const ConnectionConnected());
    checklists = FakeChecklistRepository(
      current: const AircraftWorkflowParser().parse(_text),
    );
    progress = FakeChecklistProgressRepository();
  });

  tearDown(() async {
    await cubit.close();
    await sim.dispose();
    await checklists.dispose();
    await progress.dispose();
  });

  ChecklistDetailLoaded loaded() => cubit.state as ChecklistDetailLoaded;
  bool checked(int row) => loaded().rows[row].checked;

  Future<void> tick([int ms = 500]) async {
    clock.advance(Duration(milliseconds: ms));
    await pumpEventQueue();
  }

  void setValues(Map<String, double?> values) {
    for (final e in values.entries) {
      sim.signals.setValue(e.key, e.value);
    }
  }

  Future<void> tap(int row) async {
    cubit.toggle(row);
    await pumpEventQueue();
  }

  Future<void> undoOn([bool on = true]) =>
      settings.update((o) => o.set(UserOptions.undoOnUntickOption, on));

  /// Gear and flaps are both off, then the pilot sets gear and then flaps.
  Future<void> flyBoth() async {
    cubit = open();
    setValues({'a/gear': 0, 'a/flaps': 0, 'a/pump': 0});
    await tick();
    setValues({'a/gear': 1});
    await tick();
    setValues({'a/flaps': 1});
    await tick();
    expect([checked(0), checked(1)], [true, true]);
  }

  test('an untick puts back what changed while that item was open', () async {
    await undoOn();
    await flyBoth();
    await tap(1);
    expect(sim.sets, [('a/flaps', 0)]);
    expect(checked(1), isFalse);
    await tick();
    expect(checked(1), isFalse, reason: 'the condition is false again');
  });

  test('unticking the item above goes back one more step', () async {
    await undoOn();
    await flyBoth();
    await tap(1);
    await tap(0);
    expect(sim.sets, [('a/flaps', 0), ('a/gear', 0)]);
  });

  test('the item itself can be set again and undone again', () async {
    await undoOn();
    await flyBoth();
    await tap(1);
    await tick();
    setValues({'a/flaps': 1});
    await tick();
    expect(checked(1), isTrue);
    await tap(1);
    expect(sim.sets, [('a/flaps', 0), ('a/flaps', 0)]);
  });

  test('nothing is written when the option is off (the default)', () async {
    await flyBoth();
    await tap(1);
    expect(sim.sets, isEmpty);
  });

  test(
    'an item that was already true changed nothing: nothing is written',
    () async {
      await undoOn();
      cubit = open();
      setValues({'a/gear': 1, 'a/flaps': 1});
      await tick();
      expect([checked(0), checked(1)], [true, true]);
      await tap(1);
      expect(sim.sets, isEmpty);
    },
  );

  test('an item with no condition has nothing to undo', () async {
    await undoOn();
    await flyBoth();
    await tap(2);
    await tap(2);
    expect(sim.sets, isEmpty);
  });

  test('writes switched off in the sim: a notice, no write', () async {
    await undoOn();
    await flyBoth();
    sim.writes = false;
    final notices = <String>[];
    final sub = cubit.undoNotices.listen(notices.add);
    addTearDown(sub.cancel);
    await tap(1);
    expect(sim.sets, isEmpty);
    expect(notices.single, contains('Allow writes'));
  });

  test('a refused write is said, with the name', () async {
    await undoOn();
    await flyBoth();
    sim.refuseWritesWith = 'unsupported';
    final notices = <String>[];
    final sub = cubit.undoNotices.listen(notices.add);
    addTearDown(sub.cancel);
    await tap(1);
    expect(notices.single, contains('a/flaps'));
  });

  test('Reset forgets the history', () async {
    await undoOn();
    await flyBoth();
    cubit.reset();
    await pumpEventQueue();
    await tap(0); // ticks gear again by hand
    await tap(0); // and unticks it
    expect(sim.sets, isEmpty);
  });
}
