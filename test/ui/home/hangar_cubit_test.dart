import 'package:flightsim_aide/domain/models/checklist/checklist.dart';
import 'package:flightsim_aide/domain/models/checklist/checklist_document.dart';
import 'package:flightsim_aide/domain/models/checklist/checklist_item.dart';
import 'package:flightsim_aide/domain/models/library/aircraft_category.dart';
import 'package:flightsim_aide/ui/home/cubit/hangar_cubit.dart';
import 'package:flightsim_aide/ui/home/cubit/hangar_state.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/fakes/repositories/fake_checklist_library_repository.dart';
import '../../../testing/fakes/repositories/fake_checklist_progress_repository.dart';
import '../../../testing/fakes/repositories/fake_checklist_repository.dart';

Checklist _list(String name, String title) => Checklist(
  name: name,
  title: title,
  items: const [
    ChecklistItem(ChecklistItemType.check, 'one'),
    ChecklistItem(ChecklistItemType.check, 'two'),
  ],
);

final _document = ChecklistDocument(
  checklists: [_list('a', 'Before start'), _list('b', 'Taxi')],
  warnings: const [],
  sourceName: 'jet.txt',
);

void main() {
  late FakeChecklistRepository checklists;
  late FakeChecklistProgressRepository progress;

  setUp(() {
    checklists = FakeChecklistRepository(current: _document);
    progress = FakeChecklistProgressRepository();
  });
  tearDown(() => checklists.dispose());

  Future<HangarCubit> create({bool withLibrary = true}) async {
    final cubit = HangarCubit(
      checklists: checklists,
      progress: progress,
      library: withLibrary
          ? FakeChecklistLibraryRepository(const [fakeJet, fakeKit])
          : null,
    );
    addTearDown(cubit.close);
    await pumpEventQueue();
    return cubit;
  }

  test('without a library nothing is installed or offered', () async {
    final cubit = await create(withLibrary: false);
    expect(cubit.state.entries, isEmpty);
    for (final filter in LibraryFilter.values) {
      expect(cubit.state.offers(filter), isFalse);
    }
  });

  test('without a document nothing is selected', () async {
    checklists = FakeChecklistRepository();
    final cubit = await create();
    expect(cubit.state.current, isNull);
  });

  test('selects the first incomplete checklist and follows ticks', () async {
    final cubit = await create();
    expect(cubit.state.current?.title, 'Before start');
    progress.toggle('a', 0);
    await pumpEventQueue();
    expect((cubit.state.current?.done, cubit.state.current?.total), (1, 2));
    progress.toggle('a', 1);
    await pumpEventQueue();
    expect(cubit.state.current?.title, 'Taxi');
  });

  test('refresh picks up the checklist opened last', () async {
    final cubit = await create();
    progress.setLastViewed('b');
    cubit.refresh();
    expect(cubit.state.current?.name, 'b');
  });

  test(
    'the filter, the search and the categories narrow the entries',
    () async {
      final cubit = await create();
      expect(cubit.state.inCategory(AircraftCategory.generalAviation), [
        fakeJet,
      ]);
      expect(cubit.state.inCategory(AircraftCategory.experimental), [fakeKit]);
      cubit.setFilter(LibraryFilter.downloaded);
      expect(cubit.state.filtered, [fakeKit]);
      cubit.setFilter(LibraryFilter.all);
      cubit.search('  bombard ');
      expect(cubit.state.matches, [fakeJet]);
    },
  );

  test('search ignores spaces and punctuation and knows type codes', () async {
    final cubit = await create();
    for (final query in ['cl 650', 'CL-650', 'cl60', '650 bombardier']) {
      cubit.search(query);
      expect(cubit.state.matches, [fakeJet], reason: query);
    }
    cubit.search('cl 850');
    expect(cubit.state.matches, isEmpty);
  });

  test('a manufacturer that is not listed still shows', () async {
    final cubit = await create();
    expect(
      cubit.state.manufacturersOf(AircraftCategory.generalAviation),
      containsAll(['Bombardier', 'Cirrus']),
    );
  });

  test('the add panel opens and closes', () async {
    final cubit = await create();
    cubit.toggleAdding();
    expect(cubit.state.adding, isTrue);
    cubit.toggleAdding();
    expect(cubit.state.adding, isFalse);
  });
}
