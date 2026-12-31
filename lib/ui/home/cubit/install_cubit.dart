import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/flight_sim/flight_sim_repository.dart';
import '../../../data/repositories/library/checklist_library_repository.dart';
import '../../../domain/models/aircraft/aircraft_identity.dart';
import '../../../domain/models/flight_sim/connection_status.dart';
import '../../../domain/models/flight_sim/simulator.dart';
import '../../../domain/models/library/aircraft_category.dart';
import '../../../domain/models/library/library_entry.dart';
import '../../../domain/use_cases/library/guess_aircraft.dart';
import '../../../utils/result.dart';
import 'install_state.dart';

/// Takes the user through installing the loaded aircraft's checklist, and asks
/// about one that is not installed yet, once per aircraft in a run of the app.
class InstallCubit extends Cubit<InstallState> {
  /// Creates the cubit. [mayAsk] says whether the question may come up by
  /// itself now; [onInstalled] gets every new entry.
  InstallCubit({
    required this._library,
    required this._flightSim,
    required this._onInstalled,
    bool Function(AircraftIdentity)? mayAsk,
  }) : _mayAsk = mayAsk ?? ((_) => true),
       super(const InstallState()) {
    _subscriptions
      ..add(_flightSim.liveAircraft.listen((_) => _onSim()))
      ..add(_flightSim.connectionStatus.listen((_) => _onSim()));
    _onSim();
  }

  final ChecklistLibraryRepository _library;
  final FlightSimRepository _flightSim;
  final void Function(LibraryEntry) _onInstalled;
  final bool Function(AircraftIdentity) _mayAsk;
  final _subscriptions = <StreamSubscription<Object?>>[];
  final _asked = <String>{};

  AircraftIdentity? get _live => _flightSim.current is ConnectionConnected
      ? _flightSim.currentAircraft
      : null;

  Future<void> _onSim() async {
    if (isClosed) return;
    final live = _live;
    final pending = state.aircraft;
    if (pending != null &&
        state.step != InstallStep.saving &&
        live?.aircraftPath != pending.aircraftPath) {
      // What was being asked about is gone.
      emit(const InstallState());
    }
    if (live == null || live.checklistPath == null) return;
    if (state.step != InstallStep.none || _asked.contains(live.aircraftPath)) {
      return;
    }
    if (!_mayAsk(live) || await _installed(live)) return;
    // Both may have changed while the library was read.
    if (isClosed || _live?.aircraftPath != live.aircraftPath) return;
    if (state.step != InstallStep.none || !_asked.add(live.aircraftPath)) {
      return;
    }
    final simulator = _flightSim.currentTarget?.simulator ?? Simulator.xplane;
    emit(
      InstallState(
        step: InstallStep.ask,
        aircraft: live,
        simulator: simulator.displayName,
      ),
    );
  }

  Future<bool> _installed(AircraftIdentity aircraft) async {
    final entries = await _library.entries();
    return entries.valueOrNull?.any(
          (e) => e.aircraftPath == aircraft.aircraftPath,
        ) ??
        // An unreadable library must not be offered as empty.
        true;
  }

  /// The user asked to install the loaded aircraft's checklist.
  void start() {
    final live = _live;
    if (isClosed || live == null || live.checklistPath == null) return;
    _asked.add(live.aircraftPath);
    _choose(live);
  }

  /// "Yes" to the question.
  void accept() {
    final aircraft = state.aircraft;
    if (state.step == InstallStep.ask && aircraft != null) _choose(aircraft);
  }

  void _choose(AircraftIdentity aircraft) {
    final guess = guessAircraft(aircraft);
    emit(
      InstallState(
        step: InstallStep.category,
        aircraft: aircraft,
        category: guess.category,
        manufacturer: guess.manufacturer.isEmpty ? null : guess.manufacturer,
        guessed: guess.manufacturer,
        name: guess.name,
      ),
    );
  }

  /// Drops the install.
  void cancel() => emit(const InstallState());

  /// Picks a category.
  void setCategory(AircraftCategory category) =>
      emit(state.copyWith(category: category));

  /// Picks a manufacturer; empty for "Other".
  void setManufacturer(String manufacturer) =>
      emit(state.copyWith(manufacturer: manufacturer));

  /// Types the manufacturer under "Other".
  void setOtherManufacturer(String text) =>
      emit(state.copyWith(manufacturer: '', otherManufacturer: text));

  /// Types the name.
  void setName(String name) => emit(state.copyWith(name: name));

  /// Goes to the next step, or installs after the last.
  Future<void> next() async {
    if (!state.canContinue) return;
    switch (state.step) {
      case InstallStep.category:
        emit(state.copyWith(step: InstallStep.manufacturer));
      case InstallStep.manufacturer:
        emit(state.copyWith(step: InstallStep.name));
      case InstallStep.name:
        await _install(
          _entry(
            state.aircraft!,
            name: state.name.trim(),
            manufacturer: state.chosenManufacturer,
            category: state.category!,
          ),
        );
      default:
        break;
    }
  }

  /// Replaces [entry] with the simulator's file as it is now.
  Future<void> update(LibraryEntry entry) async {
    final live = _live;
    if (live == null || live.aircraftPath != entry.aircraftPath) return;
    emit(InstallState(aircraft: live));
    await _install(
      _entry(
        live,
        name: entry.aircraft,
        manufacturer: entry.manufacturer,
        category: entry.category,
      ),
    );
  }

  LibraryEntry _entry(
    AircraftIdentity aircraft, {
    required String name,
    required String manufacturer,
    required AircraftCategory category,
  }) => LibraryEntry(
    id: aircraft.aircraftPath,
    aircraft: name,
    manufacturer: manufacturer,
    category: category,
    source: LibrarySource.simulator,
    code: aircraft.icao,
    aircraftPath: aircraft.aircraftPath,
    checklistModified: aircraft.checklistModified,
    checklistSize: aircraft.checklistSize,
  );

  Future<void> _install(LibraryEntry entry) async {
    emit(state.copyWith(step: InstallStep.saving));
    final result = await _library.install(entry);
    if (isClosed) return;
    switch (result) {
      case Ok(:final value):
        // The file may have come from an aircraft loaded in the meantime.
        if (_live?.aircraftPath != value.aircraftPath) {
          await _library.remove(value.id);
          if (!isClosed) {
            emit(
              state.copyWith(
                step: InstallStep.failed,
                error: 'The simulator changed aircraft. Nothing was installed.',
              ),
            );
          }
          return;
        }
        emit(const InstallState());
        _onInstalled(value);
      case Error(:final error):
        emit(state.copyWith(step: InstallStep.failed, error: error.message));
    }
  }

  @override
  Future<void> close() async {
    for (final s in _subscriptions) {
      await s.cancel();
    }
    return super.close();
  }
}
