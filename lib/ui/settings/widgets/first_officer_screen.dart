import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/settings/settings_repository.dart';
import '../../../domain/models/voice/fo_level.dart';
import '../../connection/widgets/connection_status_indicator.dart';
import '../cubit/first_officer_cubit.dart';

/// First officer: how much it does (D-132). Off by default.
class FirstOfficerScreen extends StatelessWidget {
  /// Creates the page.
  const FirstOfficerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) =>
          FirstOfficerCubit(settings: context.read<SettingsRepository>()),
      child: const _FirstOfficerView(),
    );
  }
}

/// The title and the explanation of each level.
(String, String) _words(FoLevel level) => switch (level) {
  FoLevel.off => ('Off', 'No first officer'),
  FoLevel.monitor => (
    '1 Monitor',
    'Speaks only about a missed item or a tick the simulator disagrees with',
  ),
  FoLevel.reader => (
    '2 Reader',
    'Also reads each item; you answer, tap or skip',
  ),
  FoLevel.assist => (
    '3 Assist',
    'Ticks what is already done and reads the rest; you answer',
  ),
  FoLevel.full => (
    '4 Full',
    'Like 3, and says the response when the item is done',
  ),
};

class _FirstOfficerView extends StatelessWidget {
  const _FirstOfficerView();

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<FirstOfficerCubit>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('First Officer'),
        actions: [const ConnectionStatusIndicator()],
      ),
      body: BlocBuilder<FirstOfficerCubit, FoLevel>(
        builder: (context, current) => RadioGroup<FoLevel>(
          groupValue: current,
          onChanged: (level) {
            if (level != null) cubit.setLevel(level);
          },
          child: ListView(
            children: [
              for (final level in FoLevel.values)
                RadioListTile<FoLevel>(
                  key: Key('fo-level-${level.name}'),
                  value: level,
                  title: Text(_words(level).$1),
                  subtitle: Text(_words(level).$2),
                ),
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'While a level is chosen it decides Auto or Manual on a '
                  'checklist: Manual at 1 and 2, Auto at 3 and 4.',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
