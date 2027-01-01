import 'package:flightsim_aide/data/repositories/checklist/checklist_progress_repository.dart';
import 'package:flightsim_aide/data/repositories/checklist/checklist_repository.dart';
import 'package:flightsim_aide/data/repositories/library/checklist_library_repository.dart';
import 'package:flightsim_aide/domain/models/checklist/checklist.dart';
import 'package:flightsim_aide/domain/models/checklist/checklist_document.dart';
import 'package:flightsim_aide/domain/models/checklist/checklist_item.dart';
import 'package:flightsim_aide/routing/router.dart';
import 'package:flightsim_aide/ui/checklist_detail/widgets/checklist_detail_screen.dart';
import 'package:flightsim_aide/ui/checklist_list/widgets/checklist_list_screen.dart';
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

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _key(String key) => find.byKey(Key(key));

void main() {
  testWidgets('first start: nothing selected, the categories greyed', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('No Checklist Selected'), findsOneWidget);
    expect(find.text('SELECTED CHECKLIST'), findsOneWidget);
    expect(find.text('HANGAR'), findsOneWidget);
    expect(_box(tester, 'hangar-category-generalAviation').onTap, isNull);
  });

  testWidgets('Add checklist opens the three sources', (tester) async {
    await _pump(tester);
    await _tap(tester, _key('hangar-add'));
    expect(_key('library-add-web'), findsOneWidget);
    expect(_key('library-add-file'), findsOneWidget);
    expect(
      tester.widget<ListTile>(_key('library-add-sim')).enabled,
      isFalse,
      reason: 'no simulator connected',
    );
    expect(
      tester.widget<ListTile>(_key('library-add-web')).enabled,
      isFalse,
      reason: 'nothing here can install',
    );
  });

  testWidgets('a star makes a favorite; the tab stays where it is', (
    tester,
  ) async {
    await _pump(tester, installed: const [fakeJet]);
    await _tap(tester, _key('hangar-tab-name'));
    await _tap(
      tester,
      find.byTooltip('Add Bombardier Challenger 650 to favorites'),
    );
    expect(
      find.byTooltip('Remove Bombardier Challenger 650 from favorites'),
      findsOneWidget,
    );
    await _tap(tester, _key('hangar-tab-favorites'));
    expect(_key('aircraft-jet.acf'), findsOneWidget);
    await _tap(
      tester,
      find.byTooltip('Remove Bombardier Challenger 650 from favorites'),
    );
    expect(
      find.text('Tap the star on an aircraft to add it here.'),
      findsOneWidget,
    );
  });

  testWidgets('a category leads to its manufacturer and aircraft', (
    tester,
  ) async {
    await _pump(tester, installed: const [fakeJet]);
    expect(_box(tester, 'hangar-category-military').onTap, isNull);
    await _tap(tester, find.text('General Aviation'));
    expect(find.byType(HangarBrowseScreen), findsOneWidget);
    expect(find.text('1 checklist'), findsOneWidget);
    await _tap(tester, find.text('Bombardier'));
    expect(_key('aircraft-jet.acf'), findsOneWidget);
    await _tap(tester, _key('hangar-back'));
    await _tap(tester, _key('hangar-back'));
    expect(find.text('HANGAR'), findsOneWidget);
  });

  testWidgets('the Manufacturer tab leads to what one makes', (tester) async {
    await _pump(tester, installed: const [fakeJet]);
    await _tap(tester, _key('hangar-tab-manufacturer'));
    await _tap(tester, _key('hangar-maker-Bombardier'));
    expect(find.byType(HangarBrowseScreen), findsOneWidget);
    expect(_key('aircraft-jet.acf'), findsOneWidget);
  });

  testWidgets('the search dialog: Select takes the picked result', (
    tester,
  ) async {
    await _pump(tester, installed: const [fakeJet]);
    await _tap(tester, _key('hangar-search-open'));
    await tester.enterText(_key('hangar-search'), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No aircraft found.'), findsOneWidget);
    await _tap(tester, _key('hangar-search-clear'));
    await tester.enterText(_key('hangar-search'), 'chall');
    await tester.pumpAndSettle();
    FilledButton select() => tester.widget<FilledButton>(_key('search-select'));
    expect(select().enabled, isFalse);
    await _tap(tester, _key('search-result-jet.acf'));
    expect(select().enabled, isTrue);
    await _tap(tester, _key('search-select'));
    expect(_key('search-select'), findsNothing);
    expect(find.byType(ChecklistListScreen), findsOneWidget);
  });

  testWidgets('the search dialog: a double tap opens the result', (
    tester,
  ) async {
    await _pump(tester, installed: const [fakeJet]);
    await _tap(tester, _key('hangar-search-open'));
    await tester.tap(_key('search-result-jet.acf'));
    await tester.pump(const Duration(milliseconds: 100));
    await _tap(tester, _key('search-result-jet.acf'));
    expect(find.byType(ChecklistListScreen), findsOneWidget);
  });

  testWidgets('two slow taps only pick; Close opens nothing', (tester) async {
    await _pump(tester, installed: const [fakeJet]);
    await _tap(tester, _key('hangar-search-open'));
    await tester.tap(_key('search-result-jet.acf'));
    await tester.pump(const Duration(seconds: 1));
    await _tap(tester, _key('search-result-jet.acf'));
    expect(_key('search-select'), findsOneWidget);
    await _tap(tester, _key('search-close'));
    expect(find.byType(ChecklistListScreen), findsNothing);
  });

  testWidgets('Continue opens the selected checklist', (tester) async {
    await _pump(tester, document: _document);
    expect(find.text('Before start · 0 of 1'), findsOneWidget);
    await _tap(tester, _key('hangar-continue'));
    expect(find.byType(ChecklistDetailScreen), findsOneWidget);
  });

  testWidgets('a narrow phone lays the page out without overflow', (
    tester,
  ) async {
    await _pump(tester, installed: const [fakeJet], document: _document);
    tester.view.physicalSize = const Size(340, 600);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(_key('hangar-search-open'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
