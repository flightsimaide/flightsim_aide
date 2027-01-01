import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:go_router/go_router.dart';

import '../../../routing/routes.dart';
import '../../connection/widgets/connection_status_indicator.dart';
import '../../core/app_info.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/widgets/loading_indicator.dart';
import '../cubit/home_cubit.dart';
import '../cubit/home_state.dart';
import 'hangar_sections.dart';

/// Landing screen: the hangar of installed checklists (D-120). The cubits
/// come from the app shell.
class HomeScreen extends StatelessWidget {
  /// Creates the home screen.
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) => const _HomeView();
}

class _HomeView extends StatelessWidget {
  const _HomeView();

  @override
  Widget build(BuildContext context) {
    return BlocListener<HomeCubit, HomeState>(
      listenWhen: (previous, current) =>
          (current is HomeLoaded && current.openList) ||
          current is HomePromptRestore ||
          current is HomeReconnectPrompt,
      listener: (context, state) {
        switch (state) {
          case HomePromptRestore() || HomeReconnectPrompt():
            _askRestore(context);
          case HomeLoaded(:final document, :final openLast):
            // Only after "Use saved progress": go to the list and on to the
            // checklist that was open. Every other start stays on Home.
            context.push(Routes.list);
            if (openLast != null &&
                document.checklists.any((c) => c.name == openLast)) {
              context.push(Routes.detailPath(openLast));
            }
          default:
            break;
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text(appName),
          actions: [const ConnectionStatusIndicator()],
        ),
        floatingActionButton: Builder(
          builder: (context) => FloatingActionButton.extended(
            key: const Key('hangar-add'),
            onPressed: () => showAddSheet(context),
            icon: const Icon(Icons.add),
            label: const Text('Add checklist'),
          ),
        ),
        body: BlocBuilder<HomeCubit, HomeState>(
          builder: (context, state) {
            final loading = state is HomeLoading;
            return Column(
              children: [
                // Always in view, unlike the spinner under the cards, which
                // scrolls away on a small screen.
                if (loading)
                  const LinearProgressIndicator(key: Key('home-progress')),
                if (state is HomeFailure)
                  ErrorBanner(
                    message: state.message,
                    onDismiss: context.read<HomeCubit>().dismissError,
                  ),
                Expanded(
                  // The checklist takes the room the Hangar leaves; on a short
                  // screen the page scrolls instead.
                  child: CustomScrollView(
                    slivers: [
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: hangarMaxWidth,
                            ),
                            child: Padding(
                              // Clear of the floating button.
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                16,
                                16,
                                88,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: 12,
                                children: [
                                  Expanded(
                                    child: HomeGroup(
                                      label: 'Selected checklist',
                                      child: _CurrentGroup(state),
                                    ),
                                  ),
                                  const HomeGroup(
                                    label: 'Hangar',
                                    child: HangarTabs(),
                                  ),
                                  if (loading)
                                    const Center(child: LoadingIndicator()),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The selected checklist and what the simulator's aircraft needs.
class _CurrentGroup extends StatelessWidget {
  const _CurrentGroup(this.state);

  final HomeState state;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      SelectedChecklist(
        aircraftName: switch (state) {
          HomeLoaded(:final aircraft) => aircraft?.description,
          HomePromptRestore(:final aircraft) => aircraft?.description,
          HomeReconnectPrompt(:final aircraft) => aircraft?.description,
          _ => null,
        },
      ),
      const SimulatorOffer(),
    ],
  );
}

/// Asks whether to use the progress saved for this aircraft. The dialog cannot
/// be dismissed without an answer; the answer goes to the cubit, whose next
/// state opens the list as for any load.
Future<void> _askRestore(BuildContext context) async {
  final cubit = context.read<HomeCubit>();
  final useSaved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Saved progress found'),
        content: const Text(
          'This aircraft has progress saved from earlier. Use it, or start '
          'with everything unchecked?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Reset'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Use saved progress'),
          ),
        ],
      ),
    ),
  );
  if (useSaved == null) return;
  await cubit.answerPrompt(useSaved: useSaved);
}
