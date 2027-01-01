import 'package:flightsim_aide/data/services/local/library_storage_service.dart';

/// A library document held in memory.
class MemoryLibraryStorageService implements LibraryStorageService {
  /// The stored document.
  String? document;

  @override
  Future<String?> read() async => document;

  @override
  Future<void> write(String value) async => document = value;
}
