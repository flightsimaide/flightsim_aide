import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/settings/settings_repository.dart';
import '../../connection/widgets/connection_status_indicator.dart';
import '../cubit/checklist_settings_cubit.dart';

/// Checklists: how unticking an item behaves (D-113).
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

class _ChecklistSettingsView extends StatelessWidget {
  const _ChecklistSettingsView();

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<ChecklistSettingsCubit>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Checklists'),
        actions: [const ConnectionStatusIndicator()],
      ),
      body: BlocBuilder<ChecklistSettingsCubit, bool>(
        builder: (context, undo) => ListView(
          children: [
            SwitchListTile(
              key: const Key('undo-on-untick'),
              title: const Text('Undo on untick'),
              subtitle: const Text(
                'Unticking an item puts back what the sim changed while that '
                'item was open. Needs Allow writes in the X-Plane plugin',
              ),
              value: undo,
              onChanged: cubit.setUndoOnUntick,
            ),
          ],
        ),
      ),
    );
  }
}
