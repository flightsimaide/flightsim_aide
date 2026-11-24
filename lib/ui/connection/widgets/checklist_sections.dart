import 'package:flutter/material.dart';

import '../../../domain/models/aircraft/aircraft_identity.dart';
import '../../core/themes/status_colors.dart';
import '../cubit/connection_state.dart';

/// The last part of a path, whichever separator it uses.
String fileNameOf(String path) {
  final cut = path.lastIndexOf(RegExp(r'[\\/]'));
  return cut < 0 ? path : path.substring(cut + 1);
}

/// "Cessna 172 (C172)", or just the description when there is no ICAO code.
String aircraftText(AircraftIdentity aircraft) => aircraft.icao.isEmpty
    ? aircraft.description
    : '${aircraft.description} (${aircraft.icao})';

/// What the aircraft section says for [state], and what the checklist section
/// says; also the words a screen reader reads.
class ChecklistSectionsText {
  /// Works out the text for a connected [state].
  factory ChecklistSectionsText.of(ConnectionViewState state) {
    switch (state) {
      case LinkConnected(:final aircraft):
        return ChecklistSectionsText._(
          aircraft: aircraftText(aircraft),
          checklist: fileNameOf(aircraft.checklistPath ?? ''),
        );
      case LinkNoChecklist(:final aircraft):
        return ChecklistSectionsText._(
          aircraft: aircraftText(aircraft),
          checklist: noChecklistHere,
          caution: true,
        );
      case LinkAircraftChanged(:final live, :final loaded):
        final open = loaded.checklistPath;
        return ChecklistSectionsText._(
          aircraft: aircraftText(live),
          checklist: open == null ? noChecklistOpen : fileNameOf(open),
          note: 'Still open from the ${loaded.description}.',
          caution: true,
        );
      default:
        return const ChecklistSectionsText._(aircraft: '', checklist: '');
    }
  }

  const ChecklistSectionsText._({
    required this.aircraft,
    required this.checklist,
    this.note,
    this.caution = false,
  });

  /// The simulator's aircraft.
  final String aircraft;

  /// The checklist file that is open, or what is wrong with it.
  final String checklist;

  /// A line under the checklist, or null.
  final String? note;

  /// Whether the checklist line is a caution.
  final bool caution;

  /// The checklist line when the aircraft has no checklist.
  static const noChecklistHere = 'None found for this aircraft';

  /// The checklist line when nothing is open.
  static const noChecklistOpen = 'None open';

  /// The words a screen reader reads.
  String get semantics =>
      ['Aircraft $aircraft', 'Checklist $checklist', ?note].join('. ');
}

/// The two sections under the connection headline: the simulator's aircraft
/// and the checklist that is open for it. A problem shows on the checklist
/// line, in the caution colour, with its icon.
class ChecklistSections extends StatelessWidget {
  /// Creates the sections for a connected [state].
  const ChecklistSections({required this.state, super.key});

  /// One of the three connected states.
  final ConnectionViewState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = ChecklistSectionsText.of(state);
    final caution =
        theme.extension<StatusColors>()?.caution ?? theme.colorScheme.primary;
    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Text(
        t,
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          letterSpacing: 1,
        ),
      ),
    );
    return Semantics(
      container: true,
      label: text.semantics,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(height: 32),
          label('AIRCRAFT'),
          Text(
            text.aircraft,
            key: const Key('panel-aircraft'),
            style: theme.textTheme.bodyLarge,
          ),
          const SizedBox(height: 16),
          label('CHECKLIST'),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (text.caution) ...[
                Icon(Icons.warning, size: 20, color: caution),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  text.checklist,
                  key: const Key('panel-checklist'),
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: text.caution ? caution : null,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          if (text.note != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                text.note!,
                key: const Key('panel-checklist-note'),
                style: theme.textTheme.bodyMedium,
              ),
            ),
        ],
      ),
    );
  }
}
