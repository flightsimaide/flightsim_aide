import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/flight_sim/aao_repository.dart';
import '../../../utils/clock.dart';
import '../../../utils/result.dart';
import 'connection_cubit.dart';
import 'connection_state.dart';

/// What the AAO warning shows.
sealed class AaoWarningState extends Equatable {
  const AaoWarningState();

  @override
  List<Object?> get props => [];
}

/// Nothing to say: AAO runs, the simulator is not Microsoft Flight Simulator,
/// or the person has been asked about this aircraft.
final class AaoQuiet extends AaoWarningState {
  /// Creates the state.
  const AaoQuiet();
}

/// The simulator's PC is not running AAO: ask whether to start it.
final class AaoMissing extends AaoWarningState {
  /// Creates the state. [failed] is true after a start that did not work.
  const AaoMissing({this.failed = false});

  /// The last start did not work (the script is missing, or the simulator did
  /// not answer).
  final bool failed;

  @override
  List<Object?> get props => [failed];
}

/// The start was sent; Windows is asking on the simulator's PC.
final class AaoStarting extends AaoWarningState {
  /// Creates the state.
  const AaoStarting();
}

/// Tells the person, once per session, that AAO is not running. The app does
/// not need AAO; the Stream Deck keys do. The setting `aaoWarning` turns it off. A session starts when the app does and again each time the
/// simulator loads a different aircraft (a different `aircraftPath`); loading
/// the same aircraft again is not a new session. The plugin only answers when
/// asked, so the app decides when to ask.
///
/// AAO can start a minute after the simulator (it waits for the person to
/// approve Windows' administrator question), so while the warning is up the
/// cubit asks again every [recheckEvery] and closes the warning once AAO runs.
class AaoWarningCubit extends Cubit<AaoWarningState> {
  /// Creates the cubit and follows [connection].
  AaoWarningCubit({
    required ConnectionCubit connection,
    required this._repository,
    this._clock = const SystemClock(),
    this._enabled = _always,
  }) : super(const AaoQuiet()) {
    _subscription = connection.stream.listen(_onConnection);
    _onConnection(connection.state);
  }

  /// How often the warning looks again while it is up.
  static const recheckEvery = Duration(seconds: 3);

  /// The aircraft path before any flight is loaded (`plugin/PROTOCOL.md`
  /// section 11). AAO is usually still starting then, so it is not asked about.
  static const noAircraftPath = 'msfs/none';

  final AaoRepository _repository;
  final Clock _clock;

  /// Whether the person wants the warning (a setting); asked at each check.
  final bool Function() _enabled;
  static bool _always() => true;
  Timer? _recheck;
  bool _checking = false;
  late final StreamSubscription<ConnectionViewState> _subscription;
  String? _askedPath;

  /// The aircraft path the plugin reports, when a simulator is connected.
  static String? _path(ConnectionViewState state) => switch (state) {
    LinkConnected(:final aircraft) => aircraft.aircraftPath,
    LinkNoChecklist(:final aircraft) => aircraft.aircraftPath,
    LinkAircraftChanged(:final live) => live.aircraftPath,
    _ => null,
  };

  Future<void> _onConnection(ConnectionViewState state) async {
    final path = _path(state);
    if (path == null || path == noAircraftPath || path == _askedPath) return;
    // Off: not asked, and not counted as asked, so turning it on asks the
    // next time the aircraft is reported.
    if (!_enabled()) return;
    _askedPath = path;
    final result = await _repository.isRunning();
    if (isClosed) return;
    // An error is no warning: the plugin of another simulator has no AAO.
    if (result case Ok(value: false)) emit(const AaoMissing());
  }

  @override
  void onChange(Change<AaoWarningState> change) {
    super.onChange(change);
    if (change.nextState is AaoMissing) {
      _recheck ??= _clock.periodic(recheckEvery, (_) => _look());
    } else {
      _recheck?.cancel();
      _recheck = null;
    }
  }

  /// One more look while the warning is up: AAO running closes it.
  Future<void> _look() async {
    if (_checking || state is! AaoMissing) return;
    _checking = true;
    final result = await _repository.isRunning();
    _checking = false;
    if (isClosed || state is! AaoMissing) return;
    if (result case Ok(value: true)) emit(const AaoQuiet());
  }

  /// "Start AAO": asks the simulator's PC to run the start script.
  Future<void> start() async {
    if (state is! AaoMissing) return;
    emit(const AaoStarting());
    final result = await _repository.start();
    if (isClosed) return;
    emit(
      result is Ok<void> ? const AaoQuiet() : const AaoMissing(failed: true),
    );
  }

  /// "Not now": no more questions until the next aircraft.
  void dismiss() => emit(const AaoQuiet());

  @override
  Future<void> close() async {
    _recheck?.cancel();
    await _subscription.cancel();
    return super.close();
  }
}
