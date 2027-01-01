import 'package:equatable/equatable.dart';

/// What a command does while it runs: `once` presses and releases it, `begin`
/// and `end` hold it (`plugin/PROTOCOL.md` section 12).
enum ActionPhase {
  /// Presses and releases the command.
  once,

  /// Starts holding the command.
  begin,

  /// Lets go of a held command.
  end,
}

/// One thing the first officer does for a checklist item: write a number to a
/// dataref, or run a command (`GRAMMAR.md` section 5e, D-108).
///
/// The parser does not judge the name; whether the sim lets it be written is
/// the plugin's answer when the action runs (D-107).
class FirstOfficerAction extends Equatable {
  /// Writes [value] to the dataref [name] (or one element, `name[3]`).
  const FirstOfficerAction.set(this.name, double this.value) : phase = null;

  /// Runs the command [name] in [phase].
  const FirstOfficerAction.command(
    this.name, [
    ActionPhase this.phase = ActionPhase.once,
  ]) : value = null;

  /// The dataref or command name, as it goes on the wire.
  final String name;

  /// The number to write; null for a command.
  final double? value;

  /// The phase of a command; null for a set.
  final ActionPhase? phase;

  /// Whether this action runs a command rather than writing a dataref.
  bool get isCommand => phase != null;

  @override
  List<Object?> get props => [name, value, phase];
}
