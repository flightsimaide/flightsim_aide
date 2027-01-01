import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../domain/models/library/aircraft_category.dart';
import '../../core/themes/status_colors.dart';
import '../cubit/install_cubit.dart';
import '../cubit/install_state.dart';

/// Shows the install steps over whatever page is open. Needs an
/// [InstallCubit] and a [Navigator] above it.
class InstallHost extends StatefulWidget {
  /// Creates the host around [child].
  const InstallHost({required this.child, super.key});

  /// The routed screen.
  final Widget child;

  @override
  State<InstallHost> createState() => _InstallHostState();
}

class _InstallHostState extends State<InstallHost> {
  Route<void>? _route;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _apply(context.read<InstallCubit>().state);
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

  void _apply(InstallState state) {
    if (state.step == InstallStep.none) {
      _close();
      return;
    }
    if (_route?.isActive ?? false) return;
    final cubit = context.read<InstallCubit>();
    final route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BlocProvider<InstallCubit>.value(
        value: cubit,
        child: PopScope(
          canPop: false,
          // The device's back button goes a step back, never out.
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) cubit.back();
          },
          child: const _InstallDialog(),
        ),
      ),
    );
    _route = route;
    Navigator.of(context).push(route);
  }

  @override
  Widget build(BuildContext context) =>
      BlocListener<InstallCubit, InstallState>(
        listener: (_, state) => _apply(state),
        child: widget.child,
      );
}

class _InstallDialog extends StatelessWidget {
  const _InstallDialog();

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<InstallCubit>();
    return BlocBuilder<InstallCubit, InstallState>(
      builder: (context, state) {
        final theme = Theme.of(context);
        final aircraft = state.aircraft;
        final cancel = TextButton(
          key: const Key('install-cancel'),
          onPressed: cubit.cancel,
          child: const Text('Cancel'),
        );
        FilledButton go(String label) => FilledButton(
          key: const Key('install-continue'),
          onPressed: state.canContinue ? cubit.next : null,
          child: Text(label),
        );
        final close = FilledButton(
          key: const Key('install-close'),
          onPressed: cubit.cancel,
          child: const Text('Close'),
        );
        final (
          String title,
          Widget content,
          List<Widget> actions,
        ) = switch (state.step) {
          InstallStep.ask => (
            [
              'Connected to',
              state.simulator,
              aircraft?.developerName ?? '',
            ].where((part) => part.isNotEmpty).join(' '),
            const Text(
              'Do you want to install the checklist for this aircraft?',
            ),
            [
              TextButton(
                key: const Key('install-no'),
                onPressed: cubit.cancel,
                child: const Text('No'),
              ),
              FilledButton(
                key: const Key('install-yes'),
                onPressed: cubit.accept,
                child: const Text('Yes'),
              ),
            ],
          ),
          InstallStep.loading => (
            'Opening',
            const Center(heightFactor: 1, child: CircularProgressIndicator()),
            [cancel],
          ),
          InstallStep.pick => (
            state.fromFile ? 'Import file' : 'Install from simulator',
            state.candidates.isEmpty
                ? const Text('There is no new or changed checklist to install.')
                : _PickList(state: state),
            state.candidates.isEmpty ? [close] : [cancel, go('Install')],
          ),
          InstallStep.review => (
            'Check before installing',
            _ReviewList(state: state),
            [cancel, go('Install')],
          ),
          InstallStep.replace => (
            'Replace?',
            Text(
              'Already installed:\n${state.clashes.join('\n')}\n\n'
              'Replace with the imported file?',
            ),
            [cancel, go('Replace')],
          ),
          InstallStep.category => (
            'Category',
            RadioGroup<AircraftCategory>(
              groupValue: state.category,
              onChanged: (value) {
                if (value != null) cubit.setCategory(value);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final category in AircraftCategory.values)
                    RadioListTile(
                      key: Key('install-category-${category.name}'),
                      value: category,
                      title: Text(category.label),
                      dense: true,
                    ),
                ],
              ),
            ),
            [cancel, go('Continue')],
          ),
          InstallStep.manufacturer => (
            'Manufacturer',
            RadioGroup<String>(
              groupValue: state.manufacturer,
              onChanged: (value) {
                if (value != null) cubit.setManufacturer(value);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final name in state.manufacturers)
                    RadioListTile(value: name, title: Text(name), dense: true),
                  const RadioListTile(
                    key: Key('install-manufacturer-other'),
                    value: '',
                    title: Text('Other'),
                    dense: true,
                  ),
                  TextFormField(
                    key: const Key('install-other'),
                    initialValue: state.otherManufacturer,
                    onChanged: cubit.setOtherManufacturer,
                    decoration: const InputDecoration(
                      labelText: 'Other manufacturer',
                    ),
                  ),
                ],
              ),
            ),
            [cancel, go('Continue')],
          ),
          InstallStep.name => (
            'Aircraft name',
            TextFormField(
              key: const Key('install-name'),
              initialValue: state.name,
              onChanged: cubit.setName,
              decoration: InputDecoration(
                labelText: 'Name',
                prefixText: '${state.chosenManufacturer} ',
              ),
            ),
            [cancel, go(state.editing == null ? 'Install' : 'Done')],
          ),
          InstallStep.failed => ('Not installed', Text(state.error), [close]),
          InstallStep.saving || InstallStep.none => (
            'Installing',
            const Center(heightFactor: 1, child: CircularProgressIndicator()),
            const <Widget>[],
          ),
        };
        final back = TextButton(
          key: const Key('install-back'),
          onPressed: cubit.back,
          child: const Text('Back'),
        );
        return AlertDialog(
          key: const Key('install-dialog'),
          scrollable: true,
          icon: state.step == InstallStep.failed
              ? Icon(
                  Icons.warning,
                  color: theme.extension<StatusColors>()?.caution,
                )
              : null,
          title: Text(title),
          // The key starts the fields afresh at each step.
          content: SizedBox(
            key: ValueKey(state.step),
            width: 400,
            child: content,
          ),
          actions: [if (state.canGoBack) back, ...actions],
        );
      },
    );
  }
}

class _PickList extends StatelessWidget {
  const _PickList({required this.state});

  final InstallState state;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<InstallCubit>();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            TextButton(
              key: const Key('install-all'),
              onPressed: cubit.pickAll,
              child: const Text('Select all'),
            ),
            TextButton(
              key: const Key('install-clear'),
              onPressed: cubit.pickNone,
              child: const Text('Clear'),
            ),
          ],
        ),
        for (final candidate in state.candidates)
          CheckboxListTile(
            key: Key('install-pick-${candidate.path}'),
            value: state.picked.contains(candidate.path),
            onChanged: (_) => cubit.toggle(candidate.path),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            title: Text(candidate.aircraft.developerName),
            subtitle: candidate.update ? const Text('Update') : null,
          ),
      ],
    );
  }
}

class _ReviewList extends StatelessWidget {
  const _ReviewList({required this.state});

  final InstallState state;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<InstallCubit>();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final candidate in state.chosen)
          ListTile(
            key: Key('install-review-${candidate.path}'),
            contentPadding: EdgeInsets.zero,
            title: Text(
              candidate.name.isEmpty
                  ? candidate.aircraft.description
                  : [
                      candidate.manufacturer,
                      candidate.name,
                    ].where((part) => part.isNotEmpty).join(' '),
            ),
            subtitle: Text(
              state.sameTitle.contains(candidate.path)
                  ? 'Same name as another one here'
                  : candidate.isComplete
                  ? [
                      candidate.category!.label,
                      if (candidate.update) 'Update',
                    ].join(', ')
                  : 'Tap to choose the category, manufacturer and name',
            ),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => cubit.edit(candidate.path),
          ),
      ],
    );
  }
}
