import 'package:equatable/equatable.dart';

/// The `GET /v1/checklists` answer (Microsoft Flight Simulator only): the
/// checklists the person can pick from, and the loaded aircraft's title.
class RawChecklistChoices extends Equatable {
  /// Creates the answer.
  const RawChecklistChoices({required this.checklists, required this.title});

  /// The checklist names (`<name>` of `<name>_clist.txt`), sorted.
  final List<String> checklists;

  /// The loaded aircraft's title; empty when none is loaded.
  final String title;

  @override
  List<Object?> get props => [checklists, title];
}
