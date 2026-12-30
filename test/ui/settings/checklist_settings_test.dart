import 'package:flightsim_aide/data/repositories/settings/settings_repository.dart';
import 'package:flightsim_aide/ui/settings/cubit/checklist_settings_cubit.dart';
import 'package:flightsim_aide/ui/settings/widgets/checklist_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/fakes/repositories/fake_settings_repository.dart';

// The Checklists page: undo on untick (D-113) and show training text.

void main() {
  late FakeSettingsRepository settings;

  setUp(() => settings = FakeSettingsRepository());

  test(
    'undo on untick is off by default and the cubit keeps a change',
    () async {
      final cubit = ChecklistSettingsCubit(settings: settings);
      addTearDown(cubit.close);
      expect(cubit.state.undoOnUntick, isFalse);
      await cubit.setUndoOnUntick(true);
      expect(settings.options.undoOnUntick, isTrue);
      await pumpEventQueue();
      expect(cubit.state.undoOnUntick, isTrue);
    },
  );

  test(
    'training text is hidden by default and the cubit keeps a change',
    () async {
      final cubit = ChecklistSettingsCubit(settings: settings);
      addTearDown(cubit.close);
      expect(cubit.state.showTrainingText, isFalse);
      await cubit.setShowTrainingText(true);
      expect(settings.options.showTrainingText, isTrue);
      await pumpEventQueue();
      expect(cubit.state.showTrainingText, isTrue);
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

  test('expanded details are on, the click spot is the caret', () {
    final cubit = ChecklistSettingsCubit(settings: settings);
    addTearDown(cubit.close);
    expect(cubit.state.expandedDetails, isTrue);
    expect(cubit.state.markHidden, isFalse);
    expect(cubit.state.markCaret, isTrue);
  });

  testWidgets('Expanded Checklist: the options under On appear and go', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryProvider<SettingsRepository>.value(
          value: settings,
          child: const ChecklistSettingsScreen(),
        ),
      ),
    );
    expect(find.text('Expanded Details'), findsOneWidget);
    expect(find.byKey(const Key('expanded-mark-style')), findsOneWidget);
    // Hidden on: the choice of mark goes.
    await tester.tap(find.byKey(const Key('expanded-mark-hidden')));
    await tester.pump();
    expect(settings.options.expandedMarkHidden, isTrue);
    expect(find.byKey(const Key('expanded-mark-style')), findsNothing);
    await tester.tap(find.byKey(const Key('expanded-mark-hidden')));
    await tester.pump();
    await tester.tap(find.text('Full button'));
    await tester.pump();
    expect(settings.options.expandedMarkCaret, isFalse);
    // Show the details at open: Allow Click Spots appears. Off: the click
    // spot options go.
    expect(find.byKey(const Key('allow-click-spots')), findsNothing);
    await tester.tap(find.byKey(const Key('show-training-text')));
    await tester.pump();
    expect(find.byKey(const Key('allow-click-spots')), findsOneWidget);
    expect(find.byKey(const Key('expanded-mark-hidden')), findsOneWidget);
    await tester.tap(find.byKey(const Key('allow-click-spots')));
    await tester.pump();
    expect(settings.options.expandedAllowToggle, isFalse);
    expect(find.byKey(const Key('expanded-mark-hidden')), findsNothing);
    expect(find.byKey(const Key('expanded-mark-style')), findsNothing);
    await tester.tap(find.byKey(const Key('allow-click-spots')));
    await tester.pump();
    expect(find.byKey(const Key('expanded-mark-hidden')), findsOneWidget);
    // Off: everything under it goes.
    await tester.tap(find.byKey(const Key('expanded-details')));
    await tester.pump();
    expect(settings.options.expandedDetails, isFalse);
    expect(find.byKey(const Key('show-training-text')), findsNothing);
    expect(find.byKey(const Key('expanded-mark-hidden')), findsNothing);
  });

  testWidgets('the training text switch turns it on', (tester) async {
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
          .widget<SwitchListTile>(find.byKey(const Key('show-training-text')))
          .value,
      isFalse,
    );
    await tester.tap(find.byKey(const Key('show-training-text')));
    await tester.pump();
    expect(settings.options.showTrainingText, isTrue);
  });
}
