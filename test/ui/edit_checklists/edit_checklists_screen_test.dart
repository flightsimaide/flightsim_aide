import 'package:flightsim_aide/data/repositories/checklist/checklist_progress_repository.dart';
import 'package:flightsim_aide/data/repositories/checklist/checklist_repository.dart';
import 'package:flightsim_aide/data/repositories/library/checklist_library_repository.dart';
import 'package:flightsim_aide/domain/models/library/aircraft_category.dart';
import 'package:flightsim_aide/routing/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/fakes/repositories/fake_checklist_library_repository.dart';
import '../../../testing/fakes/repositories/fake_checklist_progress_repository.dart';
import '../../../testing/fakes/repositories/fake_checklist_repository.dart';

void main() {
  late FakeChecklistLibraryRepository library;

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    library = FakeChecklistLibraryRepository(const [fakeJet, fakeKit]);
    final router = createRouter();
    final checklists = FakeChecklistRepository();
    addTearDown(router.dispose);
    addTearDown(checklists.dispose);
    await tester.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<ChecklistRepository>.value(value: checklists),
          RepositoryProvider<ChecklistProgressRepository>.value(
            value: FakeChecklistProgressRepository(),
          ),
          RepositoryProvider<ChecklistLibraryRepository>.value(value: library),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('hangar-tab-edit')));
    await tester.pumpAndSettle();
  }

  Future<void> drag(WidgetTester tester, String what, String onto) async {
    final gesture = await tester.startGesture(
      // An emptied folder of the same name comes later in the list.
      tester.getCenter(find.text(what).first),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('edit-held')), findsOneWidget);
    await gesture.moveTo(tester.getCenter(find.byKey(Key(onto))));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('a checklist is moved to a category, a manufacturer with its '
      'checklists too', (tester) async {
    await open(tester);

    await drag(tester, 'Challenger 650', 'edit-category-airliner');
    expect(library.installed.first.category, AircraftCategory.airliner);
    expect(library.installed.first.manufacturer, 'Bombardier');

    await drag(tester, 'Bombardier', 'edit-category-military');
    expect(library.installed.first.category, AircraftCategory.military);

    await drag(tester, 'Challenger 650', 'edit-maker-experimental/Lancair');
    expect(library.installed.first.manufacturer, 'Lancair');
    expect(library.installed.first.category, AircraftCategory.experimental);
  });

  testWidgets('a tap changes the name, and the bin asks first', (tester) async {
    await open(tester);

    await tester.tap(find.text('Challenger 650'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('edit-name')), 'CL650');
    await tester.tap(find.byKey(const Key('edit-save')));
    await tester.pumpAndSettle();
    expect(library.installed.first.title, 'Bombardier CL650');

    await tester.tap(find.byTooltip('Remove Lancair Legacy'));
    await tester.pumpAndSettle();
    expect(library.installed, hasLength(2));
    await tester.tap(find.byKey(const Key('edit-remove-confirm')));
    await tester.pumpAndSettle();
    expect(library.installed, hasLength(1));
  });

  testWidgets('an emptied folder stays, at half size when tapped, and a double '
      'tap on a category shows all its manufacturers', (tester) async {
    await open(tester);
    await drag(tester, 'Challenger 650', 'edit-category-airliner');
    const emptied = Key('edit-maker-generalAviation/Bombardier');
    final name = find.descendant(
      of: find.byKey(emptied),
      matching: find.text('Bombardier'),
    );
    double height() => tester
        .getSize(find.ancestor(of: name, matching: find.byType(InkWell)).first)
        .height;
    expect(height(), 48);
    expect(find.text('Cessna'), findsNothing);

    Future<void> doubleTap() async {
      final category = find.text('General Aviation');
      await tester.tap(category);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(category);
      await tester.pumpAndSettle();
    }

    await tester.tap(name);
    await tester.pumpAndSettle();
    expect(height(), 24);

    await doubleTap();
    expect(find.text('Cessna'), findsOneWidget);
    expect(height(), 48);

    await doubleTap();
    expect(find.text('Cessna'), findsNothing);
    expect(height(), 24);
  });
}
