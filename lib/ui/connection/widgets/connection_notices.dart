import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../routing/routes.dart';
import '../../core/themes/status_colors.dart';
import '../cubit/connection_cubit.dart';
import '../cubit/connection_notice_cubit.dart';
import '../cubit/connection_state.dart';
import 'connection_messages.dart';

/// How long after the start the search runs before the app says it is looking.
const searchingNoticeDelay = Duration(seconds: 2);

/// The snackbar while nothing has answered yet.
const searchingNotice = 'Looking for the simulator…';

/// The lost-connection text.
const lostNotice = 'Lost connection to the simulator.';

/// Says what the connection does without covering the app, in snackbars that
/// go away by themselves; the status icon and the Home line keep showing it.
/// A lost connection is amber with the warning icon. Connecting says nothing.
/// Needs a [ConnectionCubit] and a [ConnectionNoticeCubit] above it.
class ConnectionNotices extends StatefulWidget {
  /// Creates the notices around [child].
  const ConnectionNotices({required this.child, super.key});

  /// The routed screen.
  final Widget child;

  @override
  State<ConnectionNotices> createState() => _ConnectionNoticesState();
}

class _ConnectionNoticesState extends State<ConnectionNotices> {
  Timer? _searching;
  ConnectionViewState? _last;

  @override
  void initState() {
    super.initState();
    final state = context.read<ConnectionCubit>().state;
    _last = state;
    _searching = Timer(searchingNoticeDelay, () {
      if (!mounted) return;
      final now = context.read<ConnectionCubit>().state;
      if (now is LinkSearching && now.sims.length <= 1 ||
          now is LinkSimUnreachable) {
        _say(searchingNotice);
      }
    });
  }

  @override
  void dispose() {
    _searching?.cancel();
    super.dispose();
  }

  void _say(String text, {bool caution = false}) {
    final router = GoRouter.of(context);
    final theme = Theme.of(context);
    final fill = caution
        ? theme.extension<StatusColors>()?.cautionBackground ??
              theme.colorScheme.error
        : null;
    final on = fill == null ? null : readableOn(fill);
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: caution ? const Key('lost-notice') : null,
          backgroundColor: fill,
          content: on == null
              ? Text(text)
              : Row(
                  children: [
                    Icon(Icons.warning, color: on),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(text, style: TextStyle(color: on)),
                    ),
                  ],
                ),
          persist: false,
          duration: const Duration(seconds: 6),
          action: SnackBarAction(
            label: 'Details',
            textColor: on,
            onPressed: () => router.push(Routes.connection),
          ),
        ),
      );
  }

  /// The text to show for the change from [before] to [now], or null.
  String? _noticeFor(ConnectionViewState? before, ConnectionViewState now) {
    // A state that asks something of the user, said once when it begins.
    final asks = switch (now) {
      LinkPairingNeeded(:final phase) =>
        before is LinkPairingNeeded && before.phase == phase
            ? null
            : messageFor(now).headline,
      LinkNoNetwork() when before is! LinkNoNetwork => messageFor(now).headline,
      LinkLocalNetworkDenied() when before is! LinkLocalNetworkDenied =>
        messageFor(now).headline,
      LinkVersionMismatch() when before is! LinkVersionMismatch => messageFor(
        now,
      ).headline,
      LinkSearching(:final sims)
          when sims.length > 1 &&
              !(before is LinkSearching && before.sims.length > 1) =>
        selectConnectionHeadline,
      _ => null,
    };
    return asks;
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
      listeners: [
        BlocListener<ConnectionCubit, ConnectionViewState>(
          listener: (context, state) {
            final text = _noticeFor(_last, state);
            _last = state;
            if (text != null) _say(text);
          },
        ),
        BlocListener<ConnectionNoticeCubit, ConnectionNoticeState>(
          listenWhen: (before, after) => before.lost != after.lost,
          listener: (context, state) {
            if (state.lost) {
              _say(lostNotice, caution: true);
            } else {
              // Back again: the warning is out of date.
              ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
            }
          },
        ),
      ],
      child: widget.child,
    );
  }
}
