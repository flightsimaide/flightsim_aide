import 'package:flightsim_aide/data/repositories/checklist/checklist_choice_repository.dart';
import 'package:flightsim_aide/data/repositories/flight_sim/flight_sim_repository_local.dart';
import 'package:flightsim_aide/domain/models/aircraft/aircraft_identity.dart';
import 'package:flightsim_aide/domain/models/aircraft/checklist_choices.dart';
import 'package:flightsim_aide/domain/models/flight_sim/connection_status.dart';
import 'package:flightsim_aide/ui/connection/cubit/connection_cubit.dart';
import 'package:flightsim_aide/ui/connection/widgets/checklist_choice_dialog.dart';
import 'package:flightsim_aide/ui/connection/widgets/connection_panel.dart';
import 'package:flightsim_aide/utils/result.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../testing/fakes/repositories/fake_settings_repository.dart';
import '../../../testing/fakes/services/manual_clock.dart';

class _Repository extends Mock implements ChecklistChoiceRepository {}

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
    when(() => repository.choices()).thenAnswer(
      (_) async =>
          const Ok(ChecklistChoices(names: ['alpha'], title: 'Plane X')),
    );
  });
  tearDown(() async {
    await cubit.close();
    await sim.dispose();
  });

  Future<void> pumpPanel(WidgetTester tester) => tester.pumpWidget(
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

  testWidgets('an aircraft that needs a choice shows the Choose button', (
    tester,
  ) async {
    sim.setAircraft(
      const AircraftIdentity(
        icao: '',
        description: 'Plane X',
        aircraftPath: 'msfs/unmatched',
        choiceNeeded: true,
      ),
    );
    sim.setStatus(const ConnectionConnected());
    await pumpPanel(tester);
    await tester.pump();
    expect(find.text('Aircraft has no Checklist'), findsOneWidget);
    await tester.tap(find.text('Choose checklist'));
    await tester.pumpAndSettle();
    expect(find.text(checklistChoiceTitle), findsOneWidget);
    expect(find.text('alpha'), findsOneWidget);
  });

  testWidgets(
    'an aircraft with no checklist and nothing to pick has no button',
    (tester) async {
      sim.setAircraft(
        const AircraftIdentity(
          icao: '',
          description: 'Plane X',
          aircraftPath: 'msfs/unmatched',
        ),
      );
      sim.setStatus(const ConnectionConnected());
      await pumpPanel(tester);
      await tester.pump();
      expect(find.text('Aircraft has no Checklist'), findsOneWidget);
      expect(find.text('Choose checklist'), findsNothing);
    },
  );
}
