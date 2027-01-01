import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/settings/settings_repository.dart';
import '../../../domain/models/settings/user_options.dart';

/// The two switches of the Checklists page.
class ChecklistSettings extends Equatable {
  /// Creates the state.
  const ChecklistSettings({
    required this.undoOnUntick,
    required this.showTrainingText,
    required this.expandedDetails,
    required this.markHidden,
    required this.markCaret,
    required this.allowToggle,
  });

  /// Reads the two switches from [options].
  factory ChecklistSettings.of(UserOptions options) => ChecklistSettings(
    undoOnUntick: options.undoOnUntick,
    showTrainingText: options.showTrainingText,
    expandedDetails: options.expandedDetails,
    markHidden: options.expandedMarkHidden,
    markCaret: options.expandedMarkCaret,
    allowToggle: options.expandedAllowToggle,
  );

  /// Unticking an item puts back what the sim changed (D-113).
  final bool undoOnUntick;

  /// A checklist opens with the training text shown.
  final bool showTrainingText;

  /// Expanded details are available (off: left out of every checklist).
  final bool expandedDetails;

  /// The "Expanded details" mark is left off the rows.
  final bool markHidden;

  /// The mark is only the arrow, not the full button.
  final bool markCaret;

  /// Shown expanded details can be hidden again.
  final bool allowToggle;

  @override
  List<Object?> get props => [
    undoOnUntick,
    showTrainingText,
    expandedDetails,
    markHidden,
    markCaret,
    allowToggle,
  ];
}

/// Holds the switches of the Checklists page ("undo on untick", D-113, and
/// "show training text") and keeps them in the [SettingsRepository]. Both are
/// off until the user turns them on.
class ChecklistSettingsCubit extends Cubit<ChecklistSettings> {
  /// Creates the cubit from the options now in [settings] and follows later
  /// changes.
  ChecklistSettingsCubit({required SettingsRepository settings})
    : _settings = settings,
      super(ChecklistSettings.of(settings.options)) {
    _sub = settings.optionsChanges.listen((o) {
      if (!isClosed) emit(ChecklistSettings.of(o));
    });
  }

  final SettingsRepository _settings;
  late final StreamSubscription<UserOptions> _sub;

  /// Turns undo on untick on or off, and keeps it.
  Future<void> setUndoOnUntick(bool on) =>
      _settings.update((o) => o.set(UserOptions.undoOnUntickOption, on));

  /// Turns "show training text" on or off, and keeps it.
  Future<void> setShowTrainingText(bool on) =>
      _settings.update((o) => o.set(UserOptions.showTrainingTextOption, on));

  /// Turns expanded details on or off, and keeps it.
  Future<void> setExpandedDetails(bool on) =>
      _settings.update((o) => o.set(UserOptions.expandedDetailsOption, on));

  /// Allows (true) or forbids (false) hiding shown expanded details, and keeps
  /// it.
  Future<void> setAllowToggle(bool on) =>
      _settings.update((o) => o.set(UserOptions.expandedAllowToggleOption, on));

  /// Hides or shows the "Expanded details" mark, and keeps it.
  Future<void> setMarkHidden(bool hidden) => _settings.update(
    (o) => o.set(UserOptions.expandedMarkHiddenOption, hidden),
  );

  /// Chooses the arrow only (true) or the full button (false), and keeps it.
  Future<void> setMarkCaret(bool caret) => _settings.update(
    (o) => o.set(UserOptions.expandedMarkCaretOption, caret),
  );

  @override
  Future<void> close() async {
    await _sub.cancel();
    return super.close();
  }
}
