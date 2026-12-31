import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/app_info.dart';
import '../../core/themes/status_colors.dart';
import '../cubit/sim_only_cubit.dart';

/// Shows the simulation-only question over whatever page is open while
/// [SimOnlyCubit] asks it. Needs a [Navigator] above it.
class SimOnlyHost extends StatefulWidget {
  /// Creates the host around [child].
  const SimOnlyHost({required this.child, super.key});

  /// The routed screen.
  final Widget child;

  @override
  State<SimOnlyHost> createState() => _SimOnlyHostState();
}

class _SimOnlyHostState extends State<SimOnlyHost> {
  Route<void>? _route;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _apply(context.read<SimOnlyCubit>().state);
    });
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  void _close() {
    final route = _route;
    _route = null;
    if (route != null && route.isActive) route.navigator?.removeRoute(route);
  }

  void _apply(SimOnlyState state) {
    if (state != SimOnlyState.asking) {
      _close();
      return;
    }
    if (_route?.isActive ?? false) return;
    final cubit = context.read<SimOnlyCubit>();
    final route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: _SimOnlyDialog(onAccept: cubit.accept),
      ),
    );
    _route = route;
    Navigator.of(context).push(route);
  }

  @override
  Widget build(BuildContext context) =>
      BlocListener<SimOnlyCubit, SimOnlyState>(
        listener: (_, state) => _apply(state),
        child: widget.child,
      );
}

class _SimOnlyDialog extends StatefulWidget {
  const _SimOnlyDialog({required this.onAccept});

  final VoidCallback onAccept;

  @override
  State<_SimOnlyDialog> createState() => _SimOnlyDialogState();
}

class _SimOnlyDialogState extends State<_SimOnlyDialog> {
  bool _understood = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final caution =
        theme.extension<StatusColors>()?.caution ?? theme.colorScheme.primary;
    return AlertDialog(
      key: const Key('sim-only-dialog'),
      scrollable: true,
      icon: Icon(Icons.warning, color: caution),
      title: const Text(simOnlyTitle, textAlign: TextAlign.center),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          const Text(simOnlyWarning),
          CheckboxListTile(
            key: const Key('sim-only-check'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _understood,
            onChanged: (value) => setState(() => _understood = value ?? false),
            title: const Text(simOnlyUnderstood),
          ),
        ],
      ),
      actions: [
        FilledButton(
          key: const Key('sim-only-continue'),
          onPressed: _understood ? widget.onAccept : null,
          child: const Text('Continue'),
        ),
      ],
    );
  }
}
