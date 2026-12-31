import 'package:flightsim_aide/data/repositories/checklist/checklist_progress_repository.dart';
import 'package:flightsim_aide/data/repositories/checklist/checklist_repository.dart';
import 'package:flightsim_aide/data/repositories/library/checklist_library_repository.dart';
import 'package:flightsim_aide/domain/models/checklist/checklist.dart';
import 'package:flightsim_aide/domain/models/checklist/checklist_document.dart';
import 'package:flightsim_aide/domain/models/checklist/checklist_item.dart';
import 'package:flightsim_aide/routing/router.dart';
import 'package:flightsim_aide/ui/checklist_detail/widgets/checklist_detail_screen.dart';
import 'package:flightsim_aide/ui/home/widgets/hangar_browse_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/fakes/repositories/fake_checklist_library_repository.dart';
import '../../../testing/fakes/repositories/fake_checklist_progress_repository.dart';
import '../../../testing/fakes/repositories/fake_checklist_repository.dart';

final _document = ChecklistDocument(
  checklists: [
    Checklist(
      name: 'a',
      title: 'Before start',
      items: const [ChecklistItem(ChecklistItemType.check, 'item')],
    ),
  ],
  warnings: const [],
  sourceName: 'jet.txt',
);

Future<void> _pump(
  WidgetTester tester, {
  ChecklistDocument? document,
  List<Object>? installed,
}) async {
  // The tablet the design was drawn for.
  tester.view.physicalSize = const Size(600, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = createRouter();
  final checklists = FakeChecklistRepository(current: document);
  addTearDown(router.dispose);
  addTearDown(checklists.dispose);
  await tester.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<ChecklistRepository>.value(value: checklists),
        RepositoryProvider<ChecklistProgressRepository>.value(
          value: FakeChecklistProgressRepository(),
        ),
        RepositoryProvider<ChecklistLibraryRepository>.value(
          value: FakeChecklistLibraryRepository(
            installed == null ? const [] : const [fakeJet],
          ),
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

InkWell _box(WidgetTester tester, String key) => tester.widget<InkWell>(
  find.descendant(of: find.byKey(Key(key)), matching: find.byType(InkWell)),
);

void main() {
  testWidgets('first start: nothing selected and everything greyed', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('No Checklist Selected'), findsOneWidget);
    expect(find.text('Add New checklist'), findsOneWidget);
    expect(_box(tester, 'hangar-category-generalAviation').onTap, isNull);
  });

  testWidgets('+ puts the add panel in place of the button', (tester) async {
    await _pump(tester);
    await tester.tap(find.byKey(const Key('hangar-add')));
    await tester.pumpAndSettle();
    expect(find.text('Add New checklist'), findsNothing);
    expect(find.text('Add new checklist'), findsOneWidget);
    final sim = tester.widget<OutlinedButton>(
      find.byKey(const Key('library-add-sim')),
    );
    expect(sim.enabled, isFalse, reason: 'no simulator connected');
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Add New checklist'), findsOneWidget);
  });

  testWidgets('a category leads to its manufacturer and aircraft', (
    tester,
  ) async {
    await _pump(tester, installed: const [fakeJet]);
    expect(_box(tester, 'hangar-category-military').onTap, isNull);
    await tester.tap(find.text('General Aviation'));
    await tester.pumpAndSettle();
    expect(find.byType(HangarBrowseScreen), findsOneWidget);
    expect(find.text('1 checklist'), findsOneWidget);
    await tester.tap(find.text('Bombardier'));
    await tester.pumpAndSettle();
    expect(find.text('Challenger 650'), findsOneWidget);
    await tester.tap(find.byKey(const Key('hangar-back')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('hangar-back')));
    await tester.pumpAndSettle();
    expect(find.text('Hangar'), findsOneWidget);
  });

  testWidgets('searching replaces the grid with what matches', (tester) async {
    await _pump(tester, installed: const [fakeJet]);
    await tester.enterText(find.byKey(const Key('hangar-search')), 'chall');
    await tester.pumpAndSettle();
    expect(find.text('Bombardier Challenger 650'), findsOneWidget);
    expect(find.text('Military'), findsNothing);
  });

  testWidgets('clearing the search brings the grid back', (tester) async {
    await _pump(tester, installed: const [fakeJet]);
    await tester.enterText(find.byKey(const Key('hangar-search')), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No aircraft found.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('hangar-search-clear')));
    await tester.pumpAndSettle();
    expect(find.text('Military'), findsOneWidget);
    expect(find.text('zzz'), findsNothing);
  });

  testWidgets('Continue opens the selected checklist', (tester) async {
    await _pump(tester, document: _document);
    expect(find.text('Before start · 0 of 1'), findsOneWidget);
    await tester.tap(find.byKey(const Key('hangar-continue')));
    await tester.pumpAndSettle();
    expect(find.byType(ChecklistDetailScreen), findsOneWidget);
  });
}
