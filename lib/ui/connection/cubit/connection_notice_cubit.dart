import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'connection_cubit.dart';
import 'connection_state.dart';

/// Whether a connection that was up is now gone.
class ConnectionNoticeState extends Equatable {
  /// Creates the state.
  const ConnectionNoticeState({this.lost = false});

  /// Connected before, and not now: the status icon flashes.
  final bool lost;

  @override
  List<Object?> get props => [lost];
}

/// Whether [state] is one of the connected states.
bool isLinkConnected(ConnectionViewState state) =>
    state is LinkConnected ||
    state is LinkNoChecklist ||
    state is LinkAircraftChanged;

/// Follows the connection and says when an established one is lost.
class ConnectionNoticeCubit extends Cubit<ConnectionNoticeState> {
  /// Creates the cubit over [connection].
  ConnectionNoticeCubit({required ConnectionCubit connection})
    : super(const ConnectionNoticeState()) {
    _wasConnected = isLinkConnected(connection.state);
    _subscription = connection.stream.listen(_onConnection);
  }

  late final StreamSubscription<ConnectionViewState> _subscription;
  bool _wasConnected = false;

  void _onConnection(ConnectionViewState link) {
    if (isClosed) return;
    if (isLinkConnected(link)) {
      _wasConnected = true;
      emit(const ConnectionNoticeState());
    } else if (link is! LinkConnecting && _wasConnected) {
      // Waiting for an aircraft to load is not a loss by itself (the sim
      // answers); after a loss it leaves the state as it is.
      emit(const ConnectionNoticeState(lost: true));
    }
  }

  @override
  Future<void> close() async {
    await _subscription.cancel();
    return super.close();
  }
}
