import 'package:flightsim_aide/data/repositories/flight_sim/flight_sim_repository_local.dart';
import 'package:flightsim_aide/domain/models/aircraft/aircraft_identity.dart';
import 'package:flightsim_aide/domain/models/flight_sim/connection_status.dart';
import 'package:flightsim_aide/ui/connection/cubit/connection_cubit.dart';
import 'package:flightsim_aide/ui/connection/cubit/connection_notice_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/fakes/repositories/fake_settings_repository.dart';
import '../../../testing/fakes/services/manual_clock.dart';

const _cessna = AircraftIdentity(
  icao: 'C172',
  description: 'Cessna 172',
  aircraftPath: 'a.acf',
  checklistPath: 'clist.txt',
  generation: 1,
);

void main() {
  late FlightSimRepositoryLocal sim;
  late ConnectionCubit connection;
  late ConnectionNoticeCubit cubit;

  Future<void> status(ConnectionStatus s) async {
    sim.setStatus(s);
    await Future<void>.delayed(Duration.zero);
  }

  Future<void> connect() async {
    sim.setAircraft(_cessna);
    await status(const ConnectionConnected());
  }

  setUp(() {
    sim = FlightSimRepositoryLocal();
    connection = ConnectionCubit(
      flightSim: sim,
      settings: FakeSettingsRepository(),
      clock: ManualClock(),
    );
    cubit = ConnectionNoticeCubit(connection: connection);
  });
  tearDown(() async {
    await cubit.close();
    await connection.close();
    await sim.dispose();
  });

  test('never connected is not a loss', () async {
    await status(const ConnectionNoNetwork());
    expect(cubit.state, const ConnectionNoticeState());
  });

  test('losing an established connection is', () async {
    await connect();
    await status(const ConnectionSimUnreachable());
    expect(cubit.state, const ConnectionNoticeState(lost: true));
  });

  test('connecting again clears it', () async {
    await connect();
    await status(const ConnectionSimUnreachable());
    await connect();
    expect(cubit.state, const ConnectionNoticeState());
  });
}
