/// A mark in an item's text that limits it to one flight of the day.
///
/// The QRH marks a step "1" when it is done on the first flight of the day
/// only, and "2" when it is done on the last flight only. Checklist files
/// write them as [first] (`>*<`, as Hot Start does) and [last] (`<*>`); the
/// app shows each as a badge instead of the text.
enum FlightMark {
  /// Done on the first flight of the day only.
  first('>*<'),

  /// Done on the last flight of the day only.
  last('<*>');

  const FlightMark(this.text);

  /// How the mark is written in a checklist file.
  final String text;

  /// The mark in [text], or null. The first one found wins.
  static FlightMark? find(String text) {
    final at = _pattern.firstMatch(text)?.group(0);
    if (at == null) return null;
    return values.firstWhere((m) => at.startsWith(m.text));
  }

  /// [text] without its marks, and without the spaces that followed them
  /// (`>*< FUEL SYSTEM` is `FUEL SYSTEM`; `(>*< TEST)/SET` is `(TEST)/SET`).
  ///
  /// Text with no mark is returned unchanged, spaces included, so a run of a
  /// coloured label keeps the space that separates it from the next run.
  static String strip(String text) {
    if (!_pattern.hasMatch(text)) return text;
    return text.replaceAll(_pattern, '').trim();
  }

  static final RegExp _pattern = RegExp(r'(?:>\*<|<\*>)[ \t]*');
}
