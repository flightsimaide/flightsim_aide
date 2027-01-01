import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../data/repositories/library/checklist_library_repository.dart';
import '../../../routing/routes.dart';
import '../../connection/widgets/connection_status_indicator.dart';

/// The Settings page: a list of option groups. Appearance is the first.
class SettingsScreen extends StatelessWidget {
  /// Creates the page.
  const SettingsScreen({super.key});

  bool _hasLibrary(BuildContext context) {
    try {
      context.read<ChecklistLibraryRepository>();
      return true;
    } on ProviderNotFoundException {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        actions: [const ConnectionStatusIndicator()],
      ),
      body: ListView(
        children: [
          ListTile(
            key: const Key('settings-appearance'),
            leading: const Icon(Icons.palette_outlined),
            title: const Text('Appearance'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(Routes.appearance),
          ),
          ListTile(
            key: const Key('settings-checklists'),
            leading: const Icon(Icons.checklist),
            title: const Text('Checklist Options'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(Routes.checklistSettings),
          ),
          ListTile(
            key: const Key('settings-voice'),
            leading: const Icon(Icons.record_voice_over_outlined),
            title: const Text('Voice Options'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(Routes.voice),
          ),
          // Only where checklists can be installed.
          if (_hasLibrary(context))
            ListTile(
              key: const Key('settings-manufacturers'),
              leading: const Icon(Icons.factory_outlined),
              title: const Text('Manufacturers'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(Routes.manufacturers),
            ),
        ],
      ),
    );
  }
}
