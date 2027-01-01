import 'package:flightsim_aide/data/repositories/flight_sim/flight_sim_repository_local.dart';
import 'package:flightsim_aide/domain/models/aircraft/aircraft_identity.dart';
import 'package:flightsim_aide/domain/models/flight_sim/connection_status.dart';
import 'package:flightsim_aide/domain/models/flight_sim/discovered_sim.dart';
import 'package:flightsim_aide/domain/models/flight_sim/switch_offer.dart';
import 'package:flightsim_aide/ui/connection/cubit/connection_cubit.dart';
import 'package:flightsim_aide/ui/connection/cubit/connection_dialog_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/fakes/repositories/fake_settings_repository.dart';
import '../../../testing/fakes/services/manual_clock.dart';

// The questions about the connection: aircraft changed and switch computer.

const _cessna = AircraftIdentity(
  icao: 'C172',
  description: 'Cessna 172',
  aircraftPath: 'a.acf',
  checklistPath: 'clist.txt',
  generation: 1,
);

const _offer = SwitchOffer(
  from: DiscoveredSim(host: '192.168.1.10', name: 'WIN'),
  to: DiscoveredSim(host: '192.168.1.117', name: 'MAC'),
);
const _none = ConnectionDialogState(ConnectionDialogKind.none);

void main() {
  late FlightSimRepositoryLocal sim;
  late ConnectionCubit connection;
  late ConnectionDialogCubit cubit;

  /// Lets the streams deliver.
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  Future<void> status(ConnectionStatus s) async {
    sim.setStatus(s);
    await settle();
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
    cubit = ConnectionDialogCubit(connection: connection);
  });
  tearDown(() async {
    await cubit.close();
    await connection.close();
    await sim.dispose();
  });

  test('a lost connection asks nothing', () async {
    expect(cubit.state, _none);
    await connect();
    await status(const ConnectionNoNetwork());
    expect(cubit.state, _none);
  });

  group('aircraft changed', () {
    const boeing = AircraftIdentity(
      icao: 'B738',
      description: 'Boeing 737',
      aircraftPath: 'b.acf',
      checklistPath: 'b.txt',
      generation: 2,
    );
    const piper = AircraftIdentity(
      icao: 'PA28',
      description: 'Piper Archer',
      aircraftPath: 'p.acf',
      generation: 3,
    );

    Future<void> changeTo(AircraftIdentity aircraft) async {
      sim.setAircraft(aircraft);
      await settle();
    }

    Future<void> loadedCessna() async {
      await connect();
      connection.setLoadedAircraft(_cessna);
      await settle();
    }

    test('another aircraft opens the dialog, connected', () async {
      await loadedCessna();
      await changeTo(boeing);
      expect(
        cubit.state,
        const ConnectionDialogState(
          ConnectionDialogKind.aircraftChanged,
          live: boeing,
        ),
      );
    });

    test('Continue closes it for that aircraft only', () async {
      await loadedCessna();
      await changeTo(boeing);
      cubit.continueWithCurrentChecklist();
      expect(cubit.state, _none);
      await changeTo(piper);
      expect(cubit.state.kind, ConnectionDialogKind.aircraftChanged);
      expect(cubit.state.live, piper);
    });

    test('going back to the loaded aircraft forgets the Continue', () async {
      await loadedCessna();
      await changeTo(boeing);
      cubit.continueWithCurrentChecklist();
      await changeTo(_cessna);
      expect(cubit.state, _none);
      await changeTo(boeing);
      expect(cubit.state.kind, ConnectionDialogKind.aircraftChanged);
    });

    test('loading the new checklist closes it', () async {
      await loadedCessna();
      await changeTo(boeing);
      connection.setLoadedAircraft(boeing);
      await settle();
      expect(cubit.state, _none);
    });
  });

  group('switch computer question (task 0.16)', () {
    test('a lost connection with an offer asks', () async {
      await connect();
      await status(const ConnectionSimUnreachable());
      sim.setSwitchOffer(_offer);
      await settle();
      expect(
        cubit.state,
        const ConnectionDialogState(
          ConnectionDialogKind.switchComputer,
          offer: _offer,
        ),
      );
    });

    test('an offer while connected shows nothing', () async {
      await connect();
      sim.setSwitchOffer(_offer);
      await settle();
      expect(cubit.state, _none);
    });

    test('answering No closes the question', () async {
      await connect();
      await status(const ConnectionSimUnreachable());
      sim.setSwitchOffer(_offer);
      await settle();
      await connection.answerSwitch(accept: false);
      await settle();
      expect(cubit.state, _none);
      expect(sim.switchAnswers, [false]);
    });
  });
}
