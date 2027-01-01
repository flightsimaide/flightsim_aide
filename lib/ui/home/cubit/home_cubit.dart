import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/checklist/checklist_progress_repository.dart';
import '../../../data/repositories/checklist/checklist_repository.dart';
import '../../../data/repositories/flight_sim/flight_sim_repository.dart';
import '../../../data/repositories/library/checklist_library_repository.dart';
import '../../../domain/models/aircraft/aircraft_identity.dart';
import '../../../domain/models/checklist/attach_outcome.dart';
import '../../../domain/models/checklist/checklist_document.dart';
import '../../../domain/models/flight_sim/connection_status.dart';
import '../../../domain/models/library/library_entry.dart';
import '../../../utils/app_exception.dart';
import '../../../utils/result.dart';
import 'home_state.dart';

/// Opens a checklist and ties the saved progress to it.
///
/// With a library (D-120) only installed checklists open: nothing is taken
/// from the simulator without an install. Without one (the file and sample
/// sources) the source's file is loaded.
class HomeCubit extends Cubit<HomeState> {
  /// Creates the cubit over the given repositories.
  HomeCubit({
    required this._checklistRepository,
    required this._progressRepository,
    FlightSimRepository? flightSim,
    this._library,
    this._onInstallNeeded,
  }) : _flightSim = flightSim,
       super(const HomeInitial()) {
    final sim = flightSim;
    if (sim != null) {
      _subscriptions
        ..add(sim.connectionStatus.listen(_onStatus))
        ..add(sim.liveAircraft.listen(_onAircraft));
    }
    if (_library == null) {
      _maybeAutoLoad();
    } else {
      unawaited(_restore());
    }
  }

  final ChecklistRepository _checklistRepository;
  final ChecklistProgressRepository _progressRepository;
  final FlightSimRepository? _flightSim;
  final ChecklistLibraryRepository? _library;
  final void Function()? _onInstallNeeded;
  bool _restoring = false;
  bool _opening = false;
  String? _openId;

  /// The id of the installed checklist that is open, if one is.
  String? get openId => _openId;
  final _subscriptions = <StreamSubscription<Object?>>[];
  bool _autoLoaded = false;
  bool _lost = false;
  bool _paused = false;
  HomeState? _deferred;

  void _onStatus(ConnectionStatus status) {
    switch (status) {
      case ConnectionNoNetwork() || ConnectionSimUnreachable():
        _lost = true;
      case ConnectionConnected():
        if (_lost) {
          _lost = false;
          unawaited(_reconnect());
        }
      default:
        break;
    }
    _maybeAutoLoad();
  }

  void _onAircraft(AircraftIdentity? live) {
    _maybeAutoLoad();
    unawaited(_maybeRefresh(live));
  }

  /// The same aircraft's checklist file changed on disk (seen after Reload):
  /// load it again in place. The marks stay (same aircraft, so attach is a
  /// no-op) and, with no loading state in between, the list is not reopened.
  Future<void> _maybeRefresh(AircraftIdentity? live) async {
    // An installed checklist changes only when the user updates it.
    if (_library != null) return;
    final current = state;
    final loaded = current is HomeLoaded ? current.aircraft : null;
    if (current is! HomeLoaded || loaded == null || live == null) return;
    if (live.aircraftPath != loaded.aircraftPath) return;
    if (live.checklistModified == loaded.checklistModified &&
        live.checklistSize == loaded.checklistSize) {
      return;
    }
    final result = await _checklistRepository.load();
    if (isClosed || result is! Ok<ChecklistDocument>) return;
    if (state != current) return;
    await _progressRepository.attach(result.value, aircraft: live);
    if (isClosed) return;
    emit(HomeLoaded(result.value, aircraft: live));
  }

  /// The connection is back: with the same aircraft the reconnect rule decides
  /// whether to keep the marks (D-35); another aircraft is left to the
  /// notice and Switch (D-32).
  Future<void> _reconnect() async {
    final sim = _flightSim;
    final current = state;
    if (sim == null || current is! HomeLoaded) return;
    final live = sim.currentAircraft;
    final loaded = current.aircraft;
    if (live == null || loaded == null) return;
    if (live.aircraftPath != loaded.aircraftPath) return;
    final outcome = await _progressRepository.reconnected(runId: sim.runId);
    if (isClosed) return;
    if (outcome is! AttachNeedsPrompt) return;
    _emitOrDefer(HomeReconnectPrompt(current.document, aircraft: loaded));
  }

  /// The app went to the background.
  void appPaused() {
    _paused = true;
  }

  /// The app is back; a prompt that came up meanwhile is shown now.
  void appResumed() {
    _paused = false;
    final deferred = _deferred;
    _deferred = null;
    if (deferred != null && !isClosed) emit(deferred);
  }

  void _emitOrDefer(HomeState next) {
    if (_paused) {
      _deferred = next;
    } else {
      emit(next);
    }
  }

  /// Loads the first aircraft's checklist once, when the simulator is
  /// connected and has an aircraft with a checklist. Later aircraft changes
  /// go through the notice and Switch (D-32).
  void _maybeAutoLoad() {
    final sim = _flightSim;
    if (sim == null || _autoLoaded || isClosed) return;
    if (sim.current is! ConnectionConnected) return;
    if (_library != null) {
      if (!_restoring && !_opening) unawaited(_followSim());
      return;
    }
    if (sim.currentAircraft?.checklistPath == null) return;
    _autoLoaded = true;
    unawaited(load());
  }

  /// Opens the installed checklist of the simulator's aircraft, if there is
  /// one; the first time only, later changes go through the dialog (D-32).
  Future<void> _followSim() async {
    final live = _flightSim?.currentAircraft;
    if (live == null || live.checklistPath == null) return;
    _opening = true;
    final entry = await _installedFor(live);
    _opening = false;
    if (isClosed || _autoLoaded || entry == null) return;
    _autoLoaded = true;
    await openEntry(entry);
  }

  Future<LibraryEntry?> _installedFor(AircraftIdentity aircraft) async {
    final entries = await _library?.entries();
    return entries?.valueOrNull
        ?.where((e) => e.aircraftPath == aircraft.aircraftPath)
        .firstOrNull;
  }

  /// Opens what was open last, so it is there without a simulator.
  Future<void> _restore() async {
    _restoring = true;
    final id = await _library!.selectedId();
    final entries = await _library.entries();
    final entry = entries.valueOrNull?.where((e) => e.id == id).firstOrNull;
    if (entry != null && !isClosed) await openEntry(entry);
    _restoring = false;
    if (!isClosed) _maybeAutoLoad();
  }

  /// [entry] was renamed or moved: when it is the one open, it is opened again
  /// under its new title. Its ticks stay.
  Future<void> refiled(LibraryEntry entry) async {
    if (_openId == entry.id &&
        _checklistRepository.current != null &&
        _checklistRepository.current!.sourceName != entry.title) {
      await openEntry(entry);
    }
  }

  /// Opens the installed [entry] and remembers it as the selected one.
  Future<void> openEntry(LibraryEntry entry) async {
    final library = _library;
    if (library == null || state is HomeLoading) return;
    final sim = _flightSim;
    final live = sim?.currentAircraft;
    final followsSim =
        sim?.current is ConnectionConnected &&
        live != null &&
        live.aircraftPath == entry.aircraftPath;
    final aircraft = AircraftIdentity(
      icao: followsSim ? live.icao : entry.code,
      description: entry.title,
      // One that belongs to no simulator aircraft keeps its own ticks.
      aircraftPath: entry.aircraftPath.isEmpty
          ? 'library:${entry.id}'
          : entry.aircraftPath,
      checklistPath: followsSim ? live.checklistPath : null,
      checklistModified: entry.checklistModified,
      checklistSize: entry.checklistSize,
      generation: followsSim ? live.generation : null,
    );
    emit(const HomeLoading());
    final text = await library.text(entry.id);
    if (isClosed) return;
    if (text case Error(:final error)) {
      emit(HomeFailure(error.message));
      return;
    }
    final result = await _checklistRepository.open(
      name: entry.title,
      text: (text as Ok<String>).value,
    );
    if (isClosed) return;
    switch (result) {
      case Ok(:final value):
        _openId = entry.id;
        await library.select(entry.id);
        final outcome = await _progressRepository.attach(
          value,
          aircraft: aircraft,
          runId: followsSim ? sim!.runId : null,
        );
        if (isClosed) return;
        if (outcome is AttachNeedsPrompt) {
          if (followsSim) {
            _emitOrDefer(HomePromptRestore(value, aircraft: aircraft));
            return;
          }
          // Reopening one's own installed checklist keeps its ticks.
          await _progressRepository.resolvePrompt(useSaved: true);
          if (isClosed) return;
        }
        emit(HomeLoaded(value, aircraft: aircraft, followsSim: followsSim));
      case Error(:final error):
        emit(HomeFailure(error.message));
    }
  }

  /// Asks the repository for a document; ignored while already loading.
  ///
  /// With a simulator, the aircraft and run id are read before the
  /// load. If the simulator has another aircraft when the load ends, the
  /// result is discarded and nothing is attached (D-32).
  Future<void> load() async {
    if (state is HomeLoading) return;
    if (_library != null) {
      final live = _flightSim?.currentAircraft;
      if (live == null || live.checklistPath == null) return;
      final entry = await _installedFor(live);
      if (isClosed) return;
      if (entry == null) {
        _onInstallNeeded?.call();
      } else {
        _autoLoaded = true;
        await openEntry(entry);
      }
      return;
    }
    final sim = _flightSim;
    final aircraft = sim?.currentAircraft;
    final runId = sim?.runId;
    emit(const HomeLoading());
    final result = await _checklistRepository.load();
    if (isClosed) return;
    switch (result) {
      case Ok(:final value):
        if (sim != null && !_sameAircraft(sim.currentAircraft, aircraft)) {
          emit(const HomeAircraftChanged());
          _autoLoaded = false;
          _maybeAutoLoad();
          return;
        }
        final outcome = await _progressRepository.attach(
          value,
          aircraft: aircraft,
          runId: runId,
        );
        if (isClosed) return;
        final next = switch (outcome) {
          AttachNeedsPrompt() => HomePromptRestore(value, aircraft: aircraft),
          _ => HomeLoaded(value, aircraft: aircraft),
        };
        if (next is HomePromptRestore) {
          _emitOrDefer(next);
        } else {
          emit(next);
        }
      case Error(error: SourceCancelled()):
        emit(const HomeInitial());
      case Error(:final error):
        emit(HomeFailure(error.message));
    }
  }

  /// Answers the restore prompt: use the saved marks or start clean.
  Future<void> answerPrompt({required bool useSaved}) async {
    final current = state;
    if (current is HomeReconnectPrompt) {
      await _progressRepository.resolvePrompt(useSaved: useSaved);
      if (isClosed) return;
      emit(HomeLoaded(current.document, aircraft: current.aircraft));
      return;
    }
    if (current is! HomePromptRestore) return;
    await _progressRepository.resolvePrompt(useSaved: useSaved);
    if (isClosed) return;
    emit(
      HomeLoaded(
        current.document,
        aircraft: current.aircraft,
        openLast: useSaved ? _progressRepository.lastViewed : null,
        openList: useSaved,
      ),
    );
  }

  static bool _sameAircraft(AircraftIdentity? a, AircraftIdentity? b) =>
      a?.aircraftPath == b?.aircraftPath && a?.generation == b?.generation;

  @override
  Future<void> close() async {
    for (final s in _subscriptions) {
      await s.cancel();
    }
    return super.close();
  }

  /// Goes back to nothing open, after the open checklist was removed.
  void closed() {
    _openId = null;
    _checklistRepository.close();
    _autoLoaded = false;
    emit(const HomeInitial());
  }

  /// Clears a failure so the banner goes away; no effect in other states.
  void dismissError() {
    if (state is HomeFailure) emit(const HomeInitial());
  }
}
