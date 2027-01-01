import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Keeps the installed checklists as one text document.
abstract class LibraryStorageService {
  /// The stored document, or null when there is none.
  Future<String?> read();

  /// Replaces the stored document.
  Future<void> write(String document);
}

/// [LibraryStorageService] with a `library.json` file.
class FileLibraryStorageService implements LibraryStorageService {
  /// Creates a store in [directory], which is created on the first write.
  FileLibraryStorageService(Directory directory)
    : _resolve = (() async => directory);

  /// A store in the app's support directory.
  FileLibraryStorageService.inApplicationSupport()
    : _resolve = getApplicationSupportDirectory;

  final Future<Directory> Function() _resolve;

  Future<File> _file() async =>
      File('${(await _resolve()).path}${Platform.pathSeparator}library.json');

  @override
  Future<String?> read() async {
    final file = await _file();
    return await file.exists() ? file.readAsString() : null;
  }

  @override
  Future<void> write(String document) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    // Written aside and renamed, so a cut-off write loses nothing.
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(document, flush: true);
    await temp.rename(file.path);
  }
}
