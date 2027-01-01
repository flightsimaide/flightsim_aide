import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/settings/settings_repository.dart';
import '../../../domain/models/settings/user_options.dart';
import '../../../domain/models/voice/fo_level.dart';

/// Holds the first officer's level (D-132) and keeps it in the
/// [SettingsRepository]. It is off until the user chooses.
class FirstOfficerCubit extends Cubit<FoLevel> {
  /// Creates the cubit from the options now in [settings] and follows later
  /// changes.
  FirstOfficerCubit({required SettingsRepository settings})
    : _settings = settings,
      super(settings.options.firstOfficer) {
    _sub = settings.optionsChanges.listen((o) {
      if (!isClosed) emit(o.firstOfficer);
    });
  }

  final SettingsRepository _settings;
  late final StreamSubscription<UserOptions> _sub;

  /// Chooses the level, and keeps it.
  Future<void> setLevel(FoLevel level) => _settings.update(
    (o) => o.set(UserOptions.firstOfficerOption, level.index),
  );

  @override
  Future<void> close() async {
    await _sub.cancel();
    return super.close();
  }
}
