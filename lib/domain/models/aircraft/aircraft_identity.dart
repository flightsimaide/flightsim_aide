import 'package:equatable/equatable.dart';

import '../library/aircraft_category.dart';

/// Which aircraft the simulator has loaded, and what is known about its
/// checklist file. Built by the repository from the plugin's raw answer.
class AircraftIdentity extends Equatable {
  /// Creates an identity. The checklist fields are null when the aircraft has
  /// no checklist file.
  const AircraftIdentity({
    required this.icao,
    required this.description,
    required this.aircraftPath,
    this.checklistModified,
    this.checklistSize,
    this.checklistPath,
    this.generation,
    this.choiceNeeded = false,
    this.name = '',
    this.manufacturer = '',
    this.developer = '',
    this.categories = const {},
  });

  /// ICAO type code; may be empty.
  final String icao;

  /// Human-readable aircraft name.
  final String description;

  /// Path of the `.acf` as the simulator reports it. Opaque; it keys caches.
  final String aircraftPath;

  /// Last-write time of the checklist file, epoch milliseconds UTC.
  final int? checklistModified;

  /// Size of the checklist file in bytes.
  final int? checklistSize;

  /// Path of the checklist file the plugin used.
  final String? checklistPath;

  /// Counter that rises on every aircraft load (not on file edits).
  final int? generation;

  /// Microsoft Flight Simulator: no checklist matched this aircraft and the
  /// person can pick one from the checklists that exist.
  final bool choiceNeeded;

  /// The name in the aircraft's own file; may be empty.
  final String name;

  /// Who makes it; may be empty.
  final String manufacturer;

  /// Who made this model of it for the simulator; may be empty.
  final String developer;

  /// The categories the simulator puts it in; may be empty.
  final Set<AircraftCategory> categories;

  /// The developer and the aircraft's own name, such as `Hot Start
  /// Challenger 650`; the description stands in for a missing name.
  String get developerName => [
    developer,
    name.isEmpty ? description : name,
  ].where((part) => part.isNotEmpty).join(' ');

  @override
  List<Object?> get props => [
    icao,
    description,
    aircraftPath,
    checklistModified,
    checklistSize,
    checklistPath,
    generation,
    choiceNeeded,
    name,
    manufacturer,
    developer,
    categories,
  ];
}
