import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/settings/settings_repository.dart';
import '../../connection/widgets/connection_status_indicator.dart';
import '../cubit/checklist_settings_cubit.dart';

/// Checklist Options: undo on untick (D-113) and expanded details (D-116).
class ChecklistSettingsScreen extends StatelessWidget {
  /// Creates the page.
  const ChecklistSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) =>
          ChecklistSettingsCubit(settings: context.read<SettingsRepository>()),
      child: const _ChecklistSettingsView(),
    );
  }
}

/// How far the options under Expanded Details are indented, and those under
/// the one below it.
const _indent = EdgeInsets.only(left: 40, right: 16);
const _indent2 = EdgeInsets.only(left: 64, right: 16);

class _ChecklistSettingsView extends StatelessWidget {
  const _ChecklistSettingsView();

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<ChecklistSettingsCubit>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Checklist Options'),
        actions: [const ConnectionStatusIndicator()],
      ),
      body: BlocBuilder<ChecklistSettingsCubit, ChecklistSettings>(
        builder: (context, settings) => ListView(
          children: [
            SwitchListTile(
              key: const Key('undo-on-untick'),
              title: const Text('Undo'),
              subtitle: const Text(
                'Unticking an item restores the X-Plane state (switch '
                'settings) to their state before the item was clicked. Use '
                'with caution. The option not only unchecks the checklist '
                'item, but reverses the state of X-Plane, like turning off '
                'the APU or a generator. Leave this option off if you only '
                'want to undo a checklist item. Needs Read and modify '
                'access for this device in X-Plane.',
              ),
              value: settings.undoOnUntick,
              onChanged: cubit.setUndoOnUntick,
            ),
            SwitchListTile(
              key: const Key('expanded-details'),
              title: const Text('Expanded Details'),
              subtitle: Text(
                settings.expandedDetails
                    ? 'On: allows checklist items to contain expanded details.'
                    : 'Off: checklist items do not show expanded details.',
              ),
              value: settings.expandedDetails,
              onChanged: cubit.setExpandedDetails,
            ),
            if (settings.expandedDetails) ...[
              SwitchListTile(
                key: const Key('show-training-text'),
                contentPadding: _indent,
                title: const Text(
                  'Show the expanded details for checklist items',
                ),
                subtitle: Text(
                  settings.showTrainingText
                      ? 'On: expanded details are shown when a checklist '
                            'opens, and a tap in the middle of the item will '
                            'hide the details.'
                      : 'Off: expanded details is hidden and a tap in the '
                            'middle of the item will show the details.',
                ),
                value: settings.showTrainingText,
                onChanged: cubit.setShowTrainingText,
              ),
              if (settings.showTrainingText)
                SwitchListTile(
                  key: const Key('allow-click-spots'),
                  contentPadding: _indent2,
                  title: const Text('Allow Click Spots'),
                  subtitle: Text(
                    settings.allowToggle
                        ? 'On: expanded details can be hidden or shown.'
                        : 'Off: expanded details can not be hidden.',
                  ),
                  value: settings.allowToggle,
                  onChanged: cubit.setAllowToggle,
                ),
              if (!settings.showTrainingText || settings.allowToggle) ...[
                SwitchListTile(
                  key: const Key('expanded-mark-hidden'),
                  contentPadding: _indent,
                  title: const Text('Hide Click Spot'),
                  subtitle: Text(
                    settings.markHidden
                        ? 'On: No click spot indicator on the row indicating '
                              'expanded details are available for the item. The '
                              'middle of an item still shows or hides the '
                              'expanded text.'
                        : 'Off: a click spot on the row shows that expanded '
                              'details are available for the item.',
                  ),
                  value: settings.markHidden,
                  onChanged: cubit.setMarkHidden,
                ),
                if (!settings.markHidden)
                  ListTile(
                    key: const Key('expanded-mark-style'),
                    contentPadding: _indent,
                    title: const Text('Click Spot'),
                    trailing: SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: false, label: Text('Full button')),
                        ButtonSegment(value: true, label: Text('Caret only')),
                      ],
                      selected: {settings.markCaret},
                      onSelectionChanged: (v) => cubit.setMarkCaret(v.first),
                    ),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
