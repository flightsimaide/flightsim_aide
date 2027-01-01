import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/checklist/checklist_progress_repository.dart';
import '../../../data/repositories/checklist/checklist_repository.dart';
import '../../../data/repositories/library/checklist_library_repository.dart';
import '../../../domain/models/checklist/checklist_sequence.dart';
import '../../../domain/models/library/aircraft_category.dart';
import '../../../domain/models/library/library_entry.dart';
import '../../../utils/result.dart';
import 'hangar_state.dart';

/// The home page's library and selected checklist.
class HangarCubit extends Cubit<HangarState> {
  /// Creates the cubit. Without a [library] nothing is installed.
  HangarCubit({
    required this._checklists,
    required this._progress,
    this._library,
  }) : super(const HangarState()) {
    _subscriptions
      ..add(_checklists.changes.listen((_) => refresh()))
      ..add(_progress.progress.listen((_) => refresh()));
    final library = _library;
    if (library != null) {
      _subscriptions.add(library.changes.listen((_) => _loadEntries()));
    }
    refresh();
    unawaited(_loadEntries());
  }

  final ChecklistRepository _checklists;
  final ChecklistProgressRepository _progress;
  final ChecklistLibraryRepository? _library;
  final _subscriptions = <StreamSubscription<Object?>>[];

  Future<void> _loadEntries() async {
    final result = await _library?.entries();
    if (result == null) return;
    if (isClosed) return;
    final lists = (await _library?.manufacturers())?.valueOrNull;
    if (isClosed) return;
    if (result case Ok(:final value)) {
      emit(state.copyWith(entries: value, lists: lists));
    }
  }

  /// Reads the selected checklist again: the one opened last, else the first
  /// that is not complete. Call it too when the home page comes back into
  /// view, as opening a checklist announces nothing.
  void refresh() {
    if (isClosed) return;
    emit(state.copyWith(current: _current(), setCurrent: true));
  }

  CurrentChecklist? _current() {
    final document = _checklists.current;
    if (document == null || document.checklists.isEmpty) return null;
    final ordered = ChecklistSequence(document.checklists).ordered;
    final progress = _progress.current;
    final last = _progress.lastViewed;
    final checklist = ordered.firstWhere(
      (c) => c.name == last,
      orElse: () => ordered.firstWhere(
        (c) => !progress.isComplete(c),
        orElse: () => ordered.first,
      ),
    );
    final counts = progress.countsFor(checklist);
    return CurrentChecklist(
      name: checklist.name,
      title: checklist.title,
      done: counts.done,
      total: counts.total,
      sourceName: document.sourceName,
    );
  }

  /// Removes the installed checklist called [id].
  Future<void> remove(String id) async {
    // At once: a swiped row may not be built again.
    emit(
      state.copyWith(
        entries: [
          for (final e in state.entries)
            if (e.id != id) e,
        ],
      ),
    );
    await _library?.remove(id);
  }

  /// Lists and names [entry] anew.
  Future<Result<LibraryEntry>?> refile(
    LibraryEntry entry, {
    AircraftCategory? category,
    String? manufacturer,
    String? aircraft,
  }) async => _library?.refile(
    entry.id,
    category: category ?? entry.category,
    manufacturer: manufacturer ?? entry.manufacturer,
    aircraft: aircraft ?? entry.aircraft,
  );

  /// Renames a manufacturer the user added; why not, when it is refused.
  Future<String?> renameManufacturer(String from, String to) async =>
      switch (await _library?.renameManufacturer(from, to)) {
        Error(:final error) => error.message,
        _ => null,
      };

  /// Picks a tab.
  void setTab(HangarTab tab) => emit(state.copyWith(tab: tab));

  /// Stars or unstars [entry]. The tab stays, so that the last star going
  /// does not move the page.
  Future<void> toggleFavorite(LibraryEntry entry) async {
    emit(state.copyWith(tab: state.shownTab));
    await _library?.setFavorite(entry.id, !entry.favorite);
  }

  /// Empties the search dialog.
  void resetSearch() =>
      emit(state.copyWith(filter: LibraryFilter.all, query: ''));

  /// Picks a radio.
  void setFilter(LibraryFilter filter) => emit(state.copyWith(filter: filter));

  /// Sets the search text.
  void search(String query) => emit(state.copyWith(query: query));

  @override
  Future<void> close() async {
    for (final s in _subscriptions) {
      await s.cancel();
    }
    return super.close();
  }
}
