import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../domain/models/library/aircraft_category.dart';
import '../../../routing/routes.dart';
import '../../connection/widgets/connection_status_indicator.dart';
import '../../core/app_info.dart';
import '../cubit/hangar_cubit.dart';
import 'hangar_sections.dart';

/// The manufacturers of a category or, with a [manufacturer], its aircraft.
/// Without a category, everything that manufacturer makes.
class HangarBrowseScreen extends StatelessWidget {
  /// Creates the screen.
  const HangarBrowseScreen({this.category, this.manufacturer, super.key});

  /// The category being looked into.
  final AircraftCategory? category;

  /// The manufacturer being looked into, if any.
  final String? manufacturer;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<HangarCubit>().state;
    final maker = manufacturer;
    final kind = category;
    final inCategory = kind == null ? state.byName : state.inCategory(kind);
    // Glider and Other name no manufacturers, and an entry may have none.
    final grid = maker == null && kind != null
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              HangarGrid([
                for (final name in state.manufacturersOf(kind))
                  if (name.isNotEmpty) _manufacturerBox(context, kind, name),
              ]),
              for (final entry in inCategory)
                if (entry.manufacturer.isEmpty) AircraftRow(entry),
            ],
          )
        : AircraftList([
            for (final entry in inCategory)
              if (entry.manufacturer == maker) entry,
          ], empty: 'Nothing is installed here.');
    return Scaffold(
      appBar: AppBar(
        title: const Text(appName),
        actions: const [ConnectionStatusIndicator()],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: hangarMaxWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('hangar-back'),
                    onPressed: () => context.canPop()
                        ? context.pop()
                        : context.go(Routes.home),
                    icon: const Icon(Icons.chevron_left),
                    label: Text(
                      maker == null || kind == null ? 'Hangar' : kind.label,
                    ),
                  ),
                ),
                Text(
                  maker ?? kind?.label ?? '',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                grid,
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _manufacturerBox(
    BuildContext context,
    AircraftCategory category,
    String name,
  ) {
    final count = context
        .read<HangarCubit>()
        .state
        .inCategory(category)
        .where((e) => e.manufacturer == name)
        .length;
    return HangarBox(
      label: name,
      detail: count == 0 ? null : checklistCount(count),
      onTap: count == 0
          ? null
          : () => context.push(Routes.manufacturerPath(category.name, name)),
    );
  }
}
