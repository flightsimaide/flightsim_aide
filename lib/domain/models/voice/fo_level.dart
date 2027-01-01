/// How much the first officer does (D-132). The order matters: each level does
/// more than the one before, and the index is what is stored.
enum FoLevel {
  /// No first officer: nothing is spoken or heard.
  off,

  /// Level 1: watches, and speaks only about a missed item or a tick the sim
  /// disagrees with.
  monitor,

  /// Level 2: also reads every item; the pilot answers, taps or skips.
  reader,

  /// Level 3: items already done are ticked without being read; the others
  /// are read and the pilot answers.
  assist,

  /// Level 4: as level 3, and the first officer says the response once the
  /// item it read is done.
  full;

  /// Whether there is a first officer at all.
  bool get on => this != off;

  /// Whether the first officer reads the items and listens.
  bool get reads => index >= reader.index;

  /// Whether the first officer says the response of the item it read.
  bool get responds => this == full;

  /// Whether items are ticked automatically: the level decides, and the
  /// pilot's own choice [userAuto] only while there is no first officer.
  bool autoChecks({required bool userAuto}) =>
      on ? index >= assist.index : userAuto;
}
