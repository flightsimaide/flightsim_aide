import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/settings/settings_repository.dart';
import '../../../domain/models/settings/user_options.dart';

/// Holds the "undo on untick" switch (D-113) and keeps it in the
/// [SettingsRepository]. State: whether it is on. It is off until the user
/// turns it on.
class ChecklistSettingsCubit extends Cubit<bool> {
  /// Creates the cubit from the options now in [settings] and follows later
  /// changes.
  ChecklistSettingsCubit({required SettingsRepository settings})
    : _settings = settings,
      super(settings.options.undoOnUntick) {
    _sub = settings.optionsChanges.listen((o) {
      if (!isClosed) emit(o.undoOnUntick);
    });
  }

  final SettingsRepository _settings;
  late final StreamSubscription<UserOptions> _sub;

  /// Turns undo on untick on or off, and keeps it.
  Future<void> setUndoOnUntick(bool on) =>
      _settings.update((o) => o.set(UserOptions.undoOnUntickOption, on));

  @override
  Future<void> close() async {
    await _sub.cancel();
    return super.close();
  }
}
