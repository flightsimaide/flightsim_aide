import 'package:flightsim_aide/data/repositories/flight_sim/flight_sim_repository_local.dart';
import 'package:flightsim_aide/domain/models/flight_sim/connection_status.dart';
import 'package:flightsim_aide/ui/connection/cubit/sim_only_cubit.dart';
import 'package:flightsim_aide/ui/connection/widgets/sim_only_host.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late FlightSimRepositoryLocal sim;
  late SimOnlyCubit cubit;

  Future<void> pump(WidgetTester tester) async {
    sim = FlightSimRepositoryLocal();
    cubit = SimOnlyCubit(flightSim: sim);
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: const MaterialApp(home: SimOnlyHost(child: Scaffold())),
      ),
    );
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await cubit.close();
      await sim.dispose();
    });
  }

  final dialog = find.byKey(const Key('sim-only-dialog'));

  testWidgets('asks only after the wait, and needs the box ticked', (
    tester,
  ) async {
    await pump(tester);
    await tester.pump(const Duration(seconds: 4));
    expect(dialog, findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);
    await tester.tap(find.byKey(const Key('sim-only-continue')));
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);
    await tester.tap(find.byKey(const Key('sim-only-check')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('sim-only-continue')));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(cubit.state, SimOnlyState.done);
    await finish(tester);
  });

  testWidgets('a simulator found in time means no question, ever', (
    tester,
  ) async {
    await pump(tester);
    sim.setStatus(const ConnectionConnected());
    await tester.pump();
    sim.setStatus(const ConnectionSimUnreachable());
    await tester.pump(const Duration(seconds: 10));
    expect(dialog, findsNothing);
    await finish(tester);
  });

  testWidgets('a simulator found while asking closes the question', (
    tester,
  ) async {
    await pump(tester);
    await tester.pump(simOnlyDelay);
    await tester.pumpAndSettle();
    sim.setStatus(const ConnectionConnected());
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    await finish(tester);
  });
}
