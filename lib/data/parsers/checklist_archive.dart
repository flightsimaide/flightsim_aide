import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../domain/models/library/imported_checklist.dart';
import '../../utils/text_decoding.dart';

// The plugin's own limit for one checklist file.
const _maxText = 2 * 1024 * 1024;
const _maxFiles = 200;

/// The text files in the picked file: itself, or the `.txt` files of a zip.
/// A file over 2 MB is left out. Throws on a zip that cannot be read.
List<ImportedChecklist> textFilesIn(String name, Uint8List bytes) {
  final zipped =
      bytes.length > 3 &&
      bytes[0] == 0x50 &&
      bytes[1] == 0x4b &&
      bytes[2] == 0x03 &&
      bytes[3] == 0x04;
  if (!zipped) {
    return [
      if (bytes.length <= _maxText)
        ImportedChecklist(fileName: name, text: decodeChecklistText(bytes)),
    ];
  }
  final found = <ImportedChecklist>[];
  for (final file in ZipDecoder().decodeBytes(bytes)) {
    final path = file.name;
    // The size is checked before the file is unpacked.
    if (!file.isFile ||
        !path.toLowerCase().endsWith('.txt') ||
        path.startsWith('__MACOSX/') ||
        file.size > _maxText) {
      continue;
    }
    found.add(
      ImportedChecklist(
        fileName: path,
        text: decodeChecklistText(file.content),
      ),
    );
    if (found.length == _maxFiles) break;
  }
  return found..sort((a, b) => a.fileName.compareTo(b.fileName));
}
