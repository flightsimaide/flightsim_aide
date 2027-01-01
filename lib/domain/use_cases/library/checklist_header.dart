import 'package:equatable/equatable.dart';

import '../../models/library/manufacturer_lists.dart';

/// What the comments at the top of a checklist file say about the aircraft.
class ChecklistHeader extends Equatable {
  /// Creates one.
  const ChecklistHeader({this.manufacturer = '', this.name = ''});

  /// A listed manufacturer the comments name; empty when none.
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

const _maxLines = 30;

/// The comment lines above the first checklist, without their marks.
Iterable<String> _comments(String text) => text
    .split(RegExp(r'\r\n|\r|\n'))
    .map((line) => line.trim())
    .takeWhile((line) => !line.startsWith('sw_checklist'))
    .where((line) => line.startsWith('#'))
    .map((line) => line.replaceFirst(RegExp('^#+'), '').trim())
    .where((line) => line.contains(RegExp('[A-Za-z]')))
    .take(_maxLines);

// Where the aircraft's name ends.
final _end = RegExp(
  r'(^|\s+)(check\s?lists?|normal|for|in|operations|procedures)\b|[(\[,;:]|'
  r'\.(\s|$)|\s[-–—](\s|$)',
  caseSensitive: false,
);

String _cut(String text) {
  final at = _end.firstMatch(text);
  return (at == null ? text : text.substring(0, at.start)).trim();
}

/// Reads the comments of [text] for a maker in [lists] and the aircraft's name:
/// the words after the maker, else those after "checklist for".
ChecklistHeader readChecklistHeader(String text, ManufacturerLists lists) {
  // The longest first, so "De Havilland Canada" wins over "De Havilland".
  final spellings = [
    for (final maker in lists.all) ...[
      (maker, maker),
      if (_alsoCalled[maker] case final other?) (other, maker),
    ],
  ]..sort((a, b) => b.$1.length.compareTo(a.$1.length));
  final lines = _comments(text).toList();
  for (final line in lines) {
    RegExpMatch? first;
    var maker = '';
    for (final (spelling, listed) in spellings) {
      final match = RegExp(
        '(?<![A-Za-z0-9])${RegExp.escape(spelling)}(?![A-Za-z0-9])',
        caseSensitive: false,
      ).firstMatch(line);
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
  final forWhat = RegExp(
    r'check\s?list for (?:the |an? )?(.+)',
    caseSensitive: false,
  );
  for (final line in lines) {
    final match = forWhat.firstMatch(line);
    if (match != null) return ChecklistHeader(name: _cut(match.group(1)!));
  }
  return const ChecklistHeader();
}
