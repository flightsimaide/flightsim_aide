import '../../../domain/models/library/library_entry.dart';
import '../../../utils/result.dart';

/// The checklists installed on this device (D-120).
abstract class ChecklistLibraryRepository {
  /// The installed checklists.
  Future<Result<List<LibraryEntry>>> entries();
}
