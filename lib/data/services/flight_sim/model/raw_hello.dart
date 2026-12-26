import 'package:equatable/equatable.dart';

/// The `GET /v1/hello` answer, as sent.
class RawHello extends Equatable {
  /// Creates a handshake answer.
  const RawHello({
    required this.protocolVersion,
    required this.port,
    required this.streamPath,
    required this.runId,
    this.simKind,
    this.simVersion,
    this.os,
    this.pluginVersion,
    this.maxSubscriptions = defaultMaxSubscriptions,
    this.writes,
  });

  /// What a plugin that does not say gets: its limit before 0.12.0.
  static const defaultMaxSubscriptions = 128;

  /// The protocol version the plugin speaks.
  final int protocolVersion;

  /// The port that answered.
  final int port;

  /// Path of the WebSocket stream.
  final String streamPath;

  /// Picked by the plugin when X-Plane starts: the same for the whole run, so a
  /// different one on reconnect means X-Plane was restarted.
  final String runId;

  /// The simulator kind, for example `xplane`.
  final String? simKind;

  /// The simulator's version, informational.
  final String? simVersion;

  /// The OS of the computer the sim runs on (`windows`, `macos`, `linux`),
  /// absent from older plugins.
  final String? os;

  /// The plugin's own version, informational.
  final String? pluginVersion;

  /// How many subscriptions one stream connection may hold; the default when
  /// the plugin does not advertise it.
  final int maxSubscriptions;

  /// Whether the plugin lets clients write right now (`set`, `command`): true
  /// or false, or null when it cannot write at all or is older than 0.15.0.
  final bool? writes;

  @override
  List<Object?> get props => [
    protocolVersion,
    port,
    streamPath,
    runId,
    simKind,
    simVersion,
    os,
    pluginVersion,
    maxSubscriptions,
    writes,
  ];
}
