import 'package:equatable/equatable.dart';

/// A checklist file picked on the device, not installed yet.
class ImportedChecklist extends Equatable {
  /// Creates one.
  const ImportedChecklist({required this.fileName, required this.text});

  /// Its name; the path inside the zip when it came in one.
  final String fileName;

  /// The file's text.
  final String text;

  @override
  List<Object?> get props => [fileName, text];
}
