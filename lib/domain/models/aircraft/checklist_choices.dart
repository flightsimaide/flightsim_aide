import 'package:equatable/equatable.dart';

/// The checklists the person can pick from for the loaded aircraft, when none
/// matched it (Microsoft Flight Simulator).
class ChecklistChoices extends Equatable {
  /// Creates the list.
  const ChecklistChoices({
    required this.names,
    required this.title,
    this.folder = '',
    this.current = '',
    this.system = '',
  });

  /// The checklist names, in the order to show them.
  final List<String> names;

  /// The loaded aircraft's title the pick will be saved for.
  final String title;

  /// Where the checklist files are on the simulator's PC; empty when not known.
  final String folder;

  /// The listed name of the checklist in use now; empty when none.
  final String current;

  /// The checklist the simulator's own rules give for the aircraft; empty when
  /// none. Picking it takes a person's earlier pick back.
  final String system;

  /// What can be picked: the list without the checklist in use.
  List<String> get selectable => [
    for (final name in names)
      if (name != current) name,
  ];

  @override
  List<Object?> get props => [names, title, folder, current, system];
}
