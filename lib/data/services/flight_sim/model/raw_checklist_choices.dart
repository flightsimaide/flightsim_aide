import 'package:equatable/equatable.dart';

/// The `GET /v1/checklists` answer (Microsoft Flight Simulator only): the
/// checklists the person can pick from, and the loaded aircraft's title.
class RawChecklistChoices extends Equatable {
  /// Creates the answer.
  const RawChecklistChoices({
    required this.checklists,
    required this.title,
    this.folder = '',
    this.current = '',
    this.system = '',
  });

  /// The checklist names (`<name>` of `<name>_clist.txt`), sorted.
  final List<String> checklists;

  /// The loaded aircraft's title; empty when none is loaded.
  final String title;

  /// The folder the checklist files are in on the simulator's PC; empty when
  /// the companion does not say (before 0.5.0).
  final String folder;

  /// The listed name of the checklist in use, empty when none or not said.
  final String current;

  /// The listed name the simulator's own rules give for the aircraft; empty
  /// when none or not said (before 0.8.0).
  final String system;

  @override
  List<Object?> get props => [checklists, title, folder, current, system];
}
