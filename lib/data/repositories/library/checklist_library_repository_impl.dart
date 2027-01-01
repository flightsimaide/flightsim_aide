import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../../domain/models/aircraft/aircraft_identity.dart';
import '../../../domain/models/library/aircraft_category.dart';
import '../../../domain/models/library/checklist_download.dart';
import '../../../domain/models/library/imported_checklist.dart';
import '../../../domain/models/library/library_entry.dart';
import '../../../domain/models/library/manufacturer_lists.dart';
import '../../../utils/app_exception.dart';
import '../../../utils/result.dart';
import '../../parsers/aircraft_workflow_parser.dart';
import '../../parsers/checklist_archive.dart';
import '../../services/checklist/aircraft_catalog_service.dart';
import '../../services/checklist/checklist_download_service.dart';
import '../../services/checklist/checklist_source_service.dart';
import '../../services/local/checklist_file_service.dart';
import '../../services/local/library_storage_service.dart';
import '../flight_sim/aircraft_identity_mapper.dart';
import 'checklist_library_repository.dart';

const _version = 1;

typedef _Stored = ({LibraryEntry entry, String text});

/// [ChecklistLibraryRepository] over a [LibraryStorageService].
class ChecklistLibraryRepositoryImpl implements ChecklistLibraryRepository {
  /// Creates the repository; [simulator] supplies what is installed from it.
  ChecklistLibraryRepositoryImpl({
    required this._storage,
    required this._simulator,
    this._catalog,
    this._picker,
    this._downloader,
    this._parser = const AircraftWorkflowParser(),
  });

  final LibraryStorageService _storage;
  final ChecklistSourceService _simulator;
  final AircraftCatalogService? _catalog;
  final ChecklistFileService? _picker;
  final ChecklistDownloadService? _downloader;
  final AircraftWorkflowParser _parser;
  final _changes = StreamController<void>.broadcast();
  Map<String, _Stored>? _entries;
  String? _selected;
  var _lists = const ManufacturerLists();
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
  Future<Result<LibraryEntry>> install(LibraryEntry entry) =>
      _store(entry, () async {
        final raw = await _simulator.load();
        return switch (raw) {
          Error(:final error) => Error(error),
          Ok(:final value) => Ok(value.text),
        };
      });

  @override
  Future<Result<List<AircraftIdentity>>> simulatorAircraft() async {
    final catalog = _catalog;
    if (catalog == null) return Error(PluginNotDetected());
    try {
      final listed = await catalog.aircraft();
      return switch (listed) {
        Error(:final error) => Error(error),
        Ok(:final value) => Ok([for (final a in value) aircraftIdentity(a)]),
      };
    } on Object catch (e) {
      return Error(SourceReadFailure('Could not list the aircraft: $e'));
    }
  }

  @override
  Future<Result<LibraryEntry>> installListed(LibraryEntry entry) async {
    final catalog = _catalog;
    if (catalog == null) return Error(PluginNotDetected());
    return _store(entry, () => catalog.checklist(entry.aircraftPath));
  }

  @override
  Future<Result<List<ImportedChecklist>>> pickImport() async {
    final picker = _picker;
    if (picker == null) {
      return Error(SourceReadFailure('Files cannot be picked here'));
    }
    try {
      switch (await picker.pick()) {
        case Error(:final error):
          return Error(error);
        case Ok(:final value):
          return _checklistsIn(value.name, value.bytes);
      }
    } on Object catch (e) {
      return Error(SourceReadFailure('Could not read the file: $e'));
    }
  }

  @override
  Future<Result<List<ImportedChecklist>>> download(
    ChecklistDownload wanted,
  ) async {
    final downloader = _downloader;
    if (downloader == null) {
      return Error(SourceReadFailure('Files cannot be downloaded here'));
    }
    try {
      switch (await downloader.fetch(wanted.url, userAgent: wanted.userAgent)) {
        case Error(:final error):
          return Error(error);
        case Ok(:final value):
          final name = [
            wanted.suggestedName,
            value.name,
            // Says nothing about the aircraft, so the page's title will.
            'clist.txt',
          ].firstWhere((n) => n.isNotEmpty);
          return _checklistsIn(name, value.bytes, title: wanted.pageTitle);
      }
    } on Object catch (e) {
      return Error(SourceReadFailure('The download failed: $e'));
    }
  }

  /// The checklist files in the file called [name]: at least one.
  Result<List<ImportedChecklist>> _checklistsIn(
    String name,
    Uint8List bytes, {
    String title = '',
  }) {
    final found = [
      for (final file in textFilesIn(name, bytes))
        if (_parser.parse(file.text).checklists.isNotEmpty)
          ImportedChecklist(
            fileName: file.fileName,
            text: file.text,
            title: title,
          ),
    ];
    if (found.isEmpty) {
      return Error(ParseFailure('No checklist found in $name'));
    }
    return Ok(found);
  }

  @override
  Future<Result<LibraryEntry>> installImported(
    LibraryEntry entry,
    String text,
  ) => _store(entry, () async => Ok(text));

  Future<Result<LibraryEntry>> _store(
    LibraryEntry entry,
    Future<Result<String>> Function() fetch,
  ) async {
    try {
      switch (await fetch()) {
        case Error(:final error):
          return Error(error);
        case Ok(:final value):
          if (_parser.parse(value).checklists.isEmpty) {
            return Error(ParseFailure('No checklists found in the file'));
          }
          final stored = await _load();
          // A listed maker keeps the list's spelling; a new one joins the
          // category it was filed under.
          final maker = entry.manufacturer.trim();
          final listed = _lists.listed(maker);
          if (maker.isNotEmpty && listed == null) {
            _lists = _lists.adding(entry.category, maker);
          }
          final kept = entry
              .withManufacturer(listed ?? maker)
              .withFavorite(stored[entry.id]?.entry.favorite ?? entry.favorite);
          stored[entry.id] = (entry: kept, text: value);
          await _save();
          _changes.add(null);
          return Ok(kept);
      }
    } on Object catch (e) {
      return Error(SourceReadFailure('Could not install the checklist: $e'));
    }
  }

  @override
  Future<Result<ManufacturerLists>> manufacturers() async {
    try {
      await _load();
      return Ok(_lists);
    } on Object catch (e) {
      return Error(SourceReadFailure('Could not read the library: $e'));
    }
  }

  @override
  Future<Result<void>> addManufacturer(
    AircraftCategory category,
    String name,
  ) => _changeLists((stored) {
    final wanted = name.trim();
    if (wanted.isEmpty) return null;
    final taken = _lists.listed(wanted);
    if (taken != null) {
      return NameTaken(taken, _lists.categoriesOf(taken).first.label);
    }
    _lists = _lists.adding(category, wanted);
    return null;
  });

  @override
  Future<Result<void>> renameManufacturer(String from, String to) =>
      _changeLists((stored) {
        final wanted = to.trim();
        if (wanted.isEmpty || !_lists.isAdded(from)) return null;
        final taken = _lists.listed(wanted);
        // Only its capitals may change.
        if (taken != null && taken != from) {
          return NameTaken(taken, _lists.categoriesOf(taken).first.label);
        }
        _lists = _lists.renaming(from, wanted);
        for (final MapEntry(:key, :value) in stored.entries.toList()) {
          if (value.entry.manufacturer == from) {
            stored[key] = (
              entry: value.entry.withManufacturer(wanted),
              text: value.text,
            );
          }
        }
        return null;
      });

  @override
  Future<Result<void>> removeManufacturer(String name) => _changeLists((_) {
    _lists = _lists.removing(name);
    return null;
  });

  /// Runs [change] and saves, unless it answers with a refusal.
  Future<Result<void>> _changeLists(
    AppException? Function(Map<String, _Stored>) change,
  ) async {
    try {
      final refused = change(await _load());
      if (refused != null) return Error(refused);
      await _save();
      _changes.add(null);
      return const Ok(null);
    } on Object catch (e) {
      return Error(SourceReadFailure('Could not save the manufacturers: $e'));
    }
  }

  @override
  Future<Result<LibraryEntry>> refile(
    String id, {
    required AircraftCategory category,
    required String manufacturer,
    required String aircraft,
  }) async {
    try {
      final stored = await _load();
      final found = stored[id];
      if (found == null) {
        return Error(SourceReadFailure('This checklist is not installed'));
      }
      final name = aircraft.trim();
      if (name.isEmpty) return Error(SourceReadFailure('Give it a name'));
      final maker = manufacturer.trim();
      final listed = _lists.listed(maker);
      final entry = found.entry.filed(
        category: category,
        manufacturer: listed ?? maker,
        aircraft: name,
      );
      final title = entry.title.toLowerCase();
      if (stored.values.any(
        (s) => s.entry.id != id && s.entry.title.toLowerCase() == title,
      )) {
        return Error(SourceReadFailure('${entry.title} is already installed'));
      }
      if (entry == found.entry) return Ok(entry);
      if (maker.isNotEmpty && listed == null) {
        _lists = _lists.adding(category, maker);
      }
      stored[id] = (entry: entry, text: found.text);
      await _save();
      _changes.add(null);
      return Ok(entry);
    } on Object catch (e) {
      return Error(SourceReadFailure('Could not save the checklist: $e'));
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
      final makers = json['manufacturers'] as Map<String, Object?>? ?? {};
      _lists = ManufacturerLists({
        for (final c in AircraftCategory.values)
          if (makers[c.name] case final List<Object?> names)
            c: names.whereType<String>().toList(),
      });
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
      'manufacturers': {
        for (final MapEntry(:key, :value) in _lists.added.entries)
          key.name: value,
      },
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
