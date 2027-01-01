import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:path_provider/path_provider.dart';

import '../../../utils/app_exception.dart';
import '../../../utils/result.dart';

/// A file the user picked on the device.
typedef PickedFile = ({String name, Uint8List bytes});

/// The device's file picker.
abstract class ChecklistFileService {
  /// The picked file; [SourceCancelled] when the user picks none.
  Future<Result<PickedFile>> pick();
}

// A zip of checklists is far below this.
const _maxBytes = 20 * 1024 * 1024;

const _types = XTypeGroup(
  label: 'Checklists',
  extensions: ['txt', 'zip'],
  mimeTypes: ['text/plain', 'application/zip', 'application/x-zip-compressed'],
  uniformTypeIdentifiers: ['public.plain-text', 'public.zip-archive'],
);

// Android's name for the shared Download folder. The picker treats it as a
// hint and may open elsewhere; Android below 8 ignores it.
const _androidDownloads =
    'content://com.android.externalstorage.documents/document/primary%3ADownload';

/// Where the picker should open, or null for where the system likes.
Future<String?> _downloads() async {
  if (Platform.isAndroid) return _androidDownloads;
  // iOS has no folder to name.
  if (Platform.isIOS) return null;
  try {
    return (await getDownloadsDirectory())?.path;
  } on Object {
    return null;
  }
}

/// [ChecklistFileService] over the system's picker.
class DeviceChecklistFileService implements ChecklistFileService {
  @override
  Future<Result<PickedFile>> pick() async {
    try {
      final file = await openFile(
        acceptedTypeGroups: const [_types],
        initialDirectory: await _downloads(),
      );
      if (file == null) return Error(SourceCancelled());
      if (await file.length() > _maxBytes) {
        return Error(SourceReadFailure('The file is too large'));
      }
      return Ok((name: file.name, bytes: await file.readAsBytes()));
    } on Object catch (e) {
      return Error(SourceReadFailure('Could not read the file: $e'));
    }
  }
}
