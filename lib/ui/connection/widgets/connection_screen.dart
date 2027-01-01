import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../cubit/connection_cubit.dart';
import '../cubit/connection_state.dart';
import 'connection_messages.dart';
import 'connection_panel.dart';
import 'connection_status_indicator.dart';

/// The Connection page: where the connection stands, the actions that fit
/// (choose a computer, enter an IP address, ask again) and the connection log.
class ConnectionScreen extends StatelessWidget {
  /// Creates the page.
  const ConnectionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Connection'),
        actions: const [ConnectionStatusIndicator(opensPage: false)],
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ConnectionPanel(),
            Padding(
              padding: const EdgeInsets.all(16),
              child: BlocBuilder<ConnectionCubit, ConnectionViewState>(
                builder: (context, state) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Connection log', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    SelectableText(
                      connectionLogText(
                        context.read<ConnectionCubit>().connectionEvents,
                      ),
                      key: const Key('connection-log'),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
