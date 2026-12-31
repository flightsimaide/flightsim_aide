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

/// One installed checklist, as the home page lists it.
class LibraryEntry extends Equatable {
  /// Creates an entry.
  const LibraryEntry({
    required this.aircraft,
    required this.manufacturer,
    required this.categories,
    required this.source,
    this.code = '',
  });

  /// The aircraft's name, without the manufacturer.
  final String aircraft;

  /// Who makes it; empty when unknown.
  final String manufacturer;

  /// The categories it belongs to; never empty.
  final Set<AircraftCategory> categories;

  /// Where it came from.
  final LibrarySource source;

  /// Short type codes people search by, such as `CL650`; may be empty.
  final String code;

  @override
  List<Object?> get props => [aircraft, manufacturer, categories, source, code];
}
