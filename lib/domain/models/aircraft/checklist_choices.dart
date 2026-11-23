import 'package:equatable/equatable.dart';

/// The checklists the person can pick from for the loaded aircraft, when none
/// matched it (Microsoft Flight Simulator).
class ChecklistChoices extends Equatable {
  /// Creates the list.
  const ChecklistChoices({required this.names, required this.title});

  /// The checklist names, in the order to show them.
  final List<String> names;

  /// The loaded aircraft's title the pick will be saved for.
  final String title;

  @override
  List<Object?> get props => [names, title];
}
