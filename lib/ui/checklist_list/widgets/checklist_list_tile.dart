import 'package:flutter/material.dart';

import '../../core/widgets/status_pill.dart';
import '../cubit/checklist_list_state.dart';
import 'checklist_progress_marker.dart';

/// One row of the checklist list: title, progress and a completion marker.
class ChecklistListTile extends StatelessWidget {
  /// Creates a tile for [summary]; [onTap] opens the checklist.
  const ChecklistListTile({
    required this.summary,
    required this.onTap,
    this.onReset,
    super.key,
  });

  /// The checklist shown by this tile.
  final ChecklistSummary summary;

  /// Called when the tile is tapped.
  final VoidCallback onTap;

  /// Called when the marker is tapped on a checklist with ticked items, to
  /// clear that checklist. Tapping the empty circle does nothing.
  final VoidCallback? onReset;

  /// Key of the tappable marker area.
  static const resetMarkerKey = ValueKey<String>('tile-reset-marker');

  @override
  Widget build(BuildContext context) {
    final level = progressLevel(
      done: summary.done,
      isComplete: summary.isComplete,
    );
    final canReset = level != ChecklistProgressLevel.none && onReset != null;
    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      label:
          '${summary.title}, ${summary.done} of ${summary.total} complete'
          '${summary.skipped > 0 ? ', ${summary.skipped} skipped' : ''}'
          '${summary.overridden > 0 ? ', ${summary.overridden} overridden' : ''}',
      onTap: onTap,
      child: ListTile(
        minTileHeight: 48,
        leading: GestureDetector(
          key: resetMarkerKey,
          behavior: HitTestBehavior.opaque,
          // An empty circle swallows the tap: nothing happens.
          onTap: canReset ? onReset : () {},
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(child: ChecklistProgressMarker(level: level)),
          ),
        ),
        title: Text(summary.title),
        subtitle: Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('${summary.done} / ${summary.total}'),
            if (summary.isComplete)
              const StatusPill(status: PillStatus.good, text: 'Complete'),
            if (summary.skipped > 0)
              StatusPill(
                status: PillStatus.caution,
                text: '${summary.skipped} skipped',
              ),
            if (summary.overridden > 0)
              StatusPill(
                status: PillStatus.warning,
                text: '${summary.overridden} overridden',
              ),
          ],
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
