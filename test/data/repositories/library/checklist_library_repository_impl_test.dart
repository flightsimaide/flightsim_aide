import 'dart:io';

import 'package:flightsim_aide/data/repositories/library/checklist_library_repository_impl.dart';
import 'package:flightsim_aide/data/services/checklist/checklist_source_service.dart';
import 'package:flightsim_aide/data/services/checklist/model/raw_checklist_document.dart';
import 'package:flightsim_aide/data/services/local/library_storage_service.dart';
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
}
