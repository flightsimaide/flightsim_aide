import 'package:flightsim_aide/data/repositories/settings/settings_repository.dart';
import 'package:flightsim_aide/ui/settings/cubit/checklist_settings_cubit.dart';
import 'package:flightsim_aide/ui/settings/widgets/checklist_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/fakes/repositories/fake_settings_repository.dart';

// The Checklists page: undo on untick (D-113).

void main() {
  late FakeSettingsRepository settings;

  setUp(() => settings = FakeSettingsRepository());

  test(
    'undo on untick is off by default and the cubit keeps a change',
    () async {
      final cubit = ChecklistSettingsCubit(settings: settings);
      addTearDown(cubit.close);
      expect(cubit.state, isFalse);
      await cubit.setUndoOnUntick(true);
      expect(settings.options.undoOnUntick, isTrue);
      await pumpEventQueue();
      expect(cubit.state, isTrue);
    },
  );

  testWidgets('the switch turns it on', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryProvider<SettingsRepository>.value(
          value: settings,
          child: const ChecklistSettingsScreen(),
        ),
      ),
    );
    expect(
      tester
          .widget<SwitchListTile>(find.byKey(const Key('undo-on-untick')))
          .value,
      isFalse,
    );
    await tester.tap(find.byKey(const Key('undo-on-untick')));
    await tester.pump();
    expect(settings.options.undoOnUntick, isTrue);
  });
}
