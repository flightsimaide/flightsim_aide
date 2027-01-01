import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/flight_sim/flight_sim_repository.dart';
import '../../../domain/models/flight_sim/connection_status.dart';

/// How long the app looks for the simulator at start before it asks.
const simOnlyDelay = Duration(seconds: 5);

/// Whether the user has to accept that this is for simulation only (D-120).
enum SimOnlyState {
  /// The app has just started and may still find the simulator.
  waiting,

  /// It did not, and the user has not accepted yet.
  asking,

  /// Nothing to ask in this run of the app.
  done,
}

/// Asks for the acknowledgment when the app starts and does not reach a
/// simulator. Once per run: a connection lost later asks nothing.
class SimOnlyCubit extends Cubit<SimOnlyState> {
  /// Creates the cubit following [flightSim]. A simulator with no aircraft
  /// loaded yet counts as reached.
  SimOnlyCubit({
    required FlightSimRepository flightSim,
    Duration delay = simOnlyDelay,
  }) : super(SimOnlyState.waiting) {
    if (flightSim.current is ConnectionConnected) {
      emit(SimOnlyState.done);
      return;
    }
    _timer = Timer(delay, () => emit(SimOnlyState.asking));
    _subscription = flightSim.connectionStatus.listen(_onStatus);
  }

  Timer? _timer;
  StreamSubscription<ConnectionStatus>? _subscription;

  void _onStatus(ConnectionStatus status) {
    if (status is ConnectionConnected) _finish();
  }

  /// The user ticked the box and went on.
  void accept() => _finish();

  void _finish() {
    _timer?.cancel();
    if (!isClosed) emit(SimOnlyState.done);
  }

  @override
  Future<void> close() async {
    _timer?.cancel();
    await _subscription?.cancel();
    return super.close();
  }
}
