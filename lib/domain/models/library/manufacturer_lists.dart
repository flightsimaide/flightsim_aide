import 'package:equatable/equatable.dart';

import 'aircraft_category.dart';

/// The manufacturers to choose from in each category: the built-in ones, which
/// cannot be changed, and the ones the user added (D-127). A name the user adds
/// is in one category only and repeats no built-in one.
class ManufacturerLists extends Equatable {
  /// Creates the lists with the user's [added] names.
  const ManufacturerLists([this.added = const {}]);

  /// The user's names by category.
  final Map<AircraftCategory, List<String>> added;

  /// Every name of [category], A to Z.
  List<String> of(AircraftCategory category) =>
      [...category.manufacturers, ...?added[category]]
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  /// Every name there is, once each.
  Set<String> get all => {for (final c in AircraftCategory.values) ...of(c)};

  /// The categories that list [name], whatever its case.
  List<AircraftCategory> categoriesOf(String name) {
    final wanted = name.trim().toLowerCase();
    return [
      for (final c in AircraftCategory.values)
        if (of(c).any((n) => n.toLowerCase() == wanted)) c,
    ];
  }

  /// The one category that lists [name]; null for none and for several.
  AircraftCategory? onlyCategoryOf(String name) {
    final found = categoriesOf(name);
    return found.length == 1 ? found.single : null;
  }

  /// [name] as it is listed, or null when it is not.
  String? listed(String name) {
    final wanted = name.trim().toLowerCase();
    return all.where((n) => n.toLowerCase() == wanted).firstOrNull;
  }

  /// Whether the user added [name].
  bool isAdded(String name) => added.values.any((n) => n.contains(name));

  /// A copy with [name] under [category].
  ManufacturerLists adding(AircraftCategory category, String name) =>
      ManufacturerLists({
        ...added,
        category: [...?added[category], name],
      });

  /// A copy with the user's name [from] called [to].
  ManufacturerLists renaming(String from, String to) => ManufacturerLists({
    for (final MapEntry(:key, :value) in added.entries)
      key: [for (final n in value) n == from ? to : n],
  });

  /// A copy without the user's [name].
  ManufacturerLists removing(String name) => ManufacturerLists({
    for (final MapEntry(:key, :value) in added.entries)
      key: [
        for (final n in value)
          if (n != name) n,
      ],
  });

  @override
  List<Object?> get props => [added];
}
