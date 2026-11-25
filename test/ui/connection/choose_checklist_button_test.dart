import 'package:flightsim_aide/data/repositories/checklist/checklist_choice_repository.dart';
import 'package:flightsim_aide/data/repositories/flight_sim/flight_sim_repository_local.dart';
import 'package:flightsim_aide/domain/models/aircraft/aircraft_identity.dart';
import 'package:flightsim_aide/domain/models/aircraft/checklist_choices.dart';
import 'package:flightsim_aide/domain/models/flight_sim/connection_status.dart';
import 'package:flightsim_aide/ui/connection/cubit/connection_cubit.dart';
import 'package:flightsim_aide/ui/connection/widgets/checklist_choice_dialog.dart';
import 'package:flightsim_aide/ui/connection/widgets/connection_panel.dart';
import 'package:flightsim_aide/utils/app_exception.dart';
import 'package:flightsim_aide/utils/result.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../testing/fakes/repositories/fake_settings_repository.dart';
import '../../../testing/fakes/services/manual_clock.dart';

class _Repository extends Mock implements ChecklistChoiceRepository {}

const _matched = AircraftIdentity(
  icao: '',
  description: 'Plane X',
  aircraftPath: 'msfs/alpha',
  checklistPath: r'C:\Sim\alpha_clist.txt',
);
const _unmatched = AircraftIdentity(
  icao: '',
  description: 'Plane X',
  aircraftPath: 'msfs/unmatched',
  choiceNeeded: true,
);

ChecklistChoices _choices(
  List<String> names, {
  String current = '',
  String system = '',
}) => ChecklistChoices(
  names: names,
  title: 'Plane X',
  current: current,
  system: system,
);

void main() {
  late FlightSimRepositoryLocal sim;
  late ConnectionCubit cubit;
  late _Repository repository;

  setUp(() {
    sim = FlightSimRepositoryLocal();
    cubit = ConnectionCubit(
      flightSim: sim,
      settings: FakeSettingsRepository(),
      clock: ManualClock(),
    );
    repository = _Repository();
    when(() => repository.choices())
        .thenAnswer((_) async => Ok(_choices(['alpha'], current: 'alpha')));
  });
  tearDown(() async {
    await cubit.close();
    await sim.dispose();
  });

  Future<void> pumpPanel(WidgetTester tester) async {
    await tester.pumpWidget(
      RepositoryProvider<ChecklistChoiceRepository>.value(
        value: repository,
        child: MaterialApp(
          home: Scaffold(
            body: BlocProvider.value(
              value: cubit,
              child: const SingleChildScrollView(child: ConnectionPanel()),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Finder select() => find.ancestor(
    of: find.text(selectChecklistLabel),
    matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
  );
  bool enabled(WidgetTester tester) =>
      tester.widget<ButtonStyleButton>(select()).onPressed != null;

  testWidgets('connected: both buttons are always there', (tester) async {
    sim.setAircraft(_matched);
    sim.setStatus(const ConnectionConnected());
    await pumpPanel(tester);
    expect(select(), findsOneWidget);
    expect(find.text('Reload'), findsOneWidget);
    expect(find.text('Connected to X-Plane'), findsOneWidget);
    expect(find.text('alpha_clist.txt'), findsOneWidget);
  });

  testWidgets('connected with several checklists: Select is enabled and '
      'opens the list', (tester) async {
    when(() => repository.choices()).thenAnswer(
      (_) async => Ok(_choices(['alpha', 'beta'], current: 'alpha')),
    );
    sim.setAircraft(_matched);
    sim.setStatus(const ConnectionConnected());
    await pumpPanel(tester);
    expect(enabled(tester), isTrue);
    await tester.tap(select());
    await tester.pumpAndSettle();
    expect(find.text(checklistChoiceTitle), findsOneWidget);
    expect(
      find.textContaining('Select the checklist for Plane X.'),
      findsOneWidget,
    );
  });

  testWidgets('connected with one checklist: Select is greyed out', (
    tester,
  ) async {
    sim.setAircraft(_matched);
    sim.setStatus(const ConnectionConnected());
    await pumpPanel(tester);
    expect(select(), findsOneWidget);
    expect(enabled(tester), isFalse);
  });

  testWidgets('a plugin that cannot list checklists: Select is greyed out', (
    tester,
  ) async {
    when(() => repository.choices())
        .thenAnswer((_) async => Error(PluginUnreachable()));
    sim.setAircraft(_matched);
    sim.setStatus(const ConnectionConnected());
    await pumpPanel(tester);
    expect(enabled(tester), isFalse);
  });

  testWidgets('no match: Select is enabled even with one checklist and '
      'opens the no-match dialog', (tester) async {
    when(() => repository.choices())
        .thenAnswer((_) async => Ok(_choices(['alpha'])));
    sim.setAircraft(_unmatched);
    sim.setStatus(const ConnectionConnected());
    await pumpPanel(tester);
    expect(find.text('Connected to X-Plane'), findsOneWidget);
    expect(find.text('None found for this aircraft'), findsOneWidget);
    expect(find.text('Reload'), findsOneWidget);
    expect(enabled(tester), isTrue);
    expect(
      tester.widget<ButtonStyleButton>(select()),
      isA<FilledButton>(),
      reason: 'the way forward is the filled button',
    );
    await tester.tap(select());
    await tester.pumpAndSettle();
    expect(find.text(checklistChoiceTitle), findsOneWidget);
    expect(
      find.textContaining('No checklist match for Plane X.'),
      findsOneWidget,
    );
  });

  testWidgets('no match and nothing to pick: Select is greyed out', (
    tester,
  ) async {
    when(() => repository.choices())
        .thenAnswer((_) async => Ok(_choices(const [])));
    sim.setAircraft(
      const AircraftIdentity(
        icao: 'PA28',
        description: 'Piper Archer',
        aircraftPath: 'c.acf',
      ),
    );
    sim.setStatus(const ConnectionConnected());
    await pumpPanel(tester);
    expect(find.text('None found for this aircraft'), findsOneWidget);
    expect(enabled(tester), isFalse);
  });

  testWidgets('the count is asked again on Reload', (tester) async {
    var several = false;
    when(() => repository.choices()).thenAnswer(
      (_) async => Ok(
        _choices(several ? ['alpha', 'beta'] : ['alpha'], current: 'alpha'),
      ),
    );
    sim.setAircraft(_matched);
    sim.setStatus(const ConnectionConnected());
    await pumpPanel(tester);
    expect(enabled(tester), isFalse);
    several = true;
    await tester.tap(find.text('Reload'));
    await tester.pump();
    await tester.pump();
    expect(enabled(tester), isTrue);
  });

  testWidgets('the checklist in use is not on the list, and a pick for it is '
      'asked about first, then remembered', (tester) async {
    when(() => repository.choices()).thenAnswer(
      (_) async => Ok(_choices(['alpha', 'beta'], current: 'alpha')),
    );
    when(() => repository.choose('beta'))
        .thenAnswer((_) async => const Ok(null));
    sim.setAircraft(_matched);
    sim.setStatus(const ConnectionConnected());
    await pumpPanel(tester);
    await tester.tap(select());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('choice-alpha')), findsNothing);
    expect(find.byKey(const Key('choice-beta')), findsOneWidget);
    await tester.tap(find.byKey(const Key('choice-beta')));
    await tester.pumpAndSettle();
    expect(find.text(checklistChoiceWarningTitle), findsOneWidget);
    await tester.tap(find.text(checklistChoiceContinue));
    await tester.pumpAndSettle();
    verify(() => repository.choose('beta')).called(1);
    expect(find.text(checklistChoiceTitle), findsNothing);
  });

  testWidgets('when nothing matched, a pick is confirmed and remembered', (
    tester,
  ) async {
    when(() => repository.choices())
        .thenAnswer((_) async => Ok(_choices(['alpha', 'beta'])));
    when(() => repository.choose('beta'))
        .thenAnswer((_) async => const Ok(null));
    sim.setAircraft(_unmatched);
    sim.setStatus(const ConnectionConnected());
    await pumpPanel(tester);
    await tester.tap(select());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('choice-beta')));
    await tester.pumpAndSettle();
    expect(find.text(checklistChoiceWarningTitle), findsOneWidget);
    verifyNever(
      () => repository.choose(any(), remember: any(named: 'remember')),
    );
    await tester.tap(find.text(checklistChoiceContinue));
    await tester.pumpAndSettle();
    verify(() => repository.choose('beta')).called(1);
  });

  testWidgets('a confirmed pick makes the new checklist open without an '
      'aircraft changed question', (tester) async {
    when(() => repository.choices()).thenAnswer(
      (_) async => Ok(_choices(['alpha', 'beta'], current: 'alpha')),
    );
    when(() => repository.choose('beta'))
        .thenAnswer((_) async => const Ok(null));
    sim.setAircraft(_matched);
    sim.setStatus(const ConnectionConnected());
    await pumpPanel(tester);
    expect(cubit.switchedByUser, isFalse);
    await tester.tap(select());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('choice-beta')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(checklistChoiceContinue));
    await tester.pumpAndSettle();
    expect(cubit.switchedByUser, isTrue);
  });

  testWidgets('picking the checklist the simulator itself gives needs no '
      'question and takes the earlier pick back', (tester) async {
    when(() => repository.choices()).thenAnswer(
      (_) async =>
          Ok(_choices(['alpha', 'beta'], current: 'beta', system: 'alpha')),
    );
    when(() => repository.choose(null)).thenAnswer((_) async => const Ok(null));
    sim.setAircraft(_matched);
    sim.setStatus(const ConnectionConnected());
    await pumpPanel(tester);
    await tester.tap(select());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('choice-alpha')));
    await tester.pumpAndSettle();
    expect(find.text(checklistChoiceWarningTitle), findsNothing);
    verify(() => repository.choose(null)).called(1);
  });
}
