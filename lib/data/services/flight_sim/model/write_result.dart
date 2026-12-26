import 'package:equatable/equatable.dart';

/// How a command is run: at once, or held (`begin` then `end`).
enum CommandPhase {
  /// Run it once.
  once,

  /// Start it and keep it running, like holding a button down.
  begin,

  /// Finish a command that was begun.
  end,
}

/// What came of a `set` or a `command` (`plugin/PROTOCOL.md` section 12).
sealed class WriteResult extends Equatable {
  const WriteResult();

  /// Whether the plugin ran it.
  bool get isDone => this is WriteDone;

  @override
  List<Object?> get props => const [];
}

/// The plugin ran it.
class WriteDone extends WriteResult {
  /// Creates the result.
  const WriteDone();
}

/// The plugin, or the link, refused it. [code] is one of the plugin's error
/// codes (`forbidden`, `unknown_name`, `unsupported`, `bad_request`, `limit`),
/// or `not_connected` or `timeout` from the app's side.
class WriteRefused extends WriteResult {
  /// Creates the result.
  const WriteRefused(this.code);

  /// Why.
  final String code;

  @override
  List<Object?> get props => [code];
}
