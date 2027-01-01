import 'package:flutter/material.dart';

import '../../../domain/models/checklist/checklist_colour.dart';
import '../../../domain/models/checklist/checklist_item.dart';
import '../../../domain/models/checklist/colour_run.dart';
import '../../../domain/models/checklist/flight_mark.dart';
import '../../core/themes/status_colors.dart';
import '../../core/widgets/flight_mark_badge.dart';
import 'run_colours.dart';

/// Finds the switch of a switch row, for tests.
const optionSwitchKey = ValueKey<String>('option-switch');

/// Finds the tick area of a check row (the circle and the room around it), for
/// tests.
const tickAreaKey = ValueKey<String>('tick-area');

/// Finds the middle area of a check row that shows or hides its training
/// text, for tests.
const detailsAreaKey = ValueKey<String>('details-area');

/// Finds the small "Expanded details" mark of a row that has training text,
/// for tests.
const expandedDetailsKey = ValueKey<String>('expanded-details-mark');

/// Finds the red marker of a row ticked against the aircraft, for tests.
const disagreedMarkerKey = ValueKey<String>('disagreed-marker');

/// How a row with training text shows that it has some (D-116).
enum ExpandedMark {
  /// The small outlined button with the words "Expanded details" and an arrow.
  full,

  /// Only the arrow.
  caret,

  /// Nothing. The middle of the row still shows and hides the text.
  none,
}

/// One checklist line: a tappable check row, or a note shown as a header.
class ChecklistItemTile extends StatelessWidget {
  /// Creates a tile for [item].
  ///
  /// [onTap] ticks a check row or a switch row; [onSwitch] flips the switch. [colours] is the
  /// document palette used for coloured text.
  const ChecklistItemTile({
    required this.item,
    required this.checked,
    required this.onTap,
    this.colours = const {},
    this.skipped = false,
    this.autoChecked = false,
    this.disagreed = false,
    this.autoOn = false,
    this.optionOn = false,
    this.onSwitch,
    this.hasDetails = false,
    this.mark = ExpandedMark.full,
    this.detailsOpen = false,
    this.onDetails,
    super.key,
  });

  /// The line to show.
  final ChecklistItem item;

  /// Whether a check row is checked.
  final bool checked;

  /// Called when the circle of a check row or a switch row is tapped to tick
  /// it. Nothing else on the row ticks it.
  final VoidCallback onTap;

  /// Whether a check row has training text under it (the details lines that
  /// follow it). Only then the row shows "Expanded details" and its middle
  /// area reacts to a tap.
  final bool hasDetails;

  /// How the row shows that it has training text.
  final ExpandedMark mark;

  /// Whether that training text is shown now. Only the mark changes.
  final bool detailsOpen;

  /// Shows or hides the training text. For a check row it is called by a tap
  /// in the middle; for a details line it is called by a tap anywhere on it
  /// (it hides the text).
  final VoidCallback? onDetails;

  /// The document's colour palette, keyed by name.
  final Map<String, ChecklistColour> colours;

  /// Whether a check row was skipped: an amber ring. (The
  /// app has no way to skip an item yet; the look is ready for it.)
  final bool skipped;

  /// Whether the app checked this row from a sim value. Nothing shows on the
  /// row; it only changes the spoken label ("checked automatically").
  final bool autoChecked;

  /// Whether the user ticked this row while the aircraft said it was not set
  /// (D-71): the marker is the red `error` icon instead of the green check.
  /// Only meaningful for a checked row.
  final bool disagreed;

  /// Whether auto-check is on for the checklist. Only then is an open item
  /// with no condition is flagged "Manual item" (a cyan tint and a small
  /// centred word): it is the one the pilot must do by hand while auto runs.
  final bool autoOn;

  /// For a switch row: whether the switch is on.
  final bool optionOn;

  /// For a switch row: called when its switch is flipped. [onTap] ticks the
  /// row, as for a manual item.
  final VoidCallback? onSwitch;

  @override
  Widget build(BuildContext context) {
    return switch (item.type) {
      ChecklistItemType.note => _note(context),
      ChecklistItemType.heading => _heading(context),
      ChecklistItemType.details => _details(context),
      ChecklistItemType.option || ChecklistItemType.check => _check(context),
    };
  }

  Widget _text(
    BuildContext context,
    TextStyle? style,
    bool isLabel, {
    Color? background,
    bool capitals = false,
    TextAlign? align,
    Color? force,
  }) {
    final base = background ?? Theme.of(context).colorScheme.surface;
    var parts = isLabel ? item.displayLabelParts : item.displayResultParts;
    if (capitals) {
      parts = [
        for (final part in parts)
          ColourRun(part.text.toUpperCase(), part.colour),
      ];
    }
    // A status colour (skipped, overridden) replaces every colour of the text.
    if (force != null) {
      parts = [for (final part in parts) ColourRun(part.text, null)];
    }
    return Text.rich(
      TextSpan(children: runSpans(parts, colours, base)),
      style: force == null ? style : style?.copyWith(color: force),
      textAlign: align ?? (isLabel ? TextAlign.start : TextAlign.end),
    );
  }

  /// A section heading: bold, aligned left, centre or right, no marker.
  Widget _heading(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.bold,
    );
    final align = switch (item.justify) {
      ChecklistJustify.left => TextAlign.start,
      ChecklistJustify.center => TextAlign.center,
      ChecklistJustify.right => TextAlign.end,
    };
    return Semantics(
      header: true,
      child: Container(
        width: double.infinity,
        color: Color.alphaBlend(
          Colors.black.withValues(alpha: 0.2),
          theme.colorScheme.surface,
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: _text(context, style, true, align: align),
      ),
    );
  }

  /// A line of details under the item above: indented to start under that
  /// item's label, in a darker band, in a dimmer text colour.
  Widget _details(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final band = Color.alphaBlend(
      Colors.black.withValues(alpha: 0.25),
      rowColour(scheme),
    );
    return Semantics(
      container: true,
      onTap: onDetails,
      child: Material(
        color: band,
        child: InkWell(
          onTap: onDetails,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(
              18 + ChecklistMarker.size + 10,
              8,
              16,
              10,
            ),
            child: _text(
              context,
              theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              true,
              background: band,
            ),
          ),
        ),
      ),
    );
  }

  Widget _note(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.bold,
    );
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 3, child: _text(context, style, true)),
            if (item.result.isNotEmpty) ...[
              const SizedBox(width: 12),
              Expanded(flex: 2, child: _text(context, style, false)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _check(BuildContext context) {
    final theme = Theme.of(context);
    final status = theme.extension<StatusColors>();
    final scheme = theme.colorScheme;
    // The marker carries the state (green checked, amber skipped, red
    // overridden); skipped and overridden rows also colour their text. A
    // checked row has a tinted background.
    final showRed = checked && disagreed;
    // The row background carries the status: red when overridden (ticked
    // against the aircraft), amber when skipped. Text and marker keep the
    // normal colours, or black/white when those would be hard to read.
    final statusBackground = showRed
        ? (status?.error ?? scheme.error)
        : (skipped && !checked
              ? (status?.cautionBackground ?? scheme.error)
              : null);
    // While auto is on, an open check row with no condition can never be
    // ticked by auto: a vivid cyan fill and a small "Manual item" mark it.
    final isOption = item.type == ChecklistItemType.option;
    final manual =
        autoOn &&
        item.condition == null &&
        !checked &&
        !skipped &&
        statusBackground == null;
    // The fill that replaces the normal colours of the text: a status colour,
    // or the manual-item cyan.
    final fill =
        statusBackground ??
        (manual ? (status?.manualItem ?? scheme.secondary) : null);
    final tint =
        fill ?? (checked ? scheme.primaryContainer : rowColour(scheme));
    final normal = scheme.onSurface;
    final foreground = fill == null
        ? normal
        : contrastRatio(normal, fill) >= minRunContrast
        ? normal
        : (contrastRatio(Colors.black, fill) >=
                  contrastRatio(Colors.white, fill)
              ? Colors.black
              : Colors.white);
    final style = theme.textTheme.bodyLarge?.copyWith(
      color: fill == null ? null : foreground,
      fontWeight: isOption ? FontWeight.bold : null,
    );
    final resultStyle = style?.copyWith(
      color: fill == null ? scheme.onSurfaceVariant : foreground,
    );
    final side = BorderSide(color: scheme.outlineVariant);
    final spoken = [
      FlightMark.strip(item.label),
      if (item.result.isNotEmpty) FlightMark.strip(item.result),
      checked
          ? (showRed
                ? 'checked, but the aircraft says it is not set'
                : autoChecked
                ? 'checked automatically'
                : 'checked')
          : skipped
          ? 'skipped'
          : 'unchecked',
      if (item.flightMark == FlightMark.first) 'first flight of the day only',
      if (item.flightMark == FlightMark.last) 'last flight of the day only',
      if (manual) 'manual item',
      if (isOption) 'switch ${optionOn ? 'on' : 'off'}',
      if (hasDetails) 'expanded details ${detailsOpen ? 'shown' : 'hidden'}',
    ].join(', ');
    final padTop = manual ? 14.0 : 8.0;
    // Room for the "Expanded details" mark at the bottom.
    final showMark = hasDetails && mark != ExpandedMark.none;
    final padBottom = showMark
        ? (mark == ExpandedMark.full ? 18.0 : 16.0)
        : 8.0;
    final marker = showRed
        ? Icon(
            Icons.error,
            key: disagreedMarkerKey,
            size: ChecklistMarker.size,
            color: foreground,
          )
        : ChecklistMarker(
            checked: checked,
            skipped: skipped,
            checkedColour: status?.success ?? scheme.primary,
            skippedColour: foreground,
            openColour: fill == null ? scheme.outline : foreground,
            checkColour: scheme.surface,
          );
    final smallMark = theme.textTheme.labelSmall?.copyWith(
      fontSize: 9,
      fontWeight: FontWeight.bold,
      color: foreground,
    );
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: spoken,
      onTap: onTap,
      child: Material(
        color: tint,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _hairline(side),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 58),
              child: LayoutBuilder(
                builder: (context, box) => Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 58),
                      child: IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // The tick area: the circle, with room around it
                            // for a finger. Nothing else on the row ticks.
                            InkWell(
                              key: tickAreaKey,
                              onTap: onTap,
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  18,
                                  padTop,
                                  10,
                                  padBottom,
                                ),
                                child: Center(child: marker),
                              ),
                            ),
                            // The middle: shows or hides the training text, when
                            // the item has any.
                            Expanded(
                              child: InkWell(
                                key: detailsAreaKey,
                                onTap: hasDetails ? onDetails : null,
                                child: Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    0,
                                    padTop,
                                    0,
                                    padBottom,
                                  ),
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: Row(
                                      children: [
                                        if (item.flightMark
                                            case final mark?) ...[
                                          FlightMarkBadge(mark: mark),
                                          const SizedBox(width: 8),
                                        ],
                                        Expanded(
                                          child: _text(
                                            context,
                                            style,
                                            true,
                                            background: tint,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (isOption)
                              Padding(
                                padding: EdgeInsets.fromLTRB(
                                  12,
                                  padTop,
                                  16,
                                  padBottom,
                                ),
                                child: Center(
                                  child: Switch(
                                    key: optionSwitchKey,
                                    value: optionOn,
                                    onChanged: (_) => onSwitch?.call(),
                                  ),
                                ),
                              )
                            else if (item.result.isNotEmpty)
                              Padding(
                                padding: EdgeInsets.fromLTRB(
                                  12,
                                  padTop,
                                  16,
                                  padBottom,
                                ),
                                child: Center(
                                  // At most 45% of the row, so a long label
                                  // still wraps.
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxWidth: box.maxWidth * 0.45,
                                    ),
                                    child: _text(
                                      context,
                                      resultStyle,
                                      false,
                                      background: tint,
                                      capitals: true,
                                    ),
                                  ),
                                ),
                              )
                            else
                              const SizedBox(width: 16),
                          ],
                        ),
                      ),
                    ),
                    if (manual)
                      Positioned(
                        top: 2,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          child: Text(
                            'Manual item',
                            textAlign: TextAlign.center,
                            style: smallMark,
                          ),
                        ),
                      ),
                    if (showMark)
                      Positioned(
                        bottom: mark == ExpandedMark.full ? 3 : 1,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          child: Center(
                            key: expandedDetailsKey,
                            child: mark == ExpandedMark.full
                                ? Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(8),
                                      color: foreground.withValues(alpha: 0.08),
                                      border: Border.all(
                                        color: foreground.withValues(
                                          alpha: 0.35,
                                        ),
                                        width: 0.8,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'Expanded details',
                                          style: smallMark,
                                        ),
                                        const SizedBox(width: 2),
                                        _caret(foreground, 12),
                                      ],
                                    ),
                                  )
                                : _caret(foreground, 16),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The arrow of the "Expanded details" mark: down when the text is hidden.
  Widget _caret(Color colour, double size) => Icon(
    detailsOpen ? Icons.expand_less : Icons.expand_more,
    size: size,
    color: colour,
  );

  /// The background of an open row: a shade lighter than the page.
  static Color rowColour(ColorScheme scheme) => Color.alphaBlend(
    Colors.white.withValues(
      alpha: scheme.brightness == Brightness.light ? 0.45 : 0.07,
    ),
    scheme.surface,
  );

  /// A line inset 16 on both sides.
  Widget _hairline(BorderSide side) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Divider(height: 1, thickness: 1, color: side.color),
  );
}

/// The round marker: a grey ring when open, solid green with a check when
/// checked, a solid amber disc when skipped.
class ChecklistMarker extends StatelessWidget {
  /// Creates a marker in the given state and colours.
  const ChecklistMarker({
    required this.checked,
    required this.skipped,
    required this.checkedColour,
    required this.skippedColour,
    required this.openColour,
    required this.checkColour,
    super.key,
  });

  /// Solid, with a check.
  final bool checked;

  /// An amber ring (when not checked).
  final bool skipped;

  /// Fill of a checked marker.
  final Color checkedColour;

  /// Ring of a skipped marker.
  final Color skippedColour;

  /// Ring of an open marker.
  final Color openColour;

  /// Colour of the check mark.
  final Color checkColour;

  /// Diameter in logical pixels.
  static const double size = 22;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: checked
            ? checkedColour
            : skipped
            ? skippedColour
            : null,
        border: checked || skipped
            ? null
            : Border.all(color: openColour, width: 2),
      ),
      child: checked ? Icon(Icons.check, size: 16, color: checkColour) : null,
    );
  }
}
