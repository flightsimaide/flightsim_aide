import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/checklist/checklist_choice_repository.dart';
import '../../../domain/models/aircraft/checklist_choices.dart';
import '../../core/themes/status_colors.dart';
import '../cubit/checklist_choice_cubit.dart';
import '../cubit/connection_cubit.dart';

/// The title of the dialog.
const checklistChoiceTitle = 'Select a checklist';

/// The label of the button that opens the dialog.
const selectChecklistLabel = 'Select checklist';

/// The button that closes the dialog without a pick.
const checklistChoiceCancel = 'Cancel';

/// The title of the question asked before a pick is saved.
const checklistChoiceWarningTitle = 'Warning';

/// What the question says.
const checklistChoiceWarning =
    'The selected checklist will now be the default checklist for this '
    'aircraft.';

/// The button that saves the pick.
const checklistChoiceContinue = 'Continue';

/// What the dialog says above the list. With [noMatch] no checklist matched
/// [title]; without it the person is changing the checklist of an aircraft
/// that has one. The folder is where the companion keeps the checklist files
/// on the simulator's PC; [folder] is empty when it did not say.
String choiceIntro(String title, {String folder = '', bool noMatch = true}) {
  final aircraft = title.isEmpty ? 'this aircraft' : title;
  final first = noMatch
      ? 'No checklist match for $aircraft.'
      : 'Select the checklist for $aircraft.';
  final where = folder.isEmpty ? 'flightsimaide-checklists' : folder;
  return '$first\nAvailable checklists in $where:';
}

/// Opens the dialog that lists the checklists for the loaded aircraft. Needs a
/// [ChecklistChoiceRepository] above [context]. Closes itself after a pick.
/// Set [noMatch] when no checklist matched the aircraft.
Future<void> showChecklistChoiceDialog(
  BuildContext context, {
  bool noMatch = true,
}) {
  final repository = context.read<ChecklistChoiceRepository>();
  // A pick replaces the checklist on screen without a question.
  void Function()? onSaved;
  try {
    onSaved = context.read<ConnectionCubit>().markChecklistChosen;
  } on ProviderNotFoundException {
    onSaved = null;
  }
  return showDialog<void>(
    context: context,
    builder: (_) => BlocProvider(
      create: (_) => ChecklistChoiceCubit(repository, onSaved: onSaved)..load(),
      child: ChecklistChoiceDialog(noMatch: noMatch),
    ),
  );
}

/// Asks whether the pick should really become the aircraft's checklist.
/// Returns true for Continue.
Future<bool> confirmChecklistChoice(BuildContext context) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) {
      final theme = Theme.of(context);
      final caution =
          theme.extension<StatusColors>()?.caution ?? theme.colorScheme.primary;
      return AlertDialog(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ExcludeSemantics(
              child: Icon(Icons.warning, size: 24, color: caution),
            ),
            const SizedBox(width: 12),
            Text(
              checklistChoiceWarningTitle,
              style: theme.textTheme.titleLarge?.copyWith(color: caution),
            ),
          ],
        ),
        content: const Text(
          checklistChoiceWarning,
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(checklistChoiceCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(checklistChoiceContinue),
          ),
        ],
      );
    },
  );
  return answer ?? false;
}

/// Lists the checklists that exist, without the one in use; the person taps the
/// one to use, or cancels. When no checklist matched the aircraft a pick is
/// confirmed and saved for that aircraft's title, so the question is not asked
/// again (D-90). The checklist in use is not on the list; any pick asks first and then
/// becomes the default for the aircraft (D-93).
class ChecklistChoiceDialog extends StatelessWidget {
  /// Creates the dialog. Needs a [ChecklistChoiceCubit] above it.
  const ChecklistChoiceDialog({this.noMatch = true, super.key});

  /// Whether no checklist matched the aircraft (the list is a way out), or the
  /// aircraft has one and the person is changing it.
  final bool noMatch;

  Future<void> _pick(BuildContext context, String name) async {
    final cubit = context.read<ChecklistChoiceCubit>();
    final choices = cubit.state is ChoiceReady
        ? (cubit.state as ChoiceReady).choices
        : null;
    if (choices != null && name == choices.system) {
      // The simulator's own match: no question, the person's pick goes.
      await cubit.choose(null);
      return;
    }
    final sure = await confirmChecklistChoice(context);
    if (sure) await cubit.choose(name);
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<ChecklistChoiceCubit, ChecklistChoiceState>(
      listener: (context, state) {
        if (state is ChoiceSaved) {
          // Close this dialog's own route: another dialog (for example Aircraft
          // changed) may have opened above it while the pick was saved.
          final route = ModalRoute.of(context);
          if (route != null && route.isActive) {
            Navigator.of(context).removeRoute(route);
          }
        }
      },
      builder: (context, state) {
        final theme = Theme.of(context);
        final choices = switch (state) {
          ChoiceReady(:final choices) => choices,
          ChoiceSaving(:final choices) => choices,
          ChoiceFailed(:final choices) => choices,
          _ => null,
        };
        final saving = state is ChoiceSaving ? state.name : null;
        return AlertDialog(
          title: Text(
            checklistChoiceTitle,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.primary,
            ),
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (state is ChoiceLoading)
                    const Center(child: CircularProgressIndicator()),
                  if (choices != null) _intro(theme, choices),
                  if (state is ChoiceFailed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        state.message,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ),
                  if (choices != null && choices.selectable.isEmpty)
                    Text(
                      noMatch
                          ? 'There are no checklists to choose from.'
                          : 'There are no other checklists to choose from.',
                    ),
                  if (choices != null)
                    for (final name in choices.selectable)
                      _ChecklistTile(
                        name: name,
                        saving: saving == name,
                        enabled: saving == null,
                        onTap: () => _pick(context, name),
                      ),
                ],
              ),
            ),
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            if (state is ChoiceFailed && state.choices == null)
              FilledButton(
                onPressed: context.read<ChecklistChoiceCubit>().load,
                child: const Text('Retry'),
              ),
            OutlinedButton(
              onPressed: saving == null
                  ? () => Navigator.of(context).pop()
                  : null,
              child: const Text(checklistChoiceCancel),
            ),
          ],
        );
      },
    );
  }

  Widget _intro(ThemeData theme, ChecklistChoices choices) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      choiceIntro(choices.title, folder: choices.folder, noMatch: noMatch),
      style: theme.textTheme.bodyMedium,
    ),
  );
}

/// One checklist: a lighter box with a chevron on the right.
class _ChecklistTile extends StatelessWidget {
  const _ChecklistTile({
    required this.name,
    required this.saving,
    required this.enabled,
    required this.onTap,
  });

  final String name;
  final bool saving;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: Key('choice-$name'),
          title: Text(name),
          trailing: saving
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.chevron_right),
          enabled: enabled,
          onTap: onTap,
        ),
      ),
    );
  }
}
