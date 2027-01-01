import 'package:equatable/equatable.dart';

import '../../../domain/models/library/aircraft_category.dart';
import '../../../domain/models/library/library_entry.dart';
import '../../../domain/models/library/manufacturer_lists.dart';

/// Which installed checklists the search looks at.
enum LibraryFilter {
  /// Every installed checklist.
  all('All'),

  /// Those installed from the simulator.
  simulator('Simulator'),

  /// Those downloaded or imported.
  downloaded('Downloaded');

  const LibraryFilter(this.label);

  /// The name shown.
  final String label;

  /// Whether [entry] passes this filter.
  bool accepts(LibraryEntry entry) => switch (this) {
    LibraryFilter.all => true,
    LibraryFilter.simulator => entry.source == LibrarySource.simulator,
    LibraryFilter.downloaded => entry.source == LibrarySource.downloaded,
  };
}

/// The Hangar's tabs.
enum HangarTab {
  /// The starred aircraft.
  favorites('Favorites'),

  /// Every aircraft, A to Z.
  name('Name'),

  /// By category.
  category('Category'),

  /// By manufacturer.
  manufacturer('Manufacturer');

  const HangarTab(this.label);

  /// The name shown.
  final String label;
}

/// Where the user is in the checklist that the selected-checklist card shows.
class CurrentChecklist extends Equatable {
  /// Creates the summary.
  const CurrentChecklist({
    required this.name,
    required this.title,
    required this.done,
    required this.total,
    required this.sourceName,
  });

  /// The checklist's name, for its page.
  final String name;

  /// Its title, as shown.
  final String title;

  /// Items ticked.
  final int done;

  /// Items that can be ticked.
  final int total;

  /// The file the document came from; may be empty.
  final String sourceName;

  @override
  List<Object?> get props => [name, title, done, total, sourceName];
}

/// The home page's library: what is installed, how it is searched, and the
/// selected checklist.
class HangarState extends Equatable {
  /// Creates a state.
  const HangarState({
    this.entries = const [],
    this.filter = LibraryFilter.all,
    this.query = '',
    this.tab,
    this.current,
    this.lists = const ManufacturerLists(),
  });

  /// The manufacturers there are.
  final ManufacturerLists lists;

  /// The installed checklists.
  final List<LibraryEntry> entries;

  /// The radio that is selected.
  final LibraryFilter filter;

  /// The text in the search dialog.
  final String query;

  /// The tab the user chose, or null while none is.
  final HangarTab? tab;

  /// The selected checklist, or null when none is.
  final CurrentChecklist? current;

  /// The tab shown: the chosen one, else the favorites if there are any, else
  /// the categories.
  HangarTab get shownTab =>
      tab ?? (favorites.isEmpty ? HangarTab.category : HangarTab.favorites);

  /// Every installed checklist, A to Z.
  List<LibraryEntry> get byName => [...entries]
    ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));

  /// The favorites, A to Z.
  List<LibraryEntry> get favorites => [
    for (final e in byName)
      if (e.favorite) e,
  ];

  /// The manufacturers that have something installed, A to Z.
  List<String> get manufacturers => {
    for (final e in byName)
      if (e.manufacturer.isNotEmpty) e.manufacturer,
  }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  /// The entries of [manufacturer], A to Z.
  List<LibraryEntry> madeBy(String manufacturer) =>
      byName.where((e) => e.manufacturer == manufacturer).toList();

  /// Whether [option] has anything to show.
  bool offers(LibraryFilter option) => entries.any(option.accepts);

  /// The entries the selected filter leaves, A to Z.
  List<LibraryEntry> get filtered => byName.where(filter.accepts).toList();

  /// The filtered entries that have every word of [query] in their
  /// manufacturer and aircraft, or in their type code. Case, spaces and
  /// punctuation inside a name do not matter: "cl 650" finds CL650.
  List<LibraryEntry> get matches {
    final words = query.split(RegExp(r'\s+')).map(_plain);
    return [
      for (final e in filtered)
        if (words.every(
          '${_plain('${e.manufacturer}${e.aircraft}')} ${_plain(e.code)}'
              .contains,
        ))
          e,
    ];
  }

  static String _plain(String text) =>
      text.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

  /// The entries in [category], A to Z.
  List<LibraryEntry> inCategory(AircraftCategory category) =>
      byName.where((e) => e.category == category).toList();

  /// The manufacturers to show in [category]: the listed ones, then any other
  /// an entry names.
  List<String> manufacturersOf(AircraftCategory category) => {
    ...lists.of(category),
    for (final e in inCategory(category)) e.manufacturer,
  }.toList();

  /// A copy with the given fields; [current] is replaced only when
  /// [setCurrent] is set, so that it can be cleared.
  HangarState copyWith({
    List<LibraryEntry>? entries,
    LibraryFilter? filter,
    String? query,
    HangarTab? tab,
    CurrentChecklist? current,
    bool setCurrent = false,
    ManufacturerLists? lists,
  }) => HangarState(
    lists: lists ?? this.lists,
    entries: entries ?? this.entries,
    filter: filter ?? this.filter,
    query: query ?? this.query,
    tab: tab ?? this.tab,
    current: setCurrent ? current : this.current,
  );

  @override
  List<Object?> get props => [lists, entries, filter, query, tab, current];
}
