import 'package:equatable/equatable.dart';

import '../../models/aircraft/aircraft_identity.dart';
import '../../models/library/aircraft_category.dart';
import '../../models/library/library_entry.dart';
import '../../models/library/manufacturer_lists.dart';
import 'guess_aircraft.dart';

/// An aircraft that can be installed from the simulator, with what it would be
/// stored as.
class InstallCandidate extends Equatable {
  /// Creates a candidate.
  const InstallCandidate({
    required this.aircraft,
    this.category,
    this.manufacturer = '',
    this.name = '',
    this.update = false,
  });

  /// The simulator's aircraft.
  final AircraftIdentity aircraft;

  /// Null until one is chosen.
  final AircraftCategory? category;

  /// Empty until one is chosen.
  final String manufacturer;

  /// The name without the manufacturer.
  final String name;

  /// Installed already, and the simulator's file differs.
  final bool update;

  /// What identifies it.
  String get path => aircraft.aircraftPath;

  /// Whether it can be installed as it is. An update keeps what it had.
  bool get isComplete =>
      update ||
      (category != null && manufacturer.isNotEmpty && name.isNotEmpty);

  /// A copy filed as given.
  InstallCandidate filed({
    required AircraftCategory category,
    required String manufacturer,
    required String name,
  }) => InstallCandidate(
    aircraft: aircraft,
    category: category,
    manufacturer: manufacturer,
    name: name,
    update: update,
  );

  @override
  List<Object?> get props => [aircraft, category, manufacturer, name, update];
}

/// The aircraft of [catalog] worth installing: one that is [installed] with the
/// same file is left out. Sorted by developer and name.
List<InstallCandidate> installCandidates(
  List<AircraftIdentity> catalog,
  List<LibraryEntry> installed, [
  ManufacturerLists lists = const ManufacturerLists(),
]) {
  final byPath = {for (final e in installed) e.aircraftPath: e};
  final result = <InstallCandidate>[];
  for (final aircraft in catalog) {
    final entry = byPath[aircraft.aircraftPath];
    if (entry == null) {
      final guess = guessAircraft(aircraft, lists);
      result.add(
        InstallCandidate(
          aircraft: aircraft,
          category: guess.category,
          manufacturer: guess.manufacturer,
          name: guess.name,
        ),
      );
    } else if (entry.checklistModified != aircraft.checklistModified ||
        entry.checklistSize != aircraft.checklistSize) {
      result.add(
        InstallCandidate(
          aircraft: aircraft,
          category: entry.category,
          manufacturer: entry.manufacturer,
          name: entry.aircraft,
          update: true,
        ),
      );
    }
  }
  String key(InstallCandidate c) => c.aircraft.developerName.toLowerCase();
  return result..sort((a, b) => key(a).compareTo(key(b)));
}
