import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flightsim_aide/data/repositories/library/checklist_library_repository_impl.dart';
import 'package:flightsim_aide/data/services/checklist/aircraft_catalog_service.dart';
import 'package:flightsim_aide/data/services/checklist/checklist_download_service.dart';
import 'package:flightsim_aide/data/services/checklist/checklist_source_service.dart';
import 'package:flightsim_aide/data/services/checklist/model/raw_checklist_document.dart';
import 'package:flightsim_aide/data/services/flight_sim/model/raw_aircraft_info.dart';
import 'package:flightsim_aide/data/services/local/checklist_file_service.dart';
import 'package:flightsim_aide/data/services/local/library_storage_service.dart';
import 'package:flightsim_aide/domain/models/library/aircraft_category.dart';
import 'package:flightsim_aide/domain/models/library/checklist_download.dart';
import 'package:flightsim_aide/utils/app_exception.dart';
import 'package:flightsim_aide/utils/result.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../testing/fakes/repositories/fake_checklist_library_repository.dart';
import '../../../../testing/fakes/services/memory_library_storage_service.dart';

const _file = 'sw_checklist:A\nsw_item:one|CHECK\n';

class _Source implements ChecklistSourceService {
  Result<RawChecklistDocument> result = const Ok(
    RawChecklistDocument(name: 'jet', text: _file),
  );

  @override
  Future<Result<RawChecklistDocument>> load() async => result;
}

class _Picker implements ChecklistFileService {
  Result<PickedFile> result = Error(SourceCancelled());

  @override
  Future<Result<PickedFile>> pick() async => result;
}

class _Downloader implements ChecklistDownloadService {
  Result<DownloadedFile> result = Error(SourceReadFailure('no'));
  String? agent;

  @override
  Future<Result<DownloadedFile>> fetch(Uri url, {String userAgent = ''}) async {
    agent = userAgent;
    return result;
  }
}

class _Catalog implements AircraftCatalogService {
  final asked = <String>[];

  @override
  Future<Result<List<RawAircraftInfo>>> aircraft() async => const Ok([
    RawAircraftInfo(
      protocolVersion: 1,
      generation: 0,
      icao: 'CL60',
      description: 'jet',
      aircraftPath: 'jet.acf',
      checklistModified: 1,
      checklistSize: 10,
      categories: ['general_aviation', 'unknown'],
    ),
  ]);

  @override
  Future<Result<String>> checklist(String aircraftPath) async {
    asked.add(aircraftPath);
    return const Ok(_file);
  }
}

void main() {
  late MemoryLibraryStorageService storage;
  late _Source source;
  ChecklistLibraryRepositoryImpl create() =>
      ChecklistLibraryRepositoryImpl(storage: storage, simulator: source);

  setUp(() {
    storage = MemoryLibraryStorageService();
    source = _Source();
  });

  test('an install and the selection are there after a restart', () async {
    final first = create();
    expect((await first.entries()).valueOrNull, isEmpty);
    expect((await first.install(fakeJet)).isOk, isTrue);
    await first.select(fakeJet.id);

    final second = create();
    expect((await second.entries()).valueOrNull, [fakeJet]);
    expect((await second.text(fakeJet.id)).valueOrNull, _file);
    expect(await second.selectedId(), fakeJet.id);
  });

  test('a removed entry is gone, and no longer selected', () async {
    final repository = create();
    await repository.install(fakeJet);
    await repository.select(fakeJet.id);
    await repository.remove(fakeJet.id);
    expect((await create().entries()).valueOrNull, isEmpty);
    expect(await create().selectedId(), isNull);
  });

  test('a favorite is stored and stays over a reinstall', () async {
    final first = create();
    await first.install(fakeJet);
    expect((await first.setFavorite(fakeJet.id, true)).isOk, isTrue);
    await first.install(fakeJet);

    final stored = (await create().entries()).valueOrNull!;
    expect(stored.single.favorite, isTrue);
  });

  test('a file without a checklist is refused', () async {
    source.result = const Ok(RawChecklistDocument(name: 'x', text: 'nothing'));
    final result = await create().install(fakeJet);
    expect(result.errorOrNull, isA<ParseFailure>());
    expect(storage.document, isNull);
  });

  test('a failed fetch installs nothing', () async {
    source.result = Error(PluginNotDetected());
    expect((await create().install(fakeJet)).errorOrNull, isNotNull);
    expect(storage.document, isNull);
  });

  test('a library this version cannot read is left alone', () async {
    storage.document = '{"version":99}';
    final repository = create();
    expect((await repository.entries()).errorOrNull, isNotNull);
    expect((await repository.install(fakeJet)).errorOrNull, isNotNull);
    expect(storage.document, '{"version":99}');
  });

  test('the file store keeps what it was given', () async {
    final directory = await Directory.systemTemp.createTemp('library');
    addTearDown(() => directory.delete(recursive: true));
    final store = FileLibraryStorageService(directory);
    expect(await store.read(), isNull);
    await store.write('one');
    await store.write('two');
    expect(await store.read(), 'two');
  });
  test('an aircraft that is not loaded is listed and installed', () async {
    final catalog = _Catalog();
    final repository = ChecklistLibraryRepositoryImpl(
      storage: storage,
      simulator: source,
      catalog: catalog,
    );
    final listed = (await repository.simulatorAircraft()).valueOrNull!.single;
    expect(listed.aircraftPath, 'jet.acf');
    expect(listed.categories, {AircraftCategory.generalAviation});
    expect((await repository.installListed(fakeJet)).isOk, isTrue);
    expect(catalog.asked, ['jet.acf']);
    expect((await repository.text(fakeJet.id)).valueOrNull, _file);
  });

  test('without a catalog nothing is listed', () async {
    expect((await create().simulatorAircraft()).isOk, isFalse);
    expect((await create().installListed(fakeJet)).isOk, isFalse);
  });
  test('a picked file is read, checked and installed', () async {
    final picker = _Picker();
    final repository = ChecklistLibraryRepositoryImpl(
      storage: storage,
      simulator: source,
      picker: picker,
    );
    expect((await repository.pickImport()).errorOrNull, isA<SourceCancelled>());
    PickedFile file(String text) =>
        (name: 'jet.txt', bytes: Uint8List.fromList(utf8.encode(text)));
    picker.result = Ok(file('nothing here'));
    expect((await repository.pickImport()).errorOrNull, isA<ParseFailure>());
    picker.result = Ok(file(_file));
    final found = (await repository.pickImport()).valueOrNull!.single;
    expect(found.fileName, 'jet.txt');
    expect(
      (await repository.installImported(fakeKit, found.text)).isOk,
      isTrue,
    );
    expect((await repository.text(fakeKit.id)).valueOrNull, _file);
  });
  test('the user\'s manufacturers are kept, renamed and guarded', () async {
    final first = create();
    const glider = AircraftCategory.glider;
    expect((await first.addManufacturer(glider, ' Schleicher ')).isOk, isTrue);
    for (final taken in ['schleicher', 'CESSNA', 'Boeing']) {
      final refused = await first.addManufacturer(glider, taken);
      expect(refused.errorOrNull, isA<NameTaken>(), reason: taken);
    }
    expect(
      (await first.renameManufacturer('Schleicher', 'Airbus')).errorOrNull,
      isA<NameTaken>(),
    );
    // A built-in name stays.
    await first.renameManufacturer('Cessna', 'Other maker');
    // A new maker on an install joins its category.
    await first.install(fakeKit.withManufacturer('Sonex'));
    expect((await first.renameManufacturer('Sonex', 'SONEX')).isOk, isTrue);

    final second = create();
    final lists = (await second.manufacturers()).valueOrNull!;
    expect(lists.of(glider), ['Schleicher']);
    expect(lists.of(AircraftCategory.experimental), contains('SONEX'));
    expect(lists.listed('Cessna'), 'Cessna');
    expect((await second.entries()).valueOrNull!.single.manufacturer, 'SONEX');

    await second.removeManufacturer('SONEX');
    expect((await second.manufacturers()).valueOrNull!.listed('SONEX'), isNull);
    expect((await second.entries()).valueOrNull!.single.manufacturer, 'SONEX');
  });

  test('a download is read like a picked file, and keeps its page', () async {
    final downloader = _Downloader();
    final repository = ChecklistLibraryRepositoryImpl(
      storage: storage,
      simulator: source,
      downloader: downloader,
    );
    final wanted = ChecklistDownload(
      url: Uri.parse('https://example.com/index.php?do=download'),
      userAgent: 'Browser',
      pageTitle: 'Some page',
    );
    expect((await repository.download(wanted)).errorOrNull?.message, 'no');

    downloader.result = Ok((
      name: '',
      bytes: Uint8List.fromList(utf8.encode(_file)),
    ));
    final found = (await repository.download(wanted)).valueOrNull!.single;
    expect(
      (found.fileName, found.title, downloader.agent),
      ('clist.txt', 'Some page', 'Browser'),
    );

    downloader.result = Ok((
      name: 'page.txt',
      bytes: Uint8List.fromList(utf8.encode('hello')),
    ));
    expect(
      (await repository.download(wanted)).errorOrNull,
      isA<ParseFailure>(),
    );
  });

  test('refiling keeps the id, and refuses a title another has', () async {
    final repository = create();
    await repository.install(fakeJet);
    await repository.install(fakeKit);

    final moved = await repository.refile(
      fakeJet.id,
      category: AircraftCategory.airliner,
      manufacturer: 'Acme',
      aircraft: ' Jet ',
    );
    expect(moved.valueOrNull?.id, fakeJet.id);
    expect(moved.valueOrNull?.title, 'Acme Jet');
    expect((await create().text(fakeJet.id)).valueOrNull, _file);
    expect(
      (await create().manufacturers()).valueOrNull!.isAdded('Acme'),
      isTrue,
    );

    final clash = await repository.refile(
      fakeJet.id,
      category: AircraftCategory.airliner,
      manufacturer: 'lancair',
      aircraft: 'legacy',
    );
    expect(clash.isOk, isFalse);
  });
}
