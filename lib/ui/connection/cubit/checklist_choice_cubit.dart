import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/checklist/checklist_choice_repository.dart';
import '../../../domain/models/aircraft/checklist_choices.dart';
import '../../../utils/app_exception.dart';
import '../../../utils/result.dart';

/// What the choose-a-checklist dialog shows.
sealed class ChecklistChoiceState extends Equatable {
  const ChecklistChoiceState();

  @override
  List<Object?> get props => [];
}

/// Asking the plugin for the list.
final class ChoiceLoading extends ChecklistChoiceState {
  /// Creates the state.
  const ChoiceLoading();
}

/// The list is here; the person picks one or none.
final class ChoiceReady extends ChecklistChoiceState {
  /// Creates the state.
  const ChoiceReady(this.choices);

  /// What can be picked, and for which aircraft title.
  final ChecklistChoices choices;

  @override
  List<Object?> get props => [choices];
}

/// A pick is being saved.
final class ChoiceSaving extends ChecklistChoiceState {
  /// Creates the state.
  const ChoiceSaving(this.choices, this.name);

  /// The list that was shown.
  final ChecklistChoices choices;

  /// The checklist being saved; none when the person's pick is taken back.
  final String? name;

  @override
  List<Object?> get props => [choices, name];
}

/// The pick is saved; the dialog can close.
final class ChoiceSaved extends ChecklistChoiceState {
  /// Creates the state.
  const ChoiceSaved();
}

/// The list or the pick failed.
final class ChoiceFailed extends ChecklistChoiceState {
  /// Creates the state. [choices] is the list to go back to, if one was shown.
  const ChoiceFailed(this.message, {this.choices});

  /// What to tell the person.
  final String message;

  /// The list that was on screen, or null when the list itself failed.
  final ChecklistChoices? choices;

  @override
  List<Object?> get props => [message, choices];
}

/// Loads the checklists the person can pick from and saves the pick (D-90).
class ChecklistChoiceCubit extends Cubit<ChecklistChoiceState> {
  /// Creates the cubit.
  ChecklistChoiceCubit(this._repository, {this.onSaved})
    : super(const ChoiceLoading());

  final ChecklistChoiceRepository _repository;

  /// Called when a pick is sent, before the answer: the new checklist reaches
  /// the app while the request is still open, and must count as the person's.
  final void Function()? onSaved;

  /// Asks for the list.
  Future<void> load() async {
    emit(const ChoiceLoading());
    final result = await _repository.choices();
    if (isClosed) return;
    switch (result) {
      case Ok(:final value):
        emit(ChoiceReady(value));
      case Error(:final error):
        emit(ChoiceFailed(_text(error)));
    }
  }

  /// Saves the pick of [name] for the loaded aircraft; with [remember] false
  /// it is only used until the aircraft loads again.
  Future<void> choose(String? name, {bool remember = true}) async {
    final shown = switch (state) {
      ChoiceReady(:final choices) => choices,
      ChoiceFailed(:final choices) => choices,
      _ => null,
    };
    if (shown == null) return;
    emit(ChoiceSaving(shown, name));
    onSaved?.call();
    final result = await _repository.choose(name, remember: remember);
    if (isClosed) return;
    switch (result) {
      case Ok():
        emit(const ChoiceSaved());
      case Error(:final error):
        emit(ChoiceFailed(_text(error), choices: shown));
    }
  }

  static String _text(AppException error) => switch (error) {
    PluginUnreachable() => 'The simulator is not answering. Try again.',
    PluginNotDetected() => 'The simulator is not connected.',
    _ => 'The checklist could not be saved. Try again.',
  };
}
