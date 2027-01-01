import 'dart:async';
import 'dart:convert';

import '../../../domain/models/library/aircraft_category.dart';
import '../../../domain/models/library/library_entry.dart';
import '../../../utils/app_exception.dart';
import '../../../utils/result.dart';
import '../../parsers/aircraft_workflow_parser.dart';
import '../../services/checklist/checklist_source_service.dart';
import '../../services/local/library_storage_service.dart';
import 'checklist_library_repository.dart';

const _version = 1;

typedef _Stored = ({LibraryEntry entry, String text});

/// [ChecklistLibraryRepository] over a [LibraryStorageService].
class ChecklistLibraryRepositoryImpl implements ChecklistLibraryRepository {
  /// Creates the repository; [simulator] supplies what is installed from it.
  ChecklistLibraryRepositoryImpl({
    required this._storage,
    required this._simulator,
    this._parser = const AircraftWorkflowParser(),
  });

  final LibraryStorageService _storage;
  final ChecklistSourceService _simulator;
  final AircraftWorkflowParser _parser;
  final _changes = StreamController<void>.broadcast();
  Map<String, _Stored>? _entries;
  String? _selected;
  Future<void> _writing = Future.value();

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<Result<List<LibraryEntry>>> entries() async {
    try {
      final stored = await _load();
      return Ok([for (final s in stored.values) s.entry]);
    } on Object catch (e) {
      return Error(SourceReadFailure('Could not read the library: $e'));
    }
  }

  @override
  Future<Result<LibraryEntry>> install(LibraryEntry entry) async {
    try {
      final raw = await _simulator.load();
      switch (raw) {
        case Error(:final error):
          return Error(error);
        case Ok(:final value):
          if (_parser.parse(value.text).checklists.isEmpty) {
            return Error(ParseFailure('No checklists found in the file'));
          }
          final stored = await _load();
          final kept = entry.withFavorite(
            stored[entry.id]?.entry.favorite ?? entry.favorite,
          );
          stored[entry.id] = (entry: kept, text: value.text);
          await _save();
          _changes.add(null);
          return Ok(kept);
      }
    } on Object catch (e) {
      return Error(SourceReadFailure('Could not install the checklist: $e'));
    }
  }

  @override
  Future<Result<void>> setFavorite(String id, bool favorite) async {
    try {
      final stored = await _load();
      final found = stored[id];
      if (found == null || found.entry.favorite == favorite) {
        return const Ok(null);
      }
      stored[id] = (
        entry: found.entry.withFavorite(favorite),
        text: found.text,
      );
      await _save();
      _changes.add(null);
      return const Ok(null);
    } on Object catch (e) {
      return Error(SourceReadFailure('Could not save the favorite: $e'));
    }
  }

  @override
  Future<Result<void>> remove(String id) async {
    try {
      if ((await _load()).remove(id) == null) return const Ok(null);
      if (_selected == id) _selected = null;
      await _save();
      _changes.add(null);
      return const Ok(null);
    } on Object catch (e) {
      return Error(SourceReadFailure('Could not remove the checklist: $e'));
    }
  }

  @override
  Future<Result<String>> text(String id) async {
    try {
      final stored = (await _load())[id];
      if (stored == null) {
        return Error(SourceReadFailure('This checklist is not installed'));
      }
      return Ok(stored.text);
    } on Object catch (e) {
      return Error(SourceReadFailure('Could not read the checklist: $e'));
    }
  }

  @override
  Future<String?> selectedId() async {
    try {
      await _load();
    } on Object {
      return null;
    }
    return _selected;
  }

  @override
  Future<void> select(String id) async {
    try {
      final stored = await _load();
      if (_selected == id || !stored.containsKey(id)) return;
      _selected = id;
      await _save();
    } on Object {
      // Not remembering which was open costs a tap at the next start.
    }
  }

  Future<Map<String, _Stored>> _load() async {
    final loaded = _entries;
    if (loaded != null) return loaded;
    final document = await _storage.read();
    final result = <String, _Stored>{};
    if (document != null) {
      final json = jsonDecode(document);
      if (json is! Map<String, Object?> || json['version'] != _version) {
        // Never overwrite a library this version cannot read.
        throw const FormatException('unknown library format');
      }
      _selected = json['selected'] as String?;
      for (final item in json['entries']! as List<Object?>) {
        final map = item! as Map<String, Object?>;
        final entry = LibraryEntry(
          id: map['id']! as String,
          aircraft: map['aircraft']! as String,
          manufacturer: map['manufacturer']! as String,
          category:
              AircraftCategory.values.asNameMap()[map['category']] ??
              AircraftCategory.other,
          source:
              LibrarySource.values.asNameMap()[map['source']] ??
              LibrarySource.downloaded,
          code: map['code'] as String? ?? '',
          aircraftPath: map['aircraftPath'] as String? ?? '',
          checklistModified: map['checklistModified'] as int?,
          checklistSize: map['checklistSize'] as int?,
          favorite: map['favorite'] as bool? ?? false,
        );
        result[entry.id] = (entry: entry, text: map['text']! as String);
      }
    }
    return _entries ??= result;
  }

  /// Writes follow one another, so an older one never lands last.
  Future<void> _save() {
    final document = jsonEncode({
      'version': _version,
      'selected': _selected,
      'entries': [
        for (final s in _entries!.values)
          {
            'id': s.entry.id,
            'aircraft': s.entry.aircraft,
            'manufacturer': s.entry.manufacturer,
            'category': s.entry.category.name,
            'source': s.entry.source.name,
            'code': s.entry.code,
            'aircraftPath': s.entry.aircraftPath,
            'checklistModified': s.entry.checklistModified,
            'checklistSize': s.entry.checklistSize,
            'favorite': s.entry.favorite,
            'text': s.text,
          },
      ],
    });
    final next = _writing.then((_) => _storage.write(document));
    _writing = next.catchError((Object _) {});
    return next;
  }
}
