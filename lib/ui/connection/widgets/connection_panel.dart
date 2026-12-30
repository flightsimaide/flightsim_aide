import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/checklist/checklist_choice_repository.dart';
import '../../../domain/models/flight_sim/discovered_sim.dart';
import '../../../utils/result.dart';
import '../../core/themes/status_colors.dart';
import '../cubit/connection_cubit.dart';
import '../cubit/connection_state.dart';
import 'cancel_connecting_flow.dart';
import 'checklist_choice_dialog.dart';
import 'checklist_sections.dart';
import 'connection_messages.dart';
import 'manual_ip_dialog.dart';
import 'sim_chooser.dart';
import 'spinning_hourglass.dart';

/// Icon for [state]; the text always says the same thing, so colour and
/// icon are never the only carrier of meaning.
IconData connectionIcon(ConnectionViewState state) => switch (state) {
  LinkSearching() || LinkConnecting() => Icons.hourglass_top,
  LinkConnected() => Icons.check_circle,
  LinkNoChecklist() => Icons.check_circle,
  LinkAircraftChanged() => Icons.check_circle,
  LinkNoNetwork() => Icons.error,
  LinkLocalNetworkDenied() => Icons.lan,
  LinkSimUnreachable() => Icons.cloud_off,
  LinkVersionMismatch() => Icons.system_update,
  LinkPairingNeeded() => Icons.phonelink_lock,
};

/// The label of the switch that turns the lost-connection dialog back on.
const notifyOutageLabel = 'Enable notification of network outage';

bool _isConnected(ConnectionViewState state) =>
    state is LinkConnected ||
    state is LinkNoChecklist ||
    state is LinkAircraftChanged;

/// Shows where the connection stands, with the actions that fit the state,
/// as a box like a dialog. Needs a [ConnectionCubit] above it.
class ConnectionPanel extends StatefulWidget {
  /// Creates the panel. With [onContinue] it offers Continue in manual mode;
  /// with [inDialog] it is the content of a dialog instead of a card.
  const ConnectionPanel({
    this.onContinue,
    this.inDialog = false,
    this.connectedOnly = false,
    this.notifyOn,
    this.onNotifyChanged,
    super.key,
  });

  /// Where the dialog is disarmed (the home page): the position of the
  /// "Enable notification of network outage" switch, shown instead of
  /// Continue in manual mode while the connection is down.
  final bool? notifyOn;

  /// Called when the notification switch is turned.
  final ValueChanged<bool>? onNotifyChanged;

  /// Draws nothing unless connected: the connection dialog covers the other
  /// states (task 0.14).
  final bool connectedOnly;

  /// Called by Continue in manual mode; null hides the button.
  final VoidCallback? onContinue;

  /// Whether the panel is laid out as a dialog.
  final bool inDialog;

  @override
  State<ConnectionPanel> createState() => _ConnectionPanelState();
}

class _ConnectionPanelState extends State<ConnectionPanel> {
  /// Whether the hidden Details section is open.
  bool _details = false;

  /// How many checklists other than the one in use the simulator offers; null
  /// until the plugin has answered (or when it does not know the question).
  /// Asked when the panel is entered, when a simulator connects, on Reload and
  /// after a pick.
  int? _checklistCount;

  @override
  void initState() {
    super.initState();
    unawaited(_countChecklists());
  }

  Future<void> _countChecklists() async {
    ChecklistChoiceRepository repository;
    try {
      repository = context.read<ChecklistChoiceRepository>();
    } on ProviderNotFoundException {
      return;
    }
    final result = await repository.choices();
    if (!mounted) return;
    final count = switch (result) {
      Ok(:final value) => value.selectable.length,
      Error() => null,
    };
    if (count != _checklistCount) setState(() => _checklistCount = count);
  }

  /// Whether a Reload is under way: the button shows it, so a slow answer
  /// does not look like a frozen app.
  bool _reloading = false;

  /// Whether a pairing request is under way.
  bool _pairing = false;

  /// Why the last Pair did not work, or null.
  String? _pairError;

  Future<void> _pair(ConnectionCubit cubit) async {
    if (_pairing) return;
    setState(() {
      _pairing = true;
      _pairError = null;
    });
    final result = await cubit.pair();
    if (!mounted) return;
    setState(() {
      _pairing = false;
      if (result case Error(:final error)) _pairError = error.message;
    });
  }

  /// Reloads, then tells the user for a few seconds that it is done.
  Future<void> _reload(ConnectionCubit cubit) async {
    if (_reloading) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    unawaited(_countChecklists());
    setState(() => _reloading = true);
    final bool worked;
    try {
      worked = await cubit.reload();
    } finally {
      if (mounted) setState(() => _reloading = false);
    }
    if (!worked || messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Checklist reloaded'),
          duration: Duration(seconds: 3),
        ),
      );
  }

  /// Select checklist: always there while connected. It works when there is
  /// something to pick: a checklist other than the one in use.
  Widget _selectButton(BuildContext context, ConnectionViewState state) {
    final count = _checklistCount ?? 0;
    final noChecklist = state is LinkNoChecklist;
    final enabled = count > 0;
    Future<void> open() async {
      await showChecklistChoiceDialog(context, noMatch: noChecklist);
      if (mounted) unawaited(_countChecklists());
    }

    final onPressed = enabled ? () => unawaited(open()) : null;
    const label = Text(selectChecklistLabel);
    return noChecklist
        ? FilledButton(onPressed: onPressed, child: label)
        : OutlinedButton(onPressed: onPressed, child: label);
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<ConnectionCubit, ConnectionViewState>(
      listenWhen: (before, after) =>
          !_isConnected(before) && _isConnected(after),
      listener: (context, state) => unawaited(_countChecklists()),
      builder: (context, state) {
        if (widget.connectedOnly &&
            state is! LinkConnected &&
            state is! LinkNoChecklist) {
          return const SizedBox.shrink();
        }
        final message = messageFor(state);
        final cubit = context.read<ConnectionCubit>();
        final theme = Theme.of(context);
        // The colour of the text of an outlined button.
        final iconColor = theme.colorScheme.primary;
        // Status colours: green for good, yellow for caution.
        final status = theme.extension<StatusColors>();
        final stateIconColor = switch (message.tone) {
          MessageTone.good => status?.success ?? iconColor,
          MessageTone.caution => status?.caution ?? iconColor,
          MessageTone.warning => status?.error ?? theme.colorScheme.error,
          MessageTone.neutral => iconColor,
        };
        final headlineColor =
            message.tone == MessageTone.caution ||
                message.tone == MessageTone.warning
            ? stateIconColor
            : null;
        final sims = state is LinkSearching
            ? state.sims
            : const <DiscoveredSim>[];
        final content = Padding(
          padding: const EdgeInsets.all(24),
          child: Semantics(
            container: true,
            liveRegion: true,
            label: [
              message.headline,
              if (message.detail.isNotEmpty) message.detail,
            ].join(' '),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (message.showIcon) ...[
                      ExcludeSemantics(
                        child: message.spinning
                            ? SpinningHourglass(size: 24, color: iconColor)
                            : Icon(
                                connectionIcon(state),
                                size: 24,
                                color: stateIconColor,
                              ),
                      ),
                      const SizedBox(width: 16),
                    ],
                    Flexible(
                      child: Text(
                        message.headline,
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: headlineColor,
                        ),
                      ),
                    ),
                  ],
                ),
                if (message.warning != null) ...[
                  const SizedBox(height: 24),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.error,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        message.warning!,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: theme.colorScheme.onError,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ],
                if (message.note != null) ...[
                  const SizedBox(height: 24),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(color: theme.colorScheme.error),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        message.note!,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ],
                if (_isConnected(state)) ChecklistSections(state: state),
                if (message.detail.isNotEmpty) ...[
                  SizedBox(height: message.detailGap),
                  Text(
                    message.detail,
                    style: theme.textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                ],
                if (_pairError != null && state is LinkPairingNeeded) ...[
                  const SizedBox(height: 8),
                  Text(
                    _pairError!,
                    key: const Key('pair-error'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
                if (state.inputError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    state.inputError!,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
                if (sims.length > 1) ...[
                  const SizedBox(height: 16),
                  SimChooser(sims: List.of(sims)),
                ],
                if ((_isConnected(state) || state is LinkSimUnreachable) &&
                    !widget.inDialog &&
                    state.others.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  SimChooser(
                    key: const Key('other-computers'),
                    sims: state.others,
                    from: state.computer,
                    lost: state is LinkSimUnreachable,
                  ),
                ],
                const SizedBox(height: 24),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (message.offersCancel)
                      OutlinedButton(
                        onPressed: () => state is LinkSimUnreachable
                            ? cubit.dropManualIp()
                            : showCancelConnectingFlow(context),
                        child: Text(message.cancelLabel),
                      ),
                    if (_isConnected(state)) _selectButton(context, state),
                    if (message.offersReload)
                      OutlinedButton(
                        onPressed: _reloading
                            ? null
                            : () => unawaited(_reload(cubit)),
                        child: _reloading
                            ? const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox.square(
                                    dimension: 16,
                                    child: CircularProgressIndicator(
                                      key: Key('reload-progress'),
                                      strokeWidth: 2,
                                    ),
                                  ),
                                  SizedBox(width: 8),
                                  Text('Reloading'),
                                ],
                              )
                            : const Text('Reload'),
                      ),
                    if (message.offersPair)
                      FilledButton(
                        key: const Key('pair-button'),
                        onPressed: _pairing
                            ? null
                            : () => unawaited(_pair(cubit)),
                        child: const Text('Ask again'),
                      ),
                    if (message.offersRetry)
                      FilledButton(
                        onPressed: cubit.retry,
                        child: const Text('Retry'),
                      ),
                    if (message.offersManualIp)
                      OutlinedButton(
                        onPressed: () => showManualIpDialog(context),
                        child: const Text('Enter IP address'),
                      ),
                    if (message.offersDetails)
                      OutlinedButton(
                        onPressed: () => setState(() => _details = !_details),
                        child: const Text('Details'),
                      ),
                    if (widget.onContinue != null)
                      OutlinedButton(
                        onPressed: widget.onContinue,
                        child: const Text('Continue in manual mode'),
                      ),
                  ],
                ),
                if (widget.onNotifyChanged != null &&
                    widget.notifyOn != null &&
                    !_isConnected(state)) ...[
                  const SizedBox(height: 16),
                  SwitchListTile(
                    key: const Key('notify-switch'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text(notifyOutageLabel),
                    value: widget.notifyOn!,
                    onChanged: widget.onNotifyChanged,
                  ),
                ],
                if (_details && message.offersDetails) ...[
                  const SizedBox(height: 24),
                  _DetailsBox(
                    color: theme.colorScheme.primary,
                    text: state is LinkSimUnreachable
                        ? connectionLogText(
                            context.read<ConnectionCubit>().connectionEvents,
                          )
                        : noActivityDetails,
                  ),
                ],
              ],
            ),
          ),
        );
        if (widget.inDialog) {
          return Dialog(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: SingleChildScrollView(child: content),
            ),
          );
        }
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Card(margin: const EdgeInsets.all(16), child: content),
          ),
        );
      },
    );
  }
}

/// The hidden Details section: a box whose outline breaks for its title.
class _DetailsBox extends StatelessWidget {
  const _DetailsBox({required this.color, required this.text});

  final Color color;

  /// What the box says.
  final String text;

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: color),
    );
    return InputDecorator(
      decoration: InputDecoration(
        labelText: 'Details',
        floatingLabelBehavior: FloatingLabelBehavior.always,
        labelStyle: TextStyle(color: color),
        floatingLabelStyle: TextStyle(color: color),
        border: border,
        enabledBorder: border,
        contentPadding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
      ),
      child: Text(
        text,
        key: const Key('connection-details'),
        style: Theme.of(context).textTheme.bodyMedium,
      ),
    );
  }
}
