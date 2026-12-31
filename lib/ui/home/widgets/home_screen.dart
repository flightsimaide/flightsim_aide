import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:go_router/go_router.dart';

import '../../../routing/routes.dart';
import '../../connection/cubit/connection_cubit.dart';
import '../../connection/cubit/connection_state.dart';
import '../../connection/widgets/connection_messages.dart';
import '../../connection/widgets/connection_panel.dart';
import '../../connection/widgets/connection_status_indicator.dart';
import '../../connection/widgets/spinning_hourglass.dart';
import '../../core/app_info.dart';
import '../../core/themes/status_colors.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/widgets/loading_indicator.dart';
import '../cubit/home_cubit.dart';
import '../cubit/home_state.dart';
import 'checklist_library_section.dart';

/// Landing screen: shows where the connection stands, then moves on to the
/// list. The [HomeCubit] comes from the app shell.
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
        body: BlocBuilder<HomeCubit, HomeState>(
          builder: (context, state) {
            final loading = state is HomeLoading;
            final network = _hasConnection(context);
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
                  child: Center(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (network) const _ConnectionLine(),
                          const ChecklistLibrarySection(),
                          if (loading) ...[
                            const SizedBox(height: 24),
                            const LoadingIndicator(),
                          ],
                          const _Disclaimer(),
                        ],
                      ),
                    ),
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

/// The flight-simulation-only notice under the cards. It scrolls with them, so
/// it never covers a card on a small screen.
class _Disclaimer extends StatelessWidget {
  const _Disclaimer();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Text(
        simOnlyDisclaimer,
        key: const Key('home-disclaimer'),
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// One line saying where the connection stands; a tap opens the Connection
/// page with the details and the actions.
class _ConnectionLine extends StatelessWidget {
  const _ConnectionLine();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ConnectionCubit, ConnectionViewState>(
      builder: (context, state) {
        final theme = Theme.of(context);
        final status = theme.extension<StatusColors>();
        final message = messageFor(state);
        final Widget icon;
        final String text;
        switch (state) {
          case LinkNoChecklist() ||
              LinkAircraftChanged(liveHasChecklist: false):
            icon = Icon(Icons.warning, color: status?.caution);
            text = 'Connected: no checklist for this aircraft';
          case LinkConnected() || LinkAircraftChanged():
            icon = Icon(Icons.check_circle, color: status?.success);
            text = message.headline;
          case LinkSimUnreachable(lastSeen: _?):
            icon = SpinningHourglass(
              size: 24,
              color: theme.colorScheme.primary,
            );
            text = 'Simulator is not responding';
          case LinkSimUnreachable():
            icon = SpinningHourglass(
              size: 24,
              color: theme.colorScheme.primary,
            );
            text = waitingHeadline;
          default:
            icon = message.spinning
                ? SpinningHourglass(size: 24, color: theme.colorScheme.primary)
                : Icon(connectionIcon(state), color: status?.error);
            text = message.headline;
        }
        return ListTile(
          key: const Key('home-connection-line'),
          leading: ExcludeSemantics(child: icon),
          title: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push(Routes.connection),
        );
      },
    );
  }
}

bool _hasConnection(BuildContext context) {
  try {
    context.read<ConnectionCubit>();
    return true;
  } on ProviderNotFoundException {
    return false;
  }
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
