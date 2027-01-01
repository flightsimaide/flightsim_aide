import 'package:flightsim_aide/data/repositories/flight_sim/flight_sim_repository_local.dart';
import 'package:flightsim_aide/domain/models/aircraft/aircraft_identity.dart';
import 'package:flightsim_aide/domain/models/flight_sim/connection_status.dart';
import 'package:flightsim_aide/domain/models/library/aircraft_category.dart';
import 'package:flightsim_aide/domain/models/library/checklist_download.dart';
import 'package:flightsim_aide/domain/models/library/imported_checklist.dart';
import 'package:flightsim_aide/domain/models/library/library_entry.dart';
import 'package:flightsim_aide/ui/home/cubit/install_cubit.dart';
import 'package:flightsim_aide/ui/home/cubit/install_state.dart';
import 'package:flightsim_aide/utils/app_exception.dart';
import 'package:flightsim_aide/utils/result.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/fakes/repositories/fake_checklist_library_repository.dart';

AircraftIdentity _aircraft(String path, {bool checklist = true}) =>
    AircraftIdentity(
      icao: 'X',
      description: 'Some aircraft',
      aircraftPath: path,
      checklistPath: checklist ? 'clist.txt' : null,
    );

void main() {
  late FlightSimRepositoryLocal sim;
  late FakeChecklistLibraryRepository library;
  late List<LibraryEntry> installed;

  setUp(() {
    sim = FlightSimRepositoryLocal();
    library = FakeChecklistLibraryRepository();
    installed = [];
  });
  tearDown(() => sim.dispose());

  Future<InstallCubit> create({bool mayAsk = true}) async {
    final cubit = InstallCubit(
      library: library,
      flightSim: sim,
      onInstalled: installed.add,
      mayAsk: (_) => mayAsk,
    );
    addTearDown(cubit.close);
    await pumpEventQueue();
    return cubit;
  }

  Future<void> connect(String path, {bool checklist = true}) async {
    sim.setAircraft(_aircraft(path, checklist: checklist));
    sim.setStatus(const ConnectionConnected());
    await pumpEventQueue();
  }

  test('asks once per aircraft in a run', () async {
    final cubit = await create();
    await connect('a.acf');
    expect(cubit.state.step, InstallStep.ask);
    cubit.cancel();
    await connect('b.acf');
    cubit.cancel();
    await connect('a.acf');
    expect(cubit.state.step, InstallStep.none);
  });

  test('asks nothing without a checklist or when told not to', () async {
    final quiet = await create(mayAsk: false);
    await connect('a.acf');
    expect(quiet.state.step, InstallStep.none);
    final cubit = await create();
    await connect('b.acf', checklist: false);
    expect(cubit.state.step, InstallStep.none);
  });

  test('a change of aircraft drops the question', () async {
    final cubit = await create();
    await connect('a.acf');
    await connect('b.acf', checklist: false);
    expect(cubit.state.step, InstallStep.none);
  });

  test('each step needs an answer', () async {
    final cubit = await create();
    await connect('a.acf');
    cubit.accept();
    await cubit.next();
    expect(cubit.state.step, InstallStep.category, reason: 'none guessed');
    expect(cubit.state.canContinue, isFalse);
  });

  test('a manufacturer typed under Other is stored', () async {
    final cubit = await create();
    await connect('a.acf');
    cubit
      ..accept()
      ..setCategory(fakeKit.category);
    await cubit.next();
    cubit.setOtherManufacturer('  Homebuilt Co ');
    await cubit.next();
    await cubit.next();
    expect(cubit.state.step, InstallStep.none);
    expect(installed.single.manufacturer, 'Homebuilt Co');
    expect(library.installed, installed);
  });
  group('from the list of the simulator', () {
    AircraftIdentity listed(String path, String maker) => AircraftIdentity(
      icao: '',
      description: path,
      aircraftPath: path,
      name: path,
      manufacturer: maker,
      categories: const {AircraftCategory.airliner},
    );

    setUp(() {
      library.catalog = Ok([listed('a', 'Boeing'), listed('b', '')]);
    });

    Future<InstallCubit> open() async {
      final cubit = await create();
      await cubit.chooseFromSimulator();
      expect(cubit.state.step, InstallStep.pick);
      expect(cubit.state.canContinue, isFalse, reason: 'nothing ticked');
      return cubit;
    }

    test('select all, clear and one by one', () async {
      final cubit = await open();
      cubit.pickAll();
      expect(cubit.state.picked, {'a', 'b'});
      cubit.pickNone();
      expect(cubit.state.picked, isEmpty);
      cubit.toggle('b');
      expect(cubit.state.picked, {'b'});
      cubit.toggle('b');
      expect(cubit.state.picked, isEmpty);
    });

    test('one pick goes through the three steps', () async {
      final cubit = await open();
      cubit.toggle('a');
      await cubit.next();
      expect(cubit.state.step, InstallStep.category);
      await cubit.next();
      await cubit.next();
      await cubit.next();
      expect(cubit.state.step, InstallStep.none);
      expect(library.installed.single.title, 'Boeing a');
      expect(installed.single.id, 'a');
    });

    test('several are reviewed, and each must be filed', () async {
      final cubit = await open();
      cubit.pickAll();
      await cubit.next();
      expect(cubit.state.step, InstallStep.review);
      expect(cubit.state.canContinue, isFalse, reason: 'b has no maker');
      cubit.edit('b');
      expect(cubit.state.step, InstallStep.category);
      await cubit.next();
      cubit.setManufacturer('Airbus');
      await cubit.next();
      await cubit.next();
      expect(cubit.state.step, InstallStep.review);
      await cubit.next();
      expect(cubit.state.step, InstallStep.none);
      expect(library.installed.map((e) => e.title), ['Boeing a', 'Airbus b']);
      expect(installed, isEmpty, reason: 'neither is the loaded aircraft');
    });

    test('cancel goes back from a change, then closes', () async {
      final cubit = await open();
      cubit.pickAll();
      await cubit.next();
      cubit.edit('a');
      cubit.cancel();
      expect(cubit.state.step, InstallStep.review);
      cubit.cancel();
      expect(cubit.state.step, InstallStep.none);
      expect(library.installed, isEmpty);
    });

    test('a loaded aircraft changing does not drop the list', () async {
      final cubit = await open();
      cubit.toggle('a');
      await cubit.next();
      await connect('c.acf');
      expect(cubit.state.step, InstallStep.category);
    });

    test('one that fails is named, the others stay', () async {
      library.unreadable.add('a');
      final cubit = await open();
      cubit.pickAll();
      await cubit.next();
      cubit.edit('b');
      await cubit.next();
      cubit.setManufacturer('Airbus');
      await cubit.next();
      await cubit.next();
      await cubit.next();
      expect(cubit.state.step, InstallStep.failed);
      expect(cubit.state.error, startsWith('a: '));
      expect(library.installed.single.id, 'b');
    });

    test('a list that cannot be read says why', () async {
      library.catalog = Error(PluginTooOld());
      final cubit = await create();
      await cubit.chooseFromSimulator();
      expect(cubit.state.step, InstallStep.failed);
      expect(cubit.state.error, contains('Update'));
    });
  });
  group('back', () {
    test('goes a step back and keeps the answers', () async {
      final cubit = await create();
      await connect('a.acf');
      cubit.accept();
      expect(cubit.state.canGoBack, isFalse, reason: 'the first step');
      cubit.setCategory(AircraftCategory.experimental);
      await cubit.next();
      cubit.setManufacturer('Lancair');
      await cubit.next();
      cubit.back();
      expect(cubit.state.step, InstallStep.manufacturer);
      expect(cubit.state.manufacturer, 'Lancair');
      cubit.back();
      expect(cubit.state.step, InstallStep.category);
      expect(cubit.state.category, AircraftCategory.experimental);
    });

    test('from the review and from one pick, to the ticks', () async {
      library.picked = const Ok([
        ImportedChecklist(fileName: 'a.txt', text: ''),
        ImportedChecklist(fileName: 'b.txt', text: ''),
      ]);
      final cubit = await create();
      await cubit.chooseFile();
      cubit.pickAll();
      await cubit.next();
      cubit.edit('a.txt');
      cubit.back();
      expect(cubit.state.step, InstallStep.review);
      cubit.back();
      expect(cubit.state.step, InstallStep.pick);
      expect(cubit.state.picked, {'a.txt', 'b.txt'});
      cubit.toggle('b.txt');
      await cubit.next();
      cubit.back();
      expect(cubit.state.step, InstallStep.pick);
    });
  });

  group('from a file', () {
    ImportedChecklist file(String name) =>
        ImportedChecklist(fileName: name, text: 'text of $name');

    Future<InstallCubit> open(List<ImportedChecklist> files) async {
      library.picked = Ok(files);
      final cubit = await create();
      await cubit.chooseFile();
      return cubit;
    }

    /// Answers the three steps, choosing what was not guessed.
    Future<void> file3(InstallCubit cubit, String maker) async {
      cubit.setCategory(AircraftCategory.experimental);
      await cubit.next();
      cubit.setManufacturer(maker);
      await cubit.next();
      await cubit.next();
    }

    test('nothing picked says nothing', () async {
      final cubit = await create();
      await cubit.chooseFile();
      expect(cubit.state.step, InstallStep.none);
    });

    test('a file with no checklist says why', () async {
      library.picked = Error(ParseFailure('No checklist found'));
      final cubit = await create();
      await cubit.chooseFile();
      expect(cubit.state.step, InstallStep.failed);
      expect(cubit.state.error, 'No checklist found');
    });

    test('one file goes straight to the steps and is opened', () async {
      final cubit = await open([file('Legacy_clist.txt')]);
      expect(cubit.state.step, InstallStep.category);
      await file3(cubit, 'Lancair');
      expect(cubit.state.step, InstallStep.none);
      final entry = library.installed.single;
      expect(entry.title, 'Lancair Legacy');
      expect(entry.source, LibrarySource.downloaded);
      expect(entry.aircraftPath, isEmpty);
      expect(library.imported[entry.id], 'text of Legacy_clist.txt');
      expect(installed.single, entry);
    });

    test('an installed one of the same name is asked about', () async {
      library.installed.add(fakeJet);
      final cubit = await open([file('Challenger 650.txt')]);
      await file3(cubit, 'Bombardier');
      expect(cubit.state.step, InstallStep.replace);
      expect(cubit.state.clashes, ['Bombardier Challenger 650']);
      cubit.cancel();
      expect(cubit.state.step, InstallStep.category);
      expect(library.installed, [fakeJet]);
      await file3(cubit, 'Bombardier');
      await cubit.next();
      final entry = library.installed.single;
      expect(entry.id, fakeJet.id);
      expect(entry.aircraftPath, fakeJet.aircraftPath);
      expect(entry.source, LibrarySource.downloaded);
    });

    test('several are ticked and reviewed, and names must differ', () async {
      final cubit = await open([file('a/Legacy.txt'), file('b/Legacy.txt')]);
      expect(cubit.state.step, InstallStep.pick);
      cubit.pickAll();
      await cubit.next();
      for (final path in ['a/Legacy.txt', 'b/Legacy.txt']) {
        cubit.edit(path);
        await file3(cubit, 'Lancair');
      }
      expect(cubit.state.sameTitle, {'a/Legacy.txt', 'b/Legacy.txt'});
      expect(cubit.state.canContinue, isFalse);
      cubit.edit('b/Legacy.txt');
      await cubit.next();
      await cubit.next();
      cubit.setName('Legacy FG');
      await cubit.next();
      await cubit.next();
      expect(cubit.state.step, InstallStep.none);
      expect(library.installed.map((e) => e.title), [
        'Lancair Legacy',
        'Lancair Legacy FG',
      ]);
    });
  });

  test('a download goes through the same steps as a picked file', () async {
    library.picked = const Ok([
      ImportedChecklist(
        fileName: 'clist.txt',
        text: 'sw_checklist:A\nsw_item:one|CHECK\n',
        title: 'Cessna 172SP - XChecklist Checklists - X-Plane.Org Forum',
      ),
    ]);
    final cubit = await create();
    final wanted = ChecklistDownload(url: Uri.parse('https://example.com/f'));

    await cubit.chooseDownload(wanted);

    expect(library.wanted, wanted);
    expect(cubit.state.step, InstallStep.category);
    expect(cubit.state.manufacturer, 'Cessna');
    expect(cubit.state.name, '172SP');
  });

  test('Back from a picked file opens the picker again', () async {
    const one = ImportedChecklist(fileName: 'Lancair_clist.txt', text: '');
    library.picked = const Ok([one]);
    final cubit = await create();
    await cubit.chooseFile();
    expect(cubit.state.canGoBack, isTrue);
    final before = cubit.state;

    // Leaving the picker without a file changes nothing.
    library.picked = Error(SourceCancelled());
    cubit.back();
    await pumpEventQueue();
    expect(cubit.state, before);

    library.picked = const Ok([
      one,
      ImportedChecklist(fileName: 'Cessna_clist.txt', text: ''),
    ]);
    cubit.back();
    await pumpEventQueue();
    expect(cubit.state.step, InstallStep.pick);
    expect(cubit.state.canGoBack, isTrue);
  });

  test('a download has no picker to go back to', () async {
    library.picked = const Ok([
      ImportedChecklist(fileName: 'Lancair_clist.txt', text: ''),
    ]);
    final cubit = await create();
    await cubit.chooseDownload(
      ChecklistDownload(url: Uri.parse('https://example.com/f')),
    );
    expect(cubit.state.canGoBack, isFalse);
  });
}
