import 'package:equatable/equatable.dart';

import 'aircraft_category.dart';

/// Where an installed checklist came from (D-120). A file imported from the
/// device counts as [downloaded].
enum LibrarySource {
  /// Installed from the simulator.
  simulator,

  /// Downloaded or imported.
  downloaded,
}

/// One installed checklist.
class LibraryEntry extends Equatable {
  /// Creates an entry.
  const LibraryEntry({
    required this.id,
    required this.aircraft,
    required this.manufacturer,
    required this.category,
    required this.source,
    this.code = '',
    this.aircraftPath = '',
    this.checklistModified,
    this.checklistSize,
    this.favorite = false,
  });

  /// What identifies it in the library. A checklist from the simulator uses
  /// the aircraft's path, so an aircraft has one.
  final String id;

  /// The aircraft's name, without the manufacturer.
  final String aircraft;

  /// Who makes it; empty when unknown.
  final String manufacturer;

  /// The category it is listed under.
  final AircraftCategory category;

  /// Where it came from.
  final LibrarySource source;

  /// Short type codes people search by, such as `CL60`; may be empty.
  final String code;

  /// The simulator aircraft it belongs to; empty when it is bound to none.
  final String aircraftPath;

  /// The time of the simulator's file when it was installed.
  final int? checklistModified;

  /// The size of the simulator's file when it was installed.
  final int? checklistSize;

  /// Whether the user marked it as a favorite.
  final bool favorite;

  /// A copy listed and named as given. The [id] stays, so that ticks and the
  /// selection stay with it.
  LibraryEntry filed({
    required AircraftCategory category,
    required String manufacturer,
    required String aircraft,
  }) => LibraryEntry(
    id: id,
    aircraft: aircraft,
    manufacturer: manufacturer,
    category: category,
    source: source,
    code: code,
    aircraftPath: aircraftPath,
    checklistModified: checklistModified,
    checklistSize: checklistSize,
    favorite: favorite,
  );

  /// A copy made by [manufacturer].
  LibraryEntry withManufacturer(String manufacturer) => LibraryEntry(
    id: id,
    aircraft: aircraft,
    manufacturer: manufacturer,
    category: category,
    source: source,
    code: code,
    aircraftPath: aircraftPath,
    checklistModified: checklistModified,
    checklistSize: checklistSize,
    favorite: favorite,
  );

  /// A copy marked as a favorite or not.
  LibraryEntry withFavorite(bool favorite) => LibraryEntry(
    id: id,
    aircraft: aircraft,
    manufacturer: manufacturer,
    category: category,
    source: source,
    code: code,
    aircraftPath: aircraftPath,
    checklistModified: checklistModified,
    checklistSize: checklistSize,
    favorite: favorite,
  );

  /// Manufacturer and aircraft, as shown.
  String get title =>
      manufacturer.isEmpty ? aircraft : '$manufacturer $aircraft';

  @override
  List<Object?> get props => [
    id,
    aircraft,
    manufacturer,
    category,
    source,
    code,
    aircraftPath,
    checklistModified,
    checklistSize,
    favorite,
  ];
}
