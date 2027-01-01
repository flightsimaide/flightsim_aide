import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../domain/models/aircraft/aircraft_identity.dart';
import '../../../domain/models/flight_sim/switch_offer.dart';
import 'connection_cubit.dart';
import 'connection_notice_cubit.dart';
import 'connection_state.dart';

/// Which question the connection flow wants answered. A lost connection asks
/// nothing: see the notices.
enum ConnectionDialogKind {
  /// None.
  none,

  /// X-Plane loaded a different aircraft than the checklist on screen.
  aircraftChanged,

  /// The connection to one computer is lost and another one answered: switch?
  switchComputer,
}

/// What [ConnectionDialogCubit] decided.
class ConnectionDialogState extends Equatable {
  /// Creates the state.
  const ConnectionDialogState(
    this.kind, {
    this.live,
    this.offer,
    this.autoOpen = false,
  });

  /// The dialog to show.
  final ConnectionDialogKind kind;

  /// For [ConnectionDialogKind.aircraftChanged]: the aircraft X-Plane has now.
  final AircraftIdentity? live;

  /// For [ConnectionDialogKind.switchComputer]: the question.
  final SwitchOffer? offer;

  /// For [ConnectionDialogKind.aircraftChanged]: the user chose this computer,
  /// so its checklist is opened without a question.
  final bool autoOpen;

  @override
  List<Object?> get props => [kind, live, offer, autoOpen];
}

/// Decides when a question about the connection is on screen:
///
/// * connected, but X-Plane has a different aircraft than the checklist on
///   screen: open its checklist or continue with the current one. Continue is
///   remembered for that aircraft; another aircraft, or a return to the loaded
///   one, asks again;
/// * the connection is lost and another computer answered: switch?
class ConnectionDialogCubit extends Cubit<ConnectionDialogState> {
  /// Creates the cubit over [connection].
  ConnectionDialogCubit({required this._connection})
    : super(const ConnectionDialogState(ConnectionDialogKind.none)) {
    _connected = isLinkConnected(_connection.state);
    _trackAircraft(_connection.state);
    _offer = _connection.currentSwitchOffer;
    _subscription = _connection.stream.listen(_onConnection);
    _offerSubscription = _connection.switchOffers.listen((offer) {
      _offer = offer;
      _recompute();
    });
    _recompute();
  }

  final ConnectionCubit _connection;
  late final StreamSubscription<ConnectionViewState> _subscription;
  late final StreamSubscription<SwitchOffer?> _offerSubscription;
  SwitchOffer? _offer;

  bool _connected = false;
  AircraftIdentity? _changedTo;
  String? _continuedWith;

  /// The user keeps the checklist on screen although X-Plane has [_changedTo].
  void continueWithCurrentChecklist() {
    _continuedWith = _changedTo?.aircraftPath;
    _recompute();
  }

  void _trackAircraft(ConnectionViewState state) {
    if (state is LinkAircraftChanged) {
      _changedTo = state.live;
    } else {
      _changedTo = null;
      _continuedWith = null;
    }
  }

  void _onConnection(ConnectionViewState state) {
    _connected = isLinkConnected(state);
    _trackAircraft(state);
    _recompute();
  }

  void _recompute() {
    if (isClosed) return;
    final ConnectionDialogState next;
    if (_changedTo != null && _changedTo!.aircraftPath != _continuedWith) {
      next = ConnectionDialogState(
        ConnectionDialogKind.aircraftChanged,
        live: _changedTo,
        autoOpen:
            _connection.takeOverNewChecklist &&
            _changedTo!.checklistPath != null,
      );
    } else if (!_connected && _offer != null) {
      // Another computer answered while this one is lost: ask before moving.
      next = ConnectionDialogState(
        ConnectionDialogKind.switchComputer,
        offer: _offer,
      );
    } else {
      next = const ConnectionDialogState(ConnectionDialogKind.none);
    }
    emit(next);
  }

  @override
  Future<void> close() async {
    await _subscription.cancel();
    await _offerSubscription.cancel();
    return super.close();
  }
}
