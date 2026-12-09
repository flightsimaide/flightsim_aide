import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../data/repositories/checklist/checklist_progress_repository.dart';
import '../../../data/repositories/checklist/checklist_repository.dart';
import '../../../routing/routes.dart';
import '../../connection/widgets/connection_status_indicator.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/widgets/loading_indicator.dart';
import '../../core/widgets/warnings_banner.dart';
import '../cubit/checklist_list_cubit.dart';
import '../cubit/checklist_list_state.dart';
import 'checklist_list_tile.dart';

/// Lists the loaded document's checklists, with live progress.
class ChecklistListScreen extends StatelessWidget {
  /// Creates the list screen; its cubit is built from the repositories above.
  const ChecklistListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<ChecklistListCubit>(
      create: (context) => ChecklistListCubit(
        checklistRepository: context.read<ChecklistRepository>(),
        progressRepository: context.read<ChecklistProgressRepository>(),
      )..load(),
      child: const _ChecklistListView(),
    );
  }
}

class _ChecklistListView extends StatelessWidget {
  const _ChecklistListView();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ChecklistListCubit, ChecklistListState>(
      builder: (context, state) {
        final title = switch (state) {
          ChecklistListLoaded(:final sourceName) when sourceName.isNotEmpty =>
            sourceName,
          _ => 'Checklists',
        };
        return Scaffold(
          appBar: AppBar(
            title: Text(title),
            actions: [const ConnectionStatusIndicator()],
          ),
          body: switch (state) {
            ChecklistListLoading() => const LoadingIndicator(),
            ChecklistListFailure(:final message) => Align(
              alignment: Alignment.topCenter,
              child: ErrorBanner(message: message),
            ),
            final ChecklistListLoaded loaded => _LoadedBody(state: loaded),
          },
        );
      },
    );
  }
}

class _LoadedBody extends StatelessWidget {
  const _LoadedBody({required this.state});

  final ChecklistListLoaded state;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (!state.warningsDismissed)
          WarningsBanner(
            warnings: state.warnings,
            onDismiss: context.read<ChecklistListCubit>().dismissWarnings,
          ),
        Expanded(
          child: ListView.builder(
            itemCount: state.items.length,
            itemBuilder: (context, index) {
              final summary = state.items[index];
              return ChecklistListTile(
                summary: summary,
                onTap: () => context.push(Routes.detailPath(summary.name)),
                onReset: () => context
                    .read<ChecklistListCubit>()
                    .resetChecklist(summary.name),
              );
            },
          ),
        ),
        _ResetBar(
          onReset: state.items.any((i) => i.done + i.skipped > 0)
              ? () => _confirmResetAll(context)
              : null,
        ),
      ],
    );
  }
}

/// Finds the bottom Reset button, for tests.
const listResetKey = ValueKey<String>('list-reset-button');

/// Asks, then clears every checklist.
Future<void> _confirmResetAll(BuildContext context) async {
  final cubit = context.read<ChecklistListCubit>();
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Reset all checklists?'),
      content: const Text(
        'This clears every check in every checklist and puts the switches '
        'back to their defaults.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Reset'),
        ),
      ],
    ),
  );
  if (confirmed ?? false) cubit.resetAll();
}

/// The bottom bar of the list: one Reset for every checklist, in the theme's
/// button colours like Reset on a checklist page.
class _ResetBar extends StatelessWidget {
  const _ResetBar({required this.onReset});

  /// Null when nothing is ticked or skipped.
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton(
          key: listResetKey,
          onPressed: onReset,
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: const Text('Reset'),
        ),
      ),
    );
  }
}
