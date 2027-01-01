import 'package:equatable/equatable.dart';

import '../../models/aircraft/aircraft_identity.dart';
import '../../models/library/aircraft_category.dart';
import '../../models/library/manufacturer_lists.dart';

/// What the install steps start from; the user confirms or changes it.
class AircraftGuess extends Equatable {
  /// Creates a guess.
  const AircraftGuess({this.category, this.manufacturer = '', this.name = ''});

  /// Null when nothing points to one.
  final AircraftCategory? category;

  /// Empty when unknown.
  final String manufacturer;

  /// The aircraft's name without the manufacturer.
  final String name;

  @override
  List<Object?> get props => [category, manufacturer, name];
}

// An aircraft can have several flags; the one that says most comes first.
const _priority = [
  AircraftCategory.helicopter,
  AircraftCategory.glider,
  AircraftCategory.ultralight,
  AircraftCategory.military,
  AircraftCategory.airliner,
  AircraftCategory.experimental,
  AircraftCategory.generalAviation,
];

/// Guesses where [aircraft] belongs from what the simulator says about it.
/// This is the one place that guesses, so that a table of known aircraft can
/// be added here.
AircraftGuess guessAircraft(
  AircraftIdentity aircraft, [
  ManufacturerLists lists = const ManufacturerLists(),
]) {
  final category = _priority.where(aircraft.categories.contains).firstOrNull;
  var name = aircraft.name.isNotEmpty ? aircraft.name : aircraft.description;
  final manufacturer = aircraft.manufacturer.isNotEmpty
      ? _known(aircraft.manufacturer, category, lists)
      : _namedIn('$name ${aircraft.description}', category, lists);
  if (manufacturer.isNotEmpty &&
      name.toLowerCase().startsWith('${manufacturer.toLowerCase()} ')) {
    name = name.substring(manufacturer.length).trim();
  }
  return AircraftGuess(
    category: category,
    manufacturer: manufacturer,
    name: name.trim(),
  );
}

Iterable<String> _listed(AircraftCategory? category, ManufacturerLists lists) =>
    [if (category != null) ...lists.of(category), ...lists.all];

/// [text] spelt as the listed manufacturer it is, else as given.
String _known(
  String text,
  AircraftCategory? category,
  ManufacturerLists lists,
) {
  final wanted = text.trim().toLowerCase();
  for (final name in _listed(category, lists)) {
    final listed = name.toLowerCase();
    if (listed == wanted || listed.startsWith('$wanted ')) return name;
  }
  return text.trim();
}

/// The listed manufacturer that [text] names, or empty.
String _namedIn(
  String text,
  AircraftCategory? category,
  ManufacturerLists lists,
) {
  for (final name in _listed(category, lists)) {
    final word = RegExp('\\b${RegExp.escape(name)}\\b', caseSensitive: false);
    if (word.hasMatch(text)) return name;
  }
  return '';
}
