import 'package:flutter/material.dart';

import '../../core/themes/status_colors.dart';

/// How far along a checklist is, as the list shows it.
enum ChecklistProgressLevel {
  /// Nothing ticked: an empty circle.
  none,

  /// Some items ticked: a yellow circle with an exclamation mark.
  partial,

  /// Every item ticked: a green circle with a check.
  complete,
}

/// The level of a checklist with [done] ticked items; [isComplete] says every
/// item is ticked.
ChecklistProgressLevel progressLevel({
  required int done,
  required bool isComplete,
}) {
  if (isComplete) return ChecklistProgressLevel.complete;
  return done > 0
      ? ChecklistProgressLevel.partial
      : ChecklistProgressLevel.none;
}

/// A round marker for a checklist: empty, yellow with an exclamation mark, or
/// green with a check. It is the same circle the checklist rows use, so the
/// list and the pages read the same way. The mark is black or white, whichever
/// has the higher contrast on the fill.
class ChecklistProgressMarker extends StatelessWidget {
  /// Creates a marker for [level].
  const ChecklistProgressMarker({required this.level, super.key});

  /// What to show.
  final ChecklistProgressLevel level;

  /// Diameter in logical pixels.
  static const double size = 26;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = theme.extension<StatusColors>();
    final fill = switch (level) {
      ChecklistProgressLevel.none => null,
      ChecklistProgressLevel.partial =>
        status?.cautionBackground ?? theme.colorScheme.tertiary,
      ChecklistProgressLevel.complete =>
        status?.success ?? theme.colorScheme.primary,
    };
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fill,
        border: fill == null
            ? Border.all(color: theme.colorScheme.outline, width: 2)
            : null,
      ),
      child: fill == null
          ? null
          : Icon(
              level == ChecklistProgressLevel.partial
                  ? Icons.priority_high
                  : Icons.check,
              size: 18,
              color: readableOn(fill),
            ),
    );
  }
}
