import 'package:equatable/equatable.dart';

import '../../models/library/manufacturer_lists.dart';

/// What a checklist file, or a name it goes by, says about the aircraft.
class ChecklistHeader extends Equatable {
  /// Creates one.
  const ChecklistHeader({this.manufacturer = '', this.name = ''});

  /// A listed manufacturer that is named; empty when none.
  final String manufacturer;

  /// The aircraft's name; empty when not found.
  final String name;

  @override
  List<Object?> get props => [manufacturer, name];
}

// Shorter ways some makers are written.
const _alsoCalled = {
  'Diamond Aircraft': 'Diamond',
  'Honda Aircraft': 'Honda',
  "Van's Aircraft": "Van's",
};

// A file says what it is for near its top, before there is anything to tick.
const _maxLines = 100;

final _item = RegExp(r'^sw_item(_c)?:');

/// The lines of [text] above its first item to tick, at most [_maxLines].
Iterable<String> _top(String text) => text
    .split(RegExp(r'\r\n|\r|\n'))
    .take(_maxLines)
    .map((line) => line.trim())
    .takeWhile((line) => !_item.hasMatch(line));

/// The comment lines of the top of the file, without their marks.
Iterable<String> _comments(String text) =>
    _top(text)
        .where((line) => line.startsWith('#'))
        .map((line) => line.replaceFirst(RegExp('^#+'), '').trim());

// The lines that only show text.
final _shown = RegExp(
  r'^sw_(checklist|itemvoid(_c)?|iteminfo|remark|item_heading(_c)?|'
  r'item_details(_c)?):(.*)$',
);

/// The headings and text lines of the top of the file, as the user reads them.
Iterable<String> _texts(String text) => _top(text).expand((line) {
  final match = _shown.firstMatch(line);
  if (match == null) return const <String>[];
  // A checklist's title ends at its menu name, a line's label at its result.
  final end = match.group(1) == 'checklist' ? ':' : '|';
  return [
    match
        .group(5)!
        .replaceAll(RegExp(r'\\[A-Za-z]+\\'), ' ')
        .split(end)
        .first
        .trim(),
  ];
});

// Where the aircraft's name ends.
final _end = RegExp(
  r'(^|\s+)(check\s?lists?|normal|for|in|operations|procedures|performance|'
  r'limits?|limitations|specifications|speeds|reference)\b|'
  r'[(\[,;:|=_*<>]|\.(\s|$)|\s[-–—](\s|$)',
  caseSensitive: false,
);

String _cut(String text) {
  final at = _end.firstMatch(text);
  return (at == null ? text : text.substring(0, at.start)).trim();
}

/// The first of [lines] that names a maker in [lists], with the words after
/// the maker as the aircraft's name.
ChecklistHeader findMaker(Iterable<String> lines, ManufacturerLists lists) {
  // The longest first, so "De Havilland Canada" wins over "De Havilland".
  final spellings = [
    for (final maker in lists.all) ...[
      (maker, maker),
      if (_alsoCalled[maker] case final other?) (other, maker),
    ],
  ]..sort((a, b) => b.$1.length.compareTo(a.$1.length));
  final patterns = [
    for (final (spelling, listed) in spellings)
      (
        RegExp(
          '(?<![A-Za-z0-9])${RegExp.escape(spelling)}(?![A-Za-z0-9])',
          caseSensitive: false,
        ),
        listed,
      ),
  ];
  for (final line in lines) {
    RegExpMatch? first;
    var maker = '';
    for (final (pattern, listed) in patterns) {
      final match = pattern.firstMatch(line);
      if (match != null && (first == null || match.start < first.start)) {
        first = match;
        maker = listed;
      }
    }
    if (first != null) {
      return ChecklistHeader(
        manufacturer: maker,
        name: _cut(line.substring(first.end).trim()),
      );
    }
  }
  return const ChecklistHeader();
}

/// Reads the comments at the top of [text] for a maker and the aircraft's name:
/// the words after the maker, else those after "checklist for".
ChecklistHeader readChecklistHeader(String text, ManufacturerLists lists) {
  final lines = _comments(text).toList();
  final found = findMaker(lines, lists);
  if (found.manufacturer.isNotEmpty) return found;
  final forWhat = RegExp(
    r'check\s?list for (?:the |an? )?(.+)',
    caseSensitive: false,
  );
  for (final line in lines) {
    final match = forWhat.firstMatch(line);
    if (match != null) return ChecklistHeader(name: _cut(match.group(1)!));
  }
  return found;
}

/// As [findMaker], over the headings and text lines at the top of [text].
ChecklistHeader readChecklistText(String text, ManufacturerLists lists) =>
    findMaker(_texts(text), lists);
