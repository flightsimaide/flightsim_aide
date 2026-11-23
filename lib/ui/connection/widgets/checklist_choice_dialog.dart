import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/checklist/checklist_choice_repository.dart';
import '../cubit/checklist_choice_cubit.dart';

/// The title of the dialog.
const checklistChoiceTitle = 'Choose a checklist';

/// The button that closes the dialog without a pick.
const checklistChoiceSkip = 'Not now';

/// Opens the dialog that lists the checklists for the loaded aircraft. Needs a
/// [ChecklistChoiceRepository] above [context]. Closes itself after a pick.
Future<void> showChecklistChoiceDialog(BuildContext context) {
  final repository = context.read<ChecklistChoiceRepository>();
  return showDialog<void>(
    context: context,
    builder: (_) => BlocProvider(
      create: (_) => ChecklistChoiceCubit(repository)..load(),
      child: const ChecklistChoiceDialog(),
    ),
  );
}

/// Lists the checklists that exist; the person taps the one that fits the
/// loaded aircraft, or skips. The pick is saved for that aircraft's title, so
/// the question is not asked again (D-90).
class ChecklistChoiceDialog extends StatelessWidget {
  /// Creates the dialog. Needs a [ChecklistChoiceCubit] above it.
  const ChecklistChoiceDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<ChecklistChoiceCubit, ChecklistChoiceState>(
      listener: (context, state) {
        if (state is ChoiceSaved) Navigator.of(context).pop();
      },
      builder: (context, state) {
        final cubit = context.read<ChecklistChoiceCubit>();
        final theme = Theme.of(context);
        final choices = switch (state) {
          ChoiceReady(:final choices) => choices,
          ChoiceSaving(:final choices) => choices,
          ChoiceFailed(:final choices) => choices,
          _ => null,
        };
        final saving = state is ChoiceSaving ? state.name : null;
        return AlertDialog(
          title: const Text(checklistChoiceTitle),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (state is ChoiceLoading)
                    const Center(child: CircularProgressIndicator()),
                  if (choices != null && choices.title.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        'Which checklist is for ${choices.title}?',
                        style: theme.textTheme.bodyLarge,
                      ),
                    ),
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
                  if (choices != null && choices.names.isEmpty)
                    const Text('There are no checklists to choose from.'),
                  if (choices != null)
                    for (final name in choices.names)
                      ListTile(
                        key: Key('choice-$name'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(name),
                        trailing: saving == name
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : null,
                        enabled: saving == null,
                        onTap: () => cubit.choose(name),
                      ),
                ],
              ),
            ),
          ),
          actions: [
            if (state is ChoiceFailed && state.choices == null)
              TextButton(onPressed: cubit.load, child: const Text('Retry')),
            TextButton(
              onPressed: saving == null
                  ? () => Navigator.of(context).pop()
                  : null,
              child: const Text(checklistChoiceSkip),
            ),
          ],
        );
      },
    );
  }
}
