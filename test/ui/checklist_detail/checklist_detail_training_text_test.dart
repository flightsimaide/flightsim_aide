import 'dart:async';

import 'package:flightsim_aide/data/parsers/aircraft_workflow_parser.dart';
import 'package:flightsim_aide/data/repositories/checklist/checklist_progress_repository.dart';
import 'package:flightsim_aide/data/repositories/checklist/checklist_progress_repository_impl.dart';
import 'package:flightsim_aide/data/repositories/checklist/checklist_repository.dart';
import 'package:flightsim_aide/data/repositories/settings/settings_repository.dart';
import 'package:flightsim_aide/domain/models/settings/user_options.dart';
import 'package:flightsim_aide/routing/router.dart';
import 'package:flightsim_aide/routing/routes.dart';
import 'package:flightsim_aide/ui/checklist_detail/widgets/checklist_item_tile.dart';
import 'package:flightsim_aide/ui/core/themes/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/fakes/repositories/fake_checklist_repository.dart';
import '../../../testing/fakes/repositories/fake_settings_repository.dart';
import '../../../testing/tick_area.dart';

// The training text (the details lines under an item) is hidden until the
// middle of the item is tapped, unless the setting shows it.

const _file = '''
sw_checklist:one:One
sw_item:First|OK
sw_item_details:First training text
sw_item_details:More about first
sw_item:Second|OK
sw_item:Third|OK
sw_item_details:Third training text
''';

void main() {
  late FakeSettingsRepository settings;

  setUp(() => settings = FakeSettingsRepository());

  Future<void> pump(WidgetTester tester) async {
    final repository = FakeChecklistRepository(
      current: const AircraftWorkflowParser().parse(_file),
    );
    final progress = ChecklistProgressRepositoryImpl();
    final router = createRouter(initialLocation: Routes.list);
    addTearDown(router.dispose);
    addTearDown(repository.dispose);
    addTearDown(progress.dispose);
    await tester.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<ChecklistRepository>.value(value: repository),
          RepositoryProvider<ChecklistProgressRepository>.value(
            value: progress,
          ),
          RepositoryProvider<SettingsRepository>.value(value: settings),
        ],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    unawaited(router.push(Routes.detailPath('one')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Finder middleOf(String text) => find.descendant(
    of: find
        .ancestor(of: find.text(text), matching: find.byType(ChecklistItemTile))
        .first,
    matching: find.byKey(detailsAreaKey),
  );

  testWidgets('hidden by default; only items with text show the mark', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('First training text'), findsNothing);
    expect(find.text('Third training text'), findsNothing);
    // The default click spot is the arrow alone.
    expect(find.byKey(expandedDetailsKey), findsNWidgets(2));
    expect(find.text('Expanded details'), findsNothing);
  });

  testWidgets('the full button, when chosen, has the words', (tester) async {
    await settings.update(
      (o) => o.set(UserOptions.expandedMarkCaretOption, false),
    );
    await pump(tester);
    expect(find.text('Expanded details'), findsNWidgets(2));
  });

  testWidgets('the middle shows the text and a tap on the text hides it', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(middleOf('First'));
    await settle(tester);
    expect(find.text('First training text'), findsOneWidget);
    expect(find.text('More about first'), findsOneWidget);
    expect(find.text('Third training text'), findsNothing);
    await tester.tap(find.text('More about first'));
    await settle(tester);
    expect(find.text('First training text'), findsNothing);
  });

  testWidgets('the middle shows then hides again', (tester) async {
    await pump(tester);
    await tester.tap(middleOf('Third'));
    await settle(tester);
    expect(find.text('Third training text'), findsOneWidget);
    await tester.tap(middleOf('Third'));
    await settle(tester);
    expect(find.text('Third training text'), findsNothing);
  });

  testWidgets('an item without text does nothing in the middle and the '
      'circle still ticks', (tester) async {
    await pump(tester);
    await tester.tap(middleOf('Second'));
    await settle(tester);
    expect(find.text('0/3'), findsOneWidget);
    await tester.tap(tickAreaOf('Second'));
    await settle(tester);
    expect(find.text('1/3'), findsOneWidget);
  });

  testWidgets('expanded details off: no text, no mark, nothing in the middle', (
    tester,
  ) async {
    await settings.update(
      (o) => o.set(UserOptions.expandedDetailsOption, false),
    );
    await pump(tester);
    expect(find.text('Expanded details'), findsNothing);
    await tester.tap(middleOf('First'));
    await settle(tester);
    expect(find.text('First training text'), findsNothing);
    expect(find.text('Third training text'), findsNothing);
    expect(find.text('0/3'), findsOneWidget);
  });

  testWidgets('the switch applies while the page is open', (tester) async {
    await pump(tester);
    expect(find.byKey(expandedDetailsKey), findsNWidgets(2));
    await settings.update(
      (o) => o.set(UserOptions.expandedDetailsOption, false),
    );
    await settle(tester);
    expect(find.byKey(expandedDetailsKey), findsNothing);
  });

  testWidgets('hidden mark: no mark, the middle still works', (tester) async {
    await settings.update(
      (o) => o.set(UserOptions.expandedMarkHiddenOption, true),
    );
    await pump(tester);
    expect(find.byKey(expandedDetailsKey), findsNothing);
    await tester.tap(middleOf('Third'));
    await settle(tester);
    expect(find.text('Third training text'), findsOneWidget);
  });

  testWidgets('caret only: the arrow without the words', (tester) async {
    await pump(tester);
    expect(find.text('Expanded details'), findsNothing);
    expect(find.byKey(expandedDetailsKey), findsNWidgets(2));
    expect(find.byIcon(Icons.expand_more), findsNWidgets(2));
  });

  testWidgets('shown and not allowed to be hidden: always shown, no click '
      'spot, nothing hides it', (tester) async {
    await settings.update((o) {
      return o
          .set(UserOptions.showTrainingTextOption, true)
          .set(UserOptions.expandedAllowToggleOption, false);
    });
    await pump(tester);
    expect(find.text('First training text'), findsOneWidget);
    expect(find.text('Third training text'), findsOneWidget);
    expect(find.byKey(expandedDetailsKey), findsNothing);
    await tester.tap(middleOf('Third'));
    await tester.tap(find.text('Third training text'));
    await settle(tester);
    expect(find.text('Third training text'), findsOneWidget);
  });

  testWidgets('the setting shows every text when the page opens', (
    tester,
  ) async {
    await settings.update(
      (o) => o.set(UserOptions.showTrainingTextOption, true),
    );
    await pump(tester);
    expect(find.text('First training text'), findsOneWidget);
    expect(find.text('Third training text'), findsOneWidget);
    // A tap in the middle now hides one item's text.
    await tester.tap(middleOf('Third'));
    await settle(tester);
    expect(find.text('Third training text'), findsNothing);
    expect(find.text('First training text'), findsOneWidget);
  });
}
