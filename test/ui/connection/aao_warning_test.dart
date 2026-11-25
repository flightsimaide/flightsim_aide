import 'package:flightsim_aide/data/repositories/flight_sim/aao_repository.dart';
import 'package:flightsim_aide/data/repositories/flight_sim/flight_sim_repository_local.dart';
import 'package:flightsim_aide/domain/models/aircraft/aircraft_identity.dart';
import 'package:flightsim_aide/domain/models/flight_sim/connection_status.dart';
import 'package:flightsim_aide/ui/connection/cubit/aao_warning_cubit.dart';
import 'package:flightsim_aide/ui/connection/cubit/connection_cubit.dart';
import 'package:flightsim_aide/ui/connection/widgets/aao_warning_host.dart';
import 'package:flightsim_aide/utils/app_exception.dart';
import 'package:flightsim_aide/utils/result.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../testing/fakes/repositories/fake_settings_repository.dart';
import '../../../testing/fakes/services/manual_clock.dart';

class _Repository extends Mock implements AaoRepository {}

AircraftIdentity _aircraft(String path, {int generation = 1}) =>
    AircraftIdentity(
      icao: '',
      description: 'Plane $path',
      aircraftPath: path,
      checklistPath: '$path.txt',
      generation: generation,
    );

void main() {
  late FlightSimRepositoryLocal sim;
  late _Repository repository;
  late ConnectionCubit connection;
  late ManualClock clock;

  setUp(() {
    sim = FlightSimRepositoryLocal();
    repository = _Repository();
    clock = ManualClock();
    connection = ConnectionCubit(
      flightSim: sim,
      settings: FakeSettingsRepository(),
    );
    when(() => repository.isRunning()).thenAnswer((_) async => const Ok(false));
    when(() => repository.start()).thenAnswer((_) async => const Ok(null));
  });
  tearDown(() async {
    await connection.close();
    await sim.dispose();
  });

  void connect(String path, {int generation = 1}) {
    sim.setAircraft(_aircraft(path, generation: generation));
    sim.setStatus(const ConnectionConnected());
  }

  AaoWarningCubit build() => AaoWarningCubit(
    connection: connection,
    repository: repository,
    clock: clock,
  );

  group('AaoWarningCubit', () {
    test('says nothing while no simulator is connected', () async {
      final cubit = build();
      addTearDown(cubit.close);
      await pumpEventQueue();
      expect(cubit.state, const AaoQuiet());
      verifyNever(() => repository.isRunning());
    });

    test(
      'warns when the first aircraft arrives and AAO is not running',
      () async {
        final cubit = build();
        addTearDown(cubit.close);
        connect('msfs/a');
        await pumpEventQueue();
        expect(cubit.state, const AaoMissing());
      },
    );

    test('does not warn when AAO is running', () async {
      when(() => repository.isRunning())
          .thenAnswer((_) async => const Ok(true));
      final cubit = build();
      addTearDown(cubit.close);
      connect('msfs/a');
      await pumpEventQueue();
      expect(cubit.state, const AaoQuiet());
    });

    test(
      'does not warn when the plugin cannot say (another simulator)',
      () async {
        when(() => repository.isRunning())
            .thenAnswer((_) async => Error(ProtocolError('HTTP 404')));
        final cubit = build();
        addTearDown(cubit.close);
        connect('Aircraft/C172/c172.acf');
        await pumpEventQueue();
        expect(cubit.state, const AaoQuiet());
      },
    );

    test('a reload of the same aircraft does not ask again', () async {
      final cubit = build();
      addTearDown(cubit.close);
      connect('msfs/a');
      await pumpEventQueue();
      cubit.dismiss();
      connect('msfs/a', generation: 2);
      await pumpEventQueue();
      expect(cubit.state, const AaoQuiet());
      verify(() => repository.isRunning()).called(1);
    });

    test('a different aircraft asks again', () async {
      final cubit = build();
      addTearDown(cubit.close);
      connect('msfs/a');
      await pumpEventQueue();
      cubit.dismiss();
      connect('msfs/b', generation: 2);
      await pumpEventQueue();
      expect(cubit.state, const AaoMissing());
      verify(() => repository.isRunning()).called(2);
    });

    test(
      'a lost and found connection with the same aircraft does not ask again',
      () async {
        final cubit = build();
        addTearDown(cubit.close);
        connect('msfs/a');
        await pumpEventQueue();
        cubit.dismiss();
        sim.setStatus(const ConnectionSearching());
        await pumpEventQueue();
        connect('msfs/a');
        await pumpEventQueue();
        expect(cubit.state, const AaoQuiet());
        verify(() => repository.isRunning()).called(1);
      },
    );

    test('with the warning turned off nothing is asked, and turning it on asks the next time the aircraft is reported', () async {
      var enabled = false;
      final cubit = AaoWarningCubit(
        connection: connection,
        repository: repository,
        clock: clock,
        enabled: () => enabled,
      );
      addTearDown(cubit.close);
      connect('msfs/a');
      await pumpEventQueue();
      expect(cubit.state, const AaoQuiet());
      verifyNever(() => repository.isRunning());
      enabled = true;
      connect('msfs/a', generation: 2);
      await pumpEventQueue();
      expect(cubit.state, const AaoMissing());
    });

    test('the pre-flight "no aircraft" path is not asked about', () async {
      final cubit = build();
      addTearDown(cubit.close);
      connect('msfs/none');
      await pumpEventQueue();
      expect(cubit.state, const AaoQuiet());
      verifyNever(() => repository.isRunning());
      connect('msfs/a', generation: 2);
      await pumpEventQueue();
      expect(cubit.state, const AaoMissing());
    });

    test(
      'while the warning is up it looks again, and closes once AAO runs',
      () async {
        final cubit = build();
        addTearDown(cubit.close);
        connect('msfs/a');
        await pumpEventQueue();
        expect(cubit.state, const AaoMissing());
        clock.advance(AaoWarningCubit.recheckEvery);
        await pumpEventQueue();
        expect(cubit.state, const AaoMissing());
        when(() => repository.isRunning())
            .thenAnswer((_) async => const Ok(true));
        clock.advance(AaoWarningCubit.recheckEvery);
        await pumpEventQueue();
        expect(cubit.state, const AaoQuiet());
        expect(clock.pendingTimers, 0);
      },
    );

    test('it stops looking after Not now', () async {
      final cubit = build();
      addTearDown(cubit.close);
      connect('msfs/a');
      await pumpEventQueue();
      cubit.dismiss();
      expect(clock.pendingTimers, 0);
      clearInteractions(repository);
      clock.advance(const Duration(minutes: 1));
      await pumpEventQueue();
      verifyNever(() => repository.isRunning());
    });

    test('Start AAO sends the start and closes the question', () async {
      final cubit = build();
      addTearDown(cubit.close);
      connect('msfs/a');
      await pumpEventQueue();
      await cubit.start();
      expect(cubit.state, const AaoQuiet());
      verify(() => repository.start()).called(1);
    });

    test('a start that fails keeps the question, marked as failed', () async {
      when(() => repository.start())
          .thenAnswer((_) async => Error(PluginUnreachable()));
      final cubit = build();
      addTearDown(cubit.close);
      connect('msfs/a');
      await pumpEventQueue();
      await cubit.start();
      expect(cubit.state, const AaoMissing(failed: true));
    });

    test('Not now closes the question', () async {
      final cubit = build();
      addTearDown(cubit.close);
      connect('msfs/a');
      await pumpEventQueue();
      cubit.dismiss();
      expect(cubit.state, const AaoQuiet());
    });
  });

  group('AaoWarningHost', () {
    Future<AaoWarningCubit> pumpHost(WidgetTester tester) async {
      final cubit = build();
      addTearDown(cubit.close);
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider<AaoWarningCubit>.value(
            value: cubit,
            child: const AaoWarningHost(child: Scaffold(body: Text('page'))),
          ),
        ),
      );
      return cubit;
    }

    testWidgets('shows the warning with both buttons, and Not now closes it', (
      tester,
    ) async {
      final cubit = await pumpHost(tester);
      await tester.runAsync(() async {
        connect('msfs/a');
        await pumpEventQueue();
      });
      await tester.pumpAndSettle();
      expect(find.text('AAO is not running'), findsOneWidget);
      expect(find.byKey(const Key('aao-start')), findsOneWidget);
      await tester.tap(find.byKey(const Key('aao-not-now')));
      await tester.pumpAndSettle();
      expect(find.text('AAO is not running'), findsNothing);
      expect(cubit.state, const AaoQuiet());
    });

    testWidgets('Start AAO sends the start and closes the warning', (
      tester,
    ) async {
      await pumpHost(tester);
      await tester.runAsync(() async {
        connect('msfs/a');
        await pumpEventQueue();
      });
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('aao-start')));
      await tester.pumpAndSettle();
      verify(() => repository.start()).called(1);
      expect(find.text('AAO is not running'), findsNothing);
    });
  });
}
