import 'package:equatable/equatable.dart';

/// The `GET /v1/aircraft` answer, as sent. Nothing is computed here.
class RawAircraftInfo extends Equatable {
  /// Creates an aircraft answer.
  const RawAircraftInfo({
    required this.protocolVersion,
    required this.generation,
    required this.icao,
    required this.description,
    required this.aircraftPath,
    this.checklistPath,
    this.checklistModified,
    this.checklistSize,
    this.choiceNeeded = false,
    this.name = '',
    this.manufacturer = '',
    this.developer = '',
    this.categories = const [],
  });

  /// The protocol version the plugin speaks.
  final int protocolVersion;

  /// Counter that rises on every aircraft load.
  final int generation;

  /// ICAO code; may be empty.
  final String icao;

  /// Human-readable aircraft name.
  final String description;

  /// Path of the `.acf`.
  final String aircraftPath;

  /// Path of the checklist file, when one exists.
  final String? checklistPath;

  /// Last-write time of the checklist file in epoch milliseconds.
  final int? checklistModified;

  /// Size of the checklist file in bytes.
  final int? checklistSize;

  /// Microsoft Flight Simulator only: no checklist matched the loaded aircraft
  /// and the person can pick one (`choiceNeeded` in section 11 of the protocol).
  final bool choiceNeeded;

  /// The name in the aircraft's file (X-Plane); may be empty.
  final String name;

  /// Who makes it, from the same file; may be empty.
  final String manufacturer;

  /// Who made this model of it (X-Plane); may be empty.
  final String developer;

  /// The category words of section 4; unknown ones are kept as sent.
  final List<String> categories;

  @override
  List<Object?> get props => [
    protocolVersion,
    generation,
    icao,
    description,
    aircraftPath,
    checklistPath,
    checklistModified,
    checklistSize,
    choiceNeeded,
    name,
    manufacturer,
    developer,
    categories,
  ];
}
