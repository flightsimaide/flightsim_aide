import 'package:flightsim_aide/data/repositories/flight_sim/flight_sim_repository_local.dart';
import 'package:flightsim_aide/domain/models/aircraft/aircraft_identity.dart';
import 'package:flightsim_aide/domain/models/flight_sim/connection_status.dart';
import 'package:flightsim_aide/domain/models/library/library_entry.dart';
import 'package:flightsim_aide/ui/home/cubit/install_cubit.dart';
import 'package:flightsim_aide/ui/home/cubit/install_state.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/fakes/repositories/fake_checklist_library_repository.dart';

AircraftIdentity _aircraft(String path, {bool checklist = true}) =>
    AircraftIdentity(
      icao: 'X',
      description: 'Some aircraft',
      aircraftPath: path,
      checklistPath: checklist ? 'clist.txt' : null,
    );

void main() {
  late FlightSimRepositoryLocal sim;
  late FakeChecklistLibraryRepository library;
  late List<LibraryEntry> installed;

  setUp(() {
    sim = FlightSimRepositoryLocal();
    library = FakeChecklistLibraryRepository();
    installed = [];
  });
  tearDown(() => sim.dispose());

  Future<InstallCubit> create({bool mayAsk = true}) async {
    final cubit = InstallCubit(
      library: library,
      flightSim: sim,
      onInstalled: installed.add,
      mayAsk: (_) => mayAsk,
    );
    addTearDown(cubit.close);
    await pumpEventQueue();
    return cubit;
  }

  Future<void> connect(String path, {bool checklist = true}) async {
    sim.setAircraft(_aircraft(path, checklist: checklist));
    sim.setStatus(const ConnectionConnected());
    await pumpEventQueue();
  }

  test('asks once per aircraft in a run', () async {
    final cubit = await create();
    await connect('a.acf');
    expect(cubit.state.step, InstallStep.ask);
    cubit.cancel();
    await connect('b.acf');
    cubit.cancel();
    await connect('a.acf');
    expect(cubit.state.step, InstallStep.none);
  });

  test('asks nothing without a checklist or when told not to', () async {
    final quiet = await create(mayAsk: false);
    await connect('a.acf');
    expect(quiet.state.step, InstallStep.none);
    final cubit = await create();
    await connect('b.acf', checklist: false);
    expect(cubit.state.step, InstallStep.none);
  });

  test('a change of aircraft drops the question', () async {
    final cubit = await create();
    await connect('a.acf');
    await connect('b.acf', checklist: false);
    expect(cubit.state.step, InstallStep.none);
  });

  test('each step needs an answer', () async {
    final cubit = await create();
    await connect('a.acf');
    cubit.accept();
    await cubit.next();
    expect(cubit.state.step, InstallStep.category, reason: 'none guessed');
    expect(cubit.state.canContinue, isFalse);
  });

  test('a manufacturer typed under Other is stored', () async {
    final cubit = await create();
    await connect('a.acf');
    cubit
      ..accept()
      ..setCategory(fakeKit.category);
    await cubit.next();
    cubit.setOtherManufacturer('  Homebuilt Co ');
    await cubit.next();
    await cubit.next();
    expect(cubit.state.step, InstallStep.none);
    expect(installed.single.manufacturer, 'Homebuilt Co');
    expect(library.installed, installed);
  });
}
