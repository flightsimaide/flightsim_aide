import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/library/checklist_library_repository.dart';
import '../../../domain/models/library/aircraft_category.dart';
import '../../../domain/models/library/manufacturer_lists.dart';
import '../../../utils/result.dart';

/// The Settings page of manufacturers.
class ManufacturersCubit extends Cubit<ManufacturerLists> {
  /// Creates the cubit and reads the lists.
  ManufacturersCubit(this._library) : super(const ManufacturerLists()) {
    _subscription = _library.changes.listen((_) => _load());
    unawaited(_load());
  }

  final ChecklistLibraryRepository _library;
  late final StreamSubscription<void> _subscription;

  Future<void> _load() async {
    final read = (await _library.manufacturers()).valueOrNull;
    if (read != null && !isClosed) emit(read);
  }

  /// Adds [name] to [category]. Returns why not, or null.
  Future<String?> add(AircraftCategory category, String name) =>
      _done(_library.addManufacturer(category, name));

  /// Renames one the user added. Returns why not, or null.
  Future<String?> rename(String from, String to) =>
      _done(_library.renameManufacturer(from, to));

  /// Removes one the user added. Returns why not, or null.
  Future<String?> remove(String name) =>
      _done(_library.removeManufacturer(name));

  Future<String?> _done(Future<Result<void>> change) async {
    final result = await change;
    await _load();
    return switch (result) {
      Error(:final error) => error.message,
      Ok() => null,
    };
  }

  @override
  Future<void> close() async {
    await _subscription.cancel();
    return super.close();
  }
}
