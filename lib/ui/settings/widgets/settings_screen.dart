import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../data/repositories/settings/settings_repository.dart';
import '../../../domain/models/settings/user_options.dart';
import '../../../routing/routes.dart';
import '../../connection/widgets/connection_status_indicator.dart';

/// The Settings page: a list of option groups. Appearance is the first.
class SettingsScreen extends StatelessWidget {
  /// Creates the page.
  const SettingsScreen({super.key});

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
            subtitle: const Text('Dark, light or system; colours'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(Routes.appearance),
          ),
          ListTile(
            key: const Key('settings-voice'),
            leading: const Icon(Icons.record_voice_over_outlined),
            title: const Text('Voice'),
            subtitle: const Text('Read items aloud and listen for answers'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(Routes.voice),
          ),
          const _AaoWarningTile(),
        ],
      ),
    );
  }
}

/// The switch for the AAO warning (Microsoft Flight Simulator only).
class _AaoWarningTile extends StatelessWidget {
  const _AaoWarningTile();

  @override
  Widget build(BuildContext context) {
    final SettingsRepository settings;
    try {
      settings = context.read<SettingsRepository>();
    } on ProviderNotFoundException {
      return const SizedBox.shrink(); // no settings storage, nothing to switch
    }
    return StreamBuilder<UserOptions>(
      stream: settings.optionsChanges,
      initialData: settings.options,
      builder: (context, snapshot) {
        final on = (snapshot.data ?? settings.options).aaoWarning;
        return SwitchListTile(
          key: const Key('settings-aao-warning'),
          secondary: const Icon(Icons.warning_amber_outlined),
          title: const Text('AAO warning'),
          subtitle: const Text(
            'Warn when Axis and Ohs is not running (Microsoft Flight '
            'Simulator). Only the Stream Deck keys need it.',
          ),
          value: on,
          onChanged: (value) => settings.update(
            (options) => options.set(UserOptions.aaoWarningOption, value),
          ),
        );
      },
    );
  }
}
