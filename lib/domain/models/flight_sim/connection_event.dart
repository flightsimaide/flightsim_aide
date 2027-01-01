import 'package:equatable/equatable.dart';

/// Why the link to the simulator's plugin was lost or could not be made.
enum ConnectionEventKind {
  /// The open stream got no frame (not even a heartbeat) for the stale limit.
  streamStale,

  /// The plugin (or the network) closed the stream.
  streamClosed,

  /// The stream's socket reported an error.
  streamError,

  /// No port answered the plugin's hello in time.
  probeFailed,

  /// A plugin answered, but the stream could not be opened.
  connectFailed,

  /// The app went to the background, so the link was closed on purpose.
  appPaused,

  /// The app came back and reconnects.
  appResumed,

  /// The app itself did not run for a while (a busy screen); not blamed on
  /// the stream.
  appBusy,

  /// The plugin only serves paired devices and this one is not paired.
  pairingNeeded,

  /// The first frame arrived again after the stream had been down.
  streamUp,
}

/// One entry of the connection log: something that cost the app its link to
/// the plugin, with what was known at that moment. Only for the Details
/// section; nothing decides on it.
class ConnectionEvent extends Equatable {
  /// Creates an entry. [repeats] counts the same event in a row, [at] being
  /// the latest of them.
  const ConnectionEvent({
    required this.at,
    required this.kind,
    required this.detail,
    this.repeats = 1,
  });

  /// When it happened (the last time, for a repeated entry).
  final DateTime at;

  /// What happened.
  final ConnectionEventKind kind;

  /// The facts, in one line: how long the stream had been open, how long it
  /// was silent, the longest gap and whether the app itself was busy.
  final String detail;

  /// How many times in a row this happened with the same detail.
  final int repeats;

  /// The same entry seen once more, at [time].
  ConnectionEvent repeated(DateTime time) => ConnectionEvent(
    at: time,
    kind: kind,
    detail: detail,
    repeats: repeats + 1,
  );

  @override
  List<Object?> get props => [at, kind, detail, repeats];
}
