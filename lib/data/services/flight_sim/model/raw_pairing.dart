import 'package:equatable/equatable.dart';

/// The `POST /v1/pair` answer (`PROTOCOL.md` section 14).
sealed class RawPairAnswer extends Equatable {
  const RawPairAnswer();

  @override
  List<Object?> get props => [];
}

/// The user of the sim has not answered; ask again with [requestId].
class RawPairPending extends RawPairAnswer {
  /// Creates the answer.
  const RawPairPending(this.requestId);

  /// What to poll with.
  final String requestId;

  @override
  List<Object?> get props => [requestId];
}

/// The user approved: the secret this device sends from now on.
class RawPairApproved extends RawPairAnswer {
  /// Creates the answer.
  const RawPairApproved({
    required this.token,
    required this.id,
    required this.name,
    required this.canWrite,
  });

  /// 32 hex characters; sent as `Authorization: Bearer <token>`.
  final String token;

  /// The short id the plugin shows for this device.
  final String id;

  /// The name the plugin kept for this device.
  final String name;

  /// Whether the user gave this device Read and modify (not only Read).
  final bool canWrite;

  @override
  List<Object?> get props => [token, id, name, canWrite];
}

/// The user said no.
class RawPairDenied extends RawPairAnswer {
  /// Creates the answer.
  const RawPairDenied();
}

/// Nobody answered in time, or the plugin no longer knows the request.
class RawPairExpired extends RawPairAnswer {
  /// Creates the answer.
  const RawPairExpired();
}

/// Other devices are already waiting for an answer.
class RawPairBusy extends RawPairAnswer {
  /// Creates the answer.
  const RawPairBusy();
}
