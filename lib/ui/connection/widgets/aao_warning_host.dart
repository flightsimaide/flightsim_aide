import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/themes/status_colors.dart';
import '../cubit/aao_warning_cubit.dart';

/// Shows "AAO is not running" on top of whatever page is shown, when
/// [AaoWarningCubit] says so. Needs an [AaoWarningCubit] above it and a
/// [Navigator] above it.
class AaoWarningHost extends StatefulWidget {
  /// Creates the host around [child].
  const AaoWarningHost({required this.child, super.key});

  /// The routed screen.
  final Widget child;

  @override
  State<AaoWarningHost> createState() => _AaoWarningHostState();
}

class _AaoWarningHostState extends State<AaoWarningHost> {
  Route<void>? _route;

  @override
  void dispose() {
    _remove();
    super.dispose();
  }

  void _remove() {
    final route = _route;
    if (route != null && route.isActive) route.navigator?.removeRoute(route);
    _route = null;
  }

  void _apply(AaoWarningState state) {
    if (!mounted) return;
    if (state is AaoQuiet) {
      _remove();
    } else if (!(_route?.isActive ?? false)) {
      final cubit = context.read<AaoWarningCubit>();
      final route = DialogRoute<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => BlocProvider<AaoWarningCubit>.value(
          value: cubit,
          child: const PopScope(canPop: false, child: _AaoWarningDialog()),
        ),
      );
      _route = route;
      Navigator.of(context).push(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<AaoWarningCubit, AaoWarningState>(
      listener: (_, state) => _apply(state),
      child: widget.child,
    );
  }
}

class _AaoWarningDialog extends StatelessWidget {
  const _AaoWarningDialog();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final caution =
        theme.extension<StatusColors>()?.caution ?? theme.colorScheme.primary;
    final cubit = context.read<AaoWarningCubit>();
    return BlocBuilder<AaoWarningCubit, AaoWarningState>(
      builder: (context, state) {
        final starting = state is AaoStarting;
        final failed = state is AaoMissing && state.failed;
        return AlertDialog(
          icon: Icon(Icons.warning, color: caution),
          title: Text(
            'AAO is not running',
            style: theme.textTheme.titleLarge?.copyWith(color: caution),
          ),
          content: Text(
            failed
                ? 'AAO could not be started. Start it on the simulator’s '
                      'PC, or try again.'
                : starting
                ? 'Windows is asking for permission on the simulator’s PC. '
                      'Approve it there.'
                : 'FlightSim Aide works without it, but your Stream Deck keys '
                      'need Axis and Ohs (AAO). Start it now? Windows asks for '
                      'permission on the simulator’s PC. You can turn this '
                      'warning off in Settings.',
            key: const Key('aao-message'),
          ),
          actions: [
            TextButton(
              key: const Key('aao-not-now'),
              onPressed: starting ? null : cubit.dismiss,
              child: const Text('Not now'),
            ),
            TextButton(
              key: const Key('aao-start'),
              onPressed: starting ? null : cubit.start,
              child: const Text('Start AAO'),
            ),
          ],
        );
      },
    );
  }
}
