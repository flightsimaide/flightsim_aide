import 'dart:async';

import 'package:flightsim_aide/data/repositories/checklist/checklist_progress_repository.dart';
import 'package:flightsim_aide/data/repositories/checklist/checklist_repository.dart';
import 'package:flightsim_aide/domain/models/checklist/checklist.dart';
import 'package:flightsim_aide/domain/models/checklist/checklist_document.dart';
import 'package:flightsim_aide/domain/models/checklist/checklist_item.dart';
import 'package:flightsim_aide/routing/router.dart';
import 'package:flightsim_aide/ui/checklist_list/widgets/checklist_list_screen.dart';
import 'package:flightsim_aide/ui/core/app_info.dart';
import 'package:flightsim_aide/ui/home/widgets/checklist_library_section.dart';
import 'package:flightsim_aide/ui/home/widgets/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/fakes/repositories/fake_checklist_progress_repository.dart';
import '../../../testing/fakes/repositories/fake_checklist_repository.dart';
import '../../../testing/open_checklist.dart';

final _doc = ChecklistDocument(
  checklists: [
    Checklist(
      name: 'a',
      title: 'A',
      items: const [ChecklistItem(ChecklistItemType.check, 'item')],
    ),
    Checklist(
      name: 'b',
      title: 'B',
      items: const [ChecklistItem(ChecklistItemType.check, 'item')],
    ),
  ],
  warnings: const [],
  sourceName: 'a.txt',
);

Future<void> _pumpHome(WidgetTester tester, {ChecklistDocument? doc}) async {
  final router = createRouter();
  final repository = FakeChecklistRepository(current: doc);
  addTearDown(router.dispose);
  addTearDown(repository.dispose);
  await tester.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<ChecklistRepository>.value(value: repository),
        RepositoryProvider<ChecklistProgressRepository>.value(
          value: FakeChecklistProgressRepository(),
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
}

void main() {
  testWidgets('a load shows a progress bar that stays in view', (tester) async {
    final gate = Completer<void>();
    final router = createRouter();
    final repository = FakeChecklistRepository(current: _doc)
      ..loadGate = gate.future;
    addTearDown(router.dispose);
    addTearDown(repository.dispose);
    await tester.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<ChecklistRepository>.value(value: repository),
          RepositoryProvider<ChecklistProgressRepository>.value(
            value: FakeChecklistProgressRepository(),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await openChecklist(tester);
    expect(find.byKey(const Key('home-progress')), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-progress')), findsNothing);
  });

  testWidgets('Home shows the flight-simulation-only notice', (tester) async {
    await _pumpHome(tester, doc: _doc);
    expect(find.byKey(const Key('home-disclaimer')), findsOneWidget);
    expect(find.text(simOnlyDisclaimer), findsOneWidget);
    expect(find.text(appName), findsOneWidget);
  });

  testWidgets('Home has no feature cards; the bottom bar leads on', (
    tester,
  ) async {
    await _pumpHome(tester, doc: _doc);
    expect(find.byType(ChecklistLibrarySection), findsOneWidget);
    expect(find.text('Procedures'), findsNothing);
    await tapChecklistsTab(tester);
    expect(find.byType(ChecklistListScreen), findsOneWidget);
  });

  testWidgets('a loaded checklist alone does not leave Home', (tester) async {
    await _pumpHome(tester, doc: _doc);
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(ChecklistListScreen), findsNothing);
  });
}
