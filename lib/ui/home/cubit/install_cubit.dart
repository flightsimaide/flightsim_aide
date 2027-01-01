import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/flight_sim/flight_sim_repository.dart';
import '../../../data/repositories/library/checklist_library_repository.dart';
import '../../../domain/models/aircraft/aircraft_identity.dart';
import '../../../domain/models/flight_sim/connection_status.dart';
import '../../../domain/models/flight_sim/simulator.dart';
import '../../../domain/models/library/aircraft_category.dart';
import '../../../domain/models/library/checklist_download.dart';
import '../../../domain/models/library/imported_checklist.dart';
import '../../../domain/models/library/library_entry.dart';
import '../../../domain/models/library/manufacturer_lists.dart';
import '../../../domain/use_cases/library/guess_aircraft.dart';
import '../../../domain/use_cases/library/imported_candidate.dart';
import '../../../domain/use_cases/library/install_candidates.dart';
import '../../../utils/app_exception.dart';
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
      ..add(_flightSim.connectionStatus.listen((_) => _onSim()))
      ..add(_library.changes.listen((_) => _loadLists()));
    unawaited(_loadLists());
    _onSim();
  }

  var _lists = const ManufacturerLists();

  Future<void> _loadLists() async {
    final read = (await _library.manufacturers()).valueOrNull;
    if (read == null || isClosed) return;
    _lists = read;
    emit(state);
  }

  /// Every state chooses from the manufacturers as they are now.
  @override
  void emit(InstallState state) => super.emit(state.withLists(_lists));

  final ChecklistLibraryRepository _library;
  final FlightSimRepository _flightSim;
  final void Function(LibraryEntry) _onInstalled;
  final bool Function(AircraftIdentity) _mayAsk;
  final _subscriptions = <StreamSubscription<Object?>>[];
  final _asked = <String>{};
  // Rises on every new list and on cancel, so a late answer is dropped.
  var _listing = 0;

  AircraftIdentity? get _live => _flightSim.current is ConnectionConnected
      ? _flightSim.currentAircraft
      : null;

  Future<void> _onSim() async {
    if (isClosed) return;
    final live = _live;
    final pending = state.aircraft;
    if (pending != null &&
        !state.fromList &&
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
    final guess = guessAircraft(aircraft, _lists);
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

  /// Lists the simulator's aircraft with a checklist, to tick what to install.
  /// Microsoft Flight Simulator cannot list them: there it is the loaded one.
  Future<void> chooseFromSimulator() async {
    if (_flightSim.currentTarget?.simulator == Simulator.msfs) {
      start();
      return;
    }
    final listing = ++_listing;
    emit(const InstallState(step: InstallStep.loading, fromList: true));
    final listed = await _library.simulatorAircraft();
    final entries = await _library.entries();
    await _loadLists();
    if (isClosed || listing != _listing) return;
    final (catalog, installed) = (listed.valueOrNull, entries.valueOrNull);
    if (catalog == null || installed == null) {
      final error = switch ((listed, entries)) {
        (Error(:final error), _) || (_, Error(:final error)) => error.message,
        _ => '',
      };
      emit(
        InstallState(step: InstallStep.failed, fromList: true, error: error),
      );
      return;
    }
    emit(
      InstallState(
        step: InstallStep.pick,
        fromList: true,
        candidates: installCandidates(catalog, installed, _lists),
      ),
    );
  }

  /// Picks a file on the device and takes the checklists in it through the
  /// same steps.
  Future<void> chooseFile() =>
      _chooseFrom(_library.pickImport, fromPicker: true);

  /// As [chooseFile], with a file the in-app browser was asked to download.
  Future<void> chooseDownload(ChecklistDownload wanted) =>
      _chooseFrom(() => _library.download(wanted));

  /// Takes what [read] gives through the steps. When the user picks nothing,
  /// [before] stays as it was.
  Future<void> _chooseFrom(
    Future<Result<List<ImportedChecklist>>> Function() read, {
    bool fromPicker = false,
    InstallState before = const InstallState(),
  }) async {
    final listing = ++_listing;
    emit(const InstallState(step: InstallStep.loading, fromList: true));
    final picked = await read();
    await _loadLists();
    if (isClosed || listing != _listing) return;
    switch (picked) {
      case Error(error: SourceCancelled()):
        emit(before);
      case Error(:final error):
        emit(
          InstallState(
            step: InstallStep.failed,
            fromList: true,
            error: error.message,
          ),
        );
      case Ok(:final value):
        final candidates = [
          for (final f in value) importedCandidate(f, _lists),
        ];
        final state = InstallState(
          step: InstallStep.pick,
          fromList: true,
          candidates: candidates,
          fromPicker: fromPicker,
          files: {for (final f in value) f.fileName: f.text},
          picked: {if (candidates.length == 1) candidates.single.path},
        );
        emit(state);
        // With one file there is nothing to tick.
        if (candidates.length == 1) emit(_filing(candidates.single));
    }
  }

  /// Ticks or unticks the aircraft at [path].
  void toggle(String path) => emit(
    state.copyWith(
      picked: state.picked.contains(path)
          ? ({...state.picked}..remove(path))
          : {...state.picked, path},
    ),
  );

  /// Ticks every aircraft.
  void pickAll() =>
      emit(state.copyWith(picked: {for (final c in state.candidates) c.path}));

  /// Unticks every aircraft.
  void pickNone() => emit(state.copyWith(picked: const {}));

  /// Changes how the pick at [path] will be filed.
  void edit(String path) {
    final candidate = state.chosen.where((c) => c.path == path).firstOrNull;
    if (state.step == InstallStep.review && candidate != null) {
      emit(_filing(candidate, editing: path));
    }
  }

  /// The category, manufacturer and name steps for [candidate].
  InstallState _filing(InstallCandidate candidate, {String? editing}) =>
      InstallState(
        step: InstallStep.category,
        aircraft: candidate.aircraft,
        category: candidate.category,
        manufacturer: candidate.manufacturer.isEmpty
            ? null
            : candidate.manufacturer,
        guessed: candidate.manufacturer,
        name: candidate.name,
        fromList: true,
        candidates: state.candidates,
        picked: state.picked,
        editing: editing,
        files: state.files,
        fromPicker: state.fromPicker,
      );

  InstallState _review(List<InstallCandidate> candidates) => InstallState(
    step: InstallStep.review,
    fromList: true,
    candidates: candidates,
    picked: state.picked,
    files: state.files,
    fromPicker: state.fromPicker,
  );

  /// Goes to the step before, keeping what was answered.
  void back() {
    if (!state.canGoBack) return;
    switch (state.step) {
      case InstallStep.manufacturer:
        emit(state.copyWith(step: InstallStep.category));
      case InstallStep.name:
        emit(state.copyWith(step: InstallStep.manufacturer));
      case InstallStep.category when state.editing != null:
        emit(_review(state.candidates));
      // Before the ticks, or the one file that skipped them, came the picker.
      case InstallStep.pick:
      case InstallStep.category when state.candidates.length == 1:
        unawaited(
          _chooseFrom(_library.pickImport, fromPicker: true, before: state),
        );
      default:
        // From the review, or the first step of one pick, to the ticks.
        emit(
          InstallState(
            step: InstallStep.pick,
            fromList: true,
            candidates: state.candidates,
            picked: state.picked,
            files: state.files,
            fromPicker: state.fromPicker,
          ),
        );
    }
  }

  /// Drops the install; from a change started in the review, goes back to it.
  void cancel() {
    if (state.step == InstallStep.replace) {
      // Back to where a name can be changed.
      final chosen = state.chosen;
      emit(
        chosen.length > 1 ? _review(state.candidates) : _filing(chosen.single),
      );
      return;
    }
    if (state.editing != null) {
      emit(_review(state.candidates));
      return;
    }
    _listing++;
    emit(const InstallState());
  }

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
        await _named();
      case InstallStep.pick:
        final chosen = state.chosen;
        if (chosen.length > 1) {
          emit(_review(state.candidates));
        } else if (chosen.single.update) {
          await _installPicked(chosen);
        } else {
          emit(_filing(chosen.single));
        }
      case InstallStep.review:
        await _installPicked(state.chosen);
      case InstallStep.replace:
        await _installPicked(state.chosen, replace: true);
      default:
        break;
    }
  }

  Future<void> _named() async {
    final name = state.name.trim();
    final manufacturer = state.chosenManufacturer;
    final category = state.category!;
    if (!state.fromList) {
      await _install(
        _entry(
          state.aircraft!,
          name: name,
          manufacturer: manufacturer,
          category: category,
        ),
      );
      return;
    }
    final path = state.aircraft!.aircraftPath;
    final filed = [
      for (final c in state.candidates)
        c.path == path
            ? c.filed(
                category: category,
                manufacturer: manufacturer,
                name: name,
              )
            : c,
    ];
    if (state.editing != null) {
      emit(_review(filed));
    } else {
      await _installPicked(filed.where((c) => c.path == path).toList());
    }
  }

  /// Installs [picks] one after the other; those that work stay installed.
  Future<void> _installPicked(
    List<InstallCandidate> picks, {
    bool replace = false,
  }) async {
    final from = state;
    final files = from.files;
    // By title, what an imported file would overwrite.
    final installed = <String, LibraryEntry>{};
    final ids = <String>{};
    if (from.fromFile) {
      final entries = await _library.entries();
      if (isClosed) return;
      for (final e in entries.valueOrNull ?? const <LibraryEntry>[]) {
        installed[e.title.toLowerCase()] = e;
        ids.add(e.id);
      }
    }
    LibraryEntry? existing(InstallCandidate c) =>
        installed[_title(c).toLowerCase()];
    final clashes = [
      for (final pick in picks)
        if (existing(pick) != null) _title(pick),
    ];
    if (!replace && clashes.isNotEmpty) {
      emit(
        InstallState(
          step: InstallStep.replace,
          fromList: true,
          // The picks as they are filed now, so that Cancel keeps it.
          candidates: [
            for (final c in from.candidates)
              picks.where((p) => p.path == c.path).firstOrNull ?? c,
          ],
          picked: {for (final p in picks) p.path},
          files: files,
          clashes: clashes,
          fromPicker: from.fromPicker,
        ),
      );
      return;
    }
    emit(const InstallState(step: InstallStep.saving, fromList: true));
    final done = <LibraryEntry>[];
    final failed = <String>[];
    for (final pick in picks) {
      final text = files[pick.path];
      final result = text == null
          ? await _library.installListed(
              _entry(
                pick.aircraft,
                name: pick.name,
                manufacturer: pick.manufacturer,
                category: pick.category!,
              ),
            )
          : await _library.installImported(
              _imported(pick, taken: ids, replacing: existing(pick)),
              text,
            );
      if (isClosed) return;
      switch (result) {
        case Ok(:final value):
          done.add(value);
        case Error(:final error):
          failed.add('${pick.aircraft.developerName}: ${error.message}');
      }
    }
    emit(
      failed.isEmpty
          ? const InstallState()
          : InstallState(
              step: InstallStep.failed,
              fromList: true,
              error: failed.join('\n'),
            ),
    );
    // One is opened; of several, only the aircraft being flown.
    final loaded = _live?.aircraftPath;
    final open = done.length == 1
        ? done.single
        : done.where((e) => e.aircraftPath == loaded).firstOrNull;
    if (open != null) _onInstalled(open);
  }

  String _title(InstallCandidate c) =>
      c.manufacturer.isEmpty ? c.name : '${c.manufacturer} ${c.name}';

  /// [id], or with a number added when a renamed entry still has it.
  String _freeId(String id, Set<String> taken) {
    var free = id;
    for (var n = 2; taken.contains(free); n++) {
      free = '$id#$n';
    }
    return free;
  }

  /// The entry for an imported file. One that replaces another keeps what ties
  /// it to its simulator aircraft.
  LibraryEntry _imported(
    InstallCandidate c, {
    required Set<String> taken,
    LibraryEntry? replacing,
  }) => LibraryEntry(
    id: replacing?.id ?? _freeId('file:${_title(c).toLowerCase()}', taken),
    aircraft: c.name,
    manufacturer: c.manufacturer,
    category: c.category!,
    source: LibrarySource.downloaded,
    code: replacing?.code ?? '',
    aircraftPath: replacing?.aircraftPath ?? '',
  );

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
