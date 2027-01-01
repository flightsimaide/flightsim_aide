import 'package:flutter/material.dart';

import '../../../domain/models/checklist/flight_mark.dart';
import '../themes/flight_mark_colors.dart';
import '../themes/status_colors.dart';

/// A small oval for a step done on the first or the last flight of the day
/// only: an icon and two short lines ("First / Flight", "Last / Flight").
///
/// It takes only the room it needs. The fill comes from [FlightMarkColors];
/// the icon and text are black or white, whichever reads better on it.
class FlightMarkBadge extends StatelessWidget {
  /// Creates the badge for [mark].
  const FlightMarkBadge({required this.mark, super.key});

  /// Which flight the step belongs to.
  final FlightMark mark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colours =
        theme.extension<FlightMarkColors>() ??
        (theme.brightness == Brightness.dark
            ? FlightMarkColors.dark
            : FlightMarkColors.light);
    final (fill, icon, word) = switch (mark) {
      FlightMark.first => (colours.first, Icons.wb_twilight, 'First'),
      FlightMark.last => (colours.last, Icons.bedtime, 'Last'),
    };
    final foreground = readableOn(fill);
    final style = theme.textTheme.labelSmall?.copyWith(
      color: foreground,
      fontSize: 9,
      fontWeight: FontWeight.bold,
      height: 1.1,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(5, 2, 7, 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: foreground),
            const SizedBox(width: 3),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(word, style: style),
                Text('Flight', style: style),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
