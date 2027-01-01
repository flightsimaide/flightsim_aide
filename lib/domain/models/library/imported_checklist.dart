import 'package:equatable/equatable.dart';

/// A checklist file picked on the device or downloaded, not installed yet.
class ImportedChecklist extends Equatable {
  /// Creates one.
  const ImportedChecklist({
    required this.fileName,
    required this.text,
    this.title = '',
  });

  /// Its name; the path inside the zip when it came in one.
  final String fileName;

  /// The file's text.
  final String text;

  /// The title of the page it was downloaded from, or empty.
  final String title;

  @override
  List<Object?> get props => [fileName, text, title];
}
