import 'package:flightsim_aide/data/repositories/flight_sim/flight_sim_repository_local.dart';
import 'package:flightsim_aide/domain/models/aircraft/aircraft_identity.dart';
import 'package:flightsim_aide/domain/models/flight_sim/connection_status.dart';
import 'package:flightsim_aide/ui/connection/cubit/connection_cubit.dart';
import 'package:flightsim_aide/ui/connection/cubit/connection_notice_cubit.dart';
import 'package:flightsim_aide/ui/connection/widgets/connection_notices.dart';
import 'package:flightsim_aide/ui/core/themes/app_theme.dart';
import 'package:flightsim_aide/ui/core/themes/status_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../testing/fakes/repositories/fake_settings_repository.dart';
import '../../../testing/fakes/services/manual_clock.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05;
  final y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

void main() {
  for (final (name, theme) in [
    ('dark', AppTheme.dark),
    ('light', AppTheme.light),
  ]) {
    testWidgets('the lost notice is amber and readable, $name theme', (
      tester,
    ) async {
      final sim = FlightSimRepositoryLocal();
      final connection = ConnectionCubit(
        flightSim: sim,
        settings: FakeSettingsRepository(),
        clock: ManualClock(),
      );
      final notices = ConnectionNoticeCubit(connection: connection);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) =>
                const Scaffold(body: ConnectionNotices(child: SizedBox())),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<ConnectionCubit>.value(value: connection),
            BlocProvider<ConnectionNoticeCubit>.value(value: notices),
          ],
          child: MaterialApp.router(theme: theme, routerConfig: router),
        ),
      );
      Future<void> status(ConnectionStatus s) async {
        sim.setStatus(s);
        await tester.runAsync(pumpEventQueue);
        await tester.pump();
      }

      sim.setAircraft(
        const AircraftIdentity(
          icao: 'C172',
          description: 'Cessna 172',
          aircraftPath: 'a.acf',
          generation: 1,
        ),
      );
      await status(const ConnectionConnected());
      await status(const ConnectionSimUnreachable());
      await tester.pump(const Duration(milliseconds: 600));
      final fill = tester
          .widget<SnackBar>(find.byKey(const Key('lost-notice')))
          .backgroundColor!;
      expect(fill, theme.extension<StatusColors>()!.cautionBackground);
      final text = tester.widget<Text>(find.text(lostNotice)).style!.color!;
      final icon = tester.widget<Icon>(find.byIcon(Icons.warning)).color!;
      expect(_contrast(text, fill), greaterThan(4.5));
      expect(_contrast(icon, fill), greaterThan(4.5));
      await tester.pumpWidget(const SizedBox());
      // Outside the fake clock, which the stream closes would wait on.
      await tester.runAsync(() async {
        await notices.close();
        await connection.close();
        await sim.dispose();
      });
    });
  }
}
