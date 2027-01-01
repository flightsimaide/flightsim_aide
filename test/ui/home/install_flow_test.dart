import 'package:flightsim_aide/data/repositories/checklist/checklist_progress_repository.dart';
import 'package:flightsim_aide/data/repositories/checklist/checklist_repository.dart';
import 'package:flightsim_aide/data/repositories/checklist/checklist_repository_impl.dart';
import 'package:flightsim_aide/data/repositories/flight_sim/flight_sim_repository.dart';
import 'package:flightsim_aide/data/repositories/flight_sim/flight_sim_repository_local.dart';
import 'package:flightsim_aide/data/repositories/library/checklist_library_repository.dart';
import 'package:flightsim_aide/data/repositories/settings/settings_repository.dart';
import 'package:flightsim_aide/data/services/checklist/checklist_source_service.dart';
import 'package:flightsim_aide/data/services/checklist/model/raw_checklist_document.dart';
import 'package:flightsim_aide/domain/models/aircraft/aircraft_identity.dart';
import 'package:flightsim_aide/domain/models/flight_sim/connection_status.dart';
import 'package:flightsim_aide/domain/models/library/aircraft_category.dart';
import 'package:flightsim_aide/domain/models/library/imported_checklist.dart';
import 'package:flightsim_aide/routing/router.dart';
import 'package:flightsim_aide/utils/app_exception.dart';
import 'package:flightsim_aide/utils/result.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/fakes/repositories/fake_checklist_library_repository.dart';
import '../../../testing/fakes/repositories/fake_checklist_progress_repository.dart';
import '../../../testing/fakes/repositories/fake_settings_repository.dart';

const _jet = AircraftIdentity(
  icao: 'CL60',
  description: 'Challenger 650 published by X-Aviation',
  aircraftPath: 'jet.acf',
  checklistPath: 'clist.txt',
  checklistModified: 1,
  checklistSize: 10,
  generation: 1,
  name: 'Challenger 650',
  developer: 'Hot Start',
  manufacturer: 'Bombardier',
  categories: {AircraftCategory.generalAviation},
);

class _NoSource implements ChecklistSourceService {
  @override
  Future<Result<RawChecklistDocument>> load() async =>
      Error(PluginNotDetected());
}

void main() {
  late FlightSimRepositoryLocal sim;
  late FakeChecklistLibraryRepository library;
  late ChecklistRepositoryImpl checklists;

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // A turning hourglass would keep pumpAndSettle from ending.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final router = createRouter();
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<ChecklistRepository>.value(value: checklists),
          RepositoryProvider<ChecklistProgressRepository>.value(
            value: FakeChecklistProgressRepository(),
          ),
          RepositoryProvider<FlightSimRepository>.value(value: sim),
          RepositoryProvider<SettingsRepository>.value(
            value: FakeSettingsRepository(),
          ),
          RepositoryProvider<ChecklistLibraryRepository>.value(value: library),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();
  }

  Future<void> connect(WidgetTester tester) async {
    sim.setAircraft(_jet);
    sim.setStatus(const ConnectionConnected());
    await tester.pumpAndSettle();
  }

  setUp(() {
    sim = FlightSimRepositoryLocal();
    library = FakeChecklistLibraryRepository();
    checklists = ChecklistRepositoryImpl(source: _NoSource());
  });

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await sim.dispose();
  }

  final dialog = find.byKey(const Key('install-dialog'));
  Future<void> tap(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  testWidgets('an aircraft that is not installed is asked about, then '
      'installed step by step and opened', (tester) async {
    await pump(tester);
    await connect(tester);
    expect(find.textContaining('Connected to X-Plane'), findsOneWidget);
    expect(
      find.text('Do you want to install the checklist for this aircraft?'),
      findsOneWidget,
    );
    expect(checklists.current, isNull, reason: 'nothing loads by itself');
    await tap(tester, 'install-yes');
    expect(
      find.descendant(of: dialog, matching: find.text('Category')),
      findsOneWidget,
    );
    await tap(tester, 'install-continue');
    expect(
      find.descendant(of: dialog, matching: find.text('Manufacturer')),
      findsOneWidget,
    );
    await tap(tester, 'install-continue');
    expect(find.text('Aircraft name'), findsOneWidget);
    await tap(tester, 'install-continue');
    expect(dialog, findsNothing);
    expect(library.installed.single.title, 'Bombardier Challenger 650');
    expect(library.installed.single.category, AircraftCategory.generalAviation);
    expect(library.selected, 'jet.acf');
    expect(checklists.current, isNotNull);
    expect(find.text('Bombardier Challenger 650'), findsOneWidget);
    expect(find.byKey(const Key('hangar-offer')), findsNothing);
    await finish(tester);
  });

  testWidgets('No installs nothing; Install on the home page still does', (
    tester,
  ) async {
    await pump(tester);
    await connect(tester);
    await tap(tester, 'install-no');
    expect(library.installed, isEmpty);
    expect(find.text('No Checklist Selected'), findsOneWidget);
    expect(find.text('Not installed'), findsOneWidget);
    expect(find.text('Hot Start Challenger 650'), findsOneWidget);
    await tap(tester, 'hangar-offer-button');
    expect(
      find.descendant(of: dialog, matching: find.text('Category')),
      findsOneWidget,
    );
    await tap(tester, 'install-cancel');
    expect(dialog, findsNothing);
    await finish(tester);
  });

  testWidgets('an installed one opens by itself, without a question', (
    tester,
  ) async {
    library = FakeChecklistLibraryRepository(const [fakeJet]);
    await pump(tester);
    await connect(tester);
    expect(dialog, findsNothing);
    expect(checklists.current, isNotNull);
    expect(find.byKey(const Key('hangar-current')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a changed file is offered, not taken', (tester) async {
    library = FakeChecklistLibraryRepository(const [fakeJet]);
    await pump(tester);
    sim.setAircraft(
      const AircraftIdentity(
        icao: 'CL60',
        description: 'jet',
        aircraftPath: 'jet.acf',
        checklistPath: 'clist.txt',
        checklistModified: 2,
        checklistSize: 12,
        generation: 1,
      ),
    );
    sim.setStatus(const ConnectionConnected());
    await tester.pumpAndSettle();
    expect(find.text('Different checklist available'), findsOneWidget);
    expect(library.installed.single.checklistSize, 10);
    await tap(tester, 'hangar-offer-button');
    expect(library.installed.single.checklistSize, 12);
    expect(find.text('Different checklist available'), findsNothing);
    await finish(tester);
  });

  testWidgets('what was open last is there without a simulator', (
    tester,
  ) async {
    library = FakeChecklistLibraryRepository(const [fakeJet])
      ..selected = fakeJet.id;
    await pump(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hangar-current')), findsOneWidget);
    expect(find.text('Bombardier Challenger 650'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('removing the open checklist leaves none selected', (
    tester,
  ) async {
    library = FakeChecklistLibraryRepository(const [fakeJet])
      ..selected = fakeJet.id;
    await pump(tester);
    await tester.pumpAndSettle();
    await tap(tester, 'hangar-tab-name');
    await tester.ensureVisible(find.byKey(const Key('aircraft-jet.acf')));
    await tester.drag(
      find.byKey(const Key('aircraft-jet.acf')),
      const Offset(-500, 0),
    );
    await tester.pumpAndSettle();
    expect(library.installed, [fakeJet], reason: 'asked first');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('aircraft-jet.acf')), findsOneWidget);
    await tester.drag(
      find.byKey(const Key('aircraft-jet.acf')),
      const Offset(-500, 0),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'remove-confirm');
    expect(library.installed, isEmpty);
    expect(find.byKey(const Key('aircraft-jet.acf')), findsNothing);
    expect(find.text('No Checklist Selected'), findsOneWidget);
    expect(checklists.current, isNull);
    await finish(tester);
  });
  testWidgets('the simulator list leaves out what is installed and installs '
      'the ticked ones', (tester) async {
    AircraftIdentity listed(String path, String maker, String name) =>
        AircraftIdentity(
          icao: '',
          description: name,
          aircraftPath: path,
          checklistModified: 1,
          checklistSize: 10,
          name: name,
          manufacturer: maker,
          categories: const {AircraftCategory.airliner},
        );
    library = FakeChecklistLibraryRepository(const [fakeJet])
      ..catalog = Ok([
        _jet,
        listed('a.acf', 'Boeing', '737'),
        listed('b.acf', 'Airbus', 'A320'),
      ]);
    await pump(tester);
    await connect(tester);
    await tap(tester, 'hangar-add');
    await tap(tester, 'library-add-sim');
    expect(find.byKey(const Key('install-pick-jet.acf')), findsNothing);
    expect(find.byType(CheckboxListTile), findsNWidgets(2));
    await tap(tester, 'install-all');
    await tap(tester, 'install-continue');
    expect(find.text('Check before installing'), findsOneWidget);
    expect(find.text('Boeing 737'), findsOneWidget);
    await tap(tester, 'install-continue');
    expect(dialog, findsNothing);
    expect(library.installed.map((e) => e.id), ['jet.acf', 'a.acf', 'b.acf']);
    await finish(tester);
  });
  testWidgets('Import file goes through the steps and opens it', (
    tester,
  ) async {
    library.picked = const Ok([
      ImportedChecklist(fileName: 'Lancair_Legacy_clist.txt', text: ''),
    ]);
    await pump(tester);
    await tester.pumpAndSettle();
    // The acknowledgment asked without a simulator is not under test here.
    await connect(tester);
    await tap(tester, 'install-no');
    await tap(tester, 'hangar-add');
    await tap(tester, 'library-add-file');
    await tap(tester, 'install-category-experimental');
    await tap(tester, 'install-continue');
    await tap(tester, 'install-continue');
    await tap(tester, 'install-continue');
    expect(dialog, findsNothing);
    expect(library.installed.single.title, 'Lancair Legacy');
    expect(checklists.current, isNotNull);
    await finish(tester);
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.windows]) {
    testWidgets(
      'Get checklists is offered on ${platform.name} only with a browser',
      (tester) async {
        await pump(tester);
        await connect(tester);
        await tap(tester, 'install-no');
        await tap(tester, 'hangar-add');
        final android = platform == TargetPlatform.android;
        expect(
          tester
              .widget<ListTile>(find.byKey(const Key('library-add-web')))
              .enabled,
          android,
        );
        expect(
          find.text('Not on this device: use Import file'),
          android ? findsNothing : findsOneWidget,
        );
        await finish(tester);
      },
      variant: TargetPlatformVariant.only(platform),
    );
  }

  testWidgets('a manufacturer that is not listed is added in its own dialog', (
    tester,
  ) async {
    await pump(tester);
    await connect(tester);
    await tap(tester, 'install-yes');
    await tap(tester, 'install-category-other');
    await tap(tester, 'install-continue');
    expect(find.byKey(const Key('install-other')), findsNothing);
    await tap(tester, 'install-manufacturer-add');
    await tester.enterText(
      find.byKey(const Key('install-other')),
      'Homebuilt Co',
    );
    await tester.pumpAndSettle();
    await tap(tester, 'install-other-add');
    expect(find.text('Homebuilt Co'), findsOneWidget);
    await tap(tester, 'install-continue');
    await tap(tester, 'install-continue');
    expect(library.installed.single.manufacturer, 'Homebuilt Co');
    await finish(tester);
  });
}
