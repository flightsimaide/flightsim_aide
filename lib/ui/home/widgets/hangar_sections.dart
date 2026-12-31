import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../domain/models/library/aircraft_category.dart';
import '../../../domain/models/library/library_entry.dart';
import '../../../routing/routes.dart';
import '../../connection/cubit/connection_cubit.dart';
import '../../connection/cubit/connection_notice_cubit.dart';
import '../../connection/cubit/connection_state.dart';
import '../cubit/hangar_cubit.dart';
import '../cubit/hangar_state.dart';
import '../cubit/home_cubit.dart';
import '../cubit/install_cubit.dart';

/// The widest the home page's column gets on a wide screen.
const hangarMaxWidth = 600.0;

void _notBuilt(BuildContext context, String what) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('$what is not built yet.')));
}

/// The connection state, or null without a connection (file and sample
/// sources). Rebuilds the caller when it changes.
ConnectionViewState? _watchConnection(BuildContext context) {
  try {
    return context.watch<ConnectionCubit>().state;
  } on ProviderNotFoundException {
    return null;
  }
}

/// "Hangar" with the button that opens the add panel.
class HangarHeading extends StatelessWidget {
  /// Creates the heading.
  const HangarHeading({super.key});

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          'Hangar',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
      ),
      IconButton.filledTonal(
        key: const Key('hangar-add'),
        tooltip: 'Add new checklist',
        onPressed: context.read<HangarCubit>().toggleAdding,
        icon: const Icon(Icons.add),
      ),
    ],
  );
}

/// The selected checklist with a Continue button, or the note that none is
/// selected.
class SelectedChecklist extends StatelessWidget {
  /// Creates the card. [aircraftName] is the simulator's name for the
  /// aircraft the checklist was loaded for, if any.
  const SelectedChecklist({this.aircraftName, super.key});

  /// The title of the card.
  final String? aircraftName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = context.select((HangarCubit c) => c.state.current);
    final connection = _watchConnection(context);
    final noneForAircraft =
        connection is LinkNoChecklist ||
        (connection is LinkAircraftChanged && !connection.liveHasChecklist);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (current == null)
          Card.outlined(
            key: const Key('hangar-none'),
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                'No Checklist Selected',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          )
        else
          Card.filled(
            key: const Key('hangar-current'),
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(_title(current), style: theme.textTheme.headlineSmall),
                  const SizedBox(height: 8),
                  Text(
                    '${current.title} · ${current.done} of ${current.total}',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: current.total == 0
                        ? 0
                        : current.done / current.total,
                    semanticsLabel: 'Checklist progress',
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    key: const Key('hangar-continue'),
                    onPressed: () => context
                      ..push(Routes.list)
                      ..push(Routes.detailPath(current.name)),
                    icon: const Icon(Icons.chevron_right),
                    label: const Text('Continue'),
                  ),
                ],
              ),
            ),
          ),
        if (noneForAircraft)
          Padding(
            key: const Key('hangar-no-sim-checklist'),
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              "The simulator's aircraft has no checklist",
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  String _title(CurrentChecklist current) {
    final name = aircraftName;
    if (name != null && name.isNotEmpty) return name;
    return current.sourceName.isNotEmpty ? current.sourceName : current.title;
  }
}

/// The "Add New checklist" button, which the add panel replaces.
class AddChecklist extends StatelessWidget {
  /// Creates the button or panel.
  const AddChecklist({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<HangarCubit>();
    final adding = context.select((HangarCubit c) => c.state.adding);
    if (!adding) {
      return OutlinedButton.icon(
        key: const Key('hangar-add-new'),
        onPressed: cubit.toggleAdding,
        icon: const Icon(Icons.add),
        label: const Text('Add New checklist'),
      );
    }
    final connection = _watchConnection(context);
    final connected = connection != null && isLinkConnected(connection);
    return Card.filled(
      key: const Key('hangar-add-panel'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Add new checklist',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: cubit.toggleAdding,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            OutlinedButton.icon(
              key: const Key('library-add-web'),
              onPressed: () => _notBuilt(context, 'Get checklists'),
              icon: const Icon(Icons.public),
              label: const Text('Get checklists'),
            ),
            OutlinedButton.icon(
              key: const Key('library-add-sim'),
              onPressed: connected
                  ? () => _maybeInstall(context)?.start()
                  : null,
              icon: const Icon(Icons.flight),
              label: const Text('Install from simulator'),
            ),
            OutlinedButton.icon(
              key: const Key('library-add-file'),
              onPressed: () => _notBuilt(context, 'Import file'),
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('Import file'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The source radios and the search bar.
class LibrarySearch extends StatelessWidget {
  /// Creates the search controls.
  const LibrarySearch({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cubit = context.read<HangarCubit>();
    final state = context.watch<HangarCubit>().state;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Search available checklist', style: theme.textTheme.titleSmall),
        RadioGroup<LibraryFilter>(
          groupValue: state.filter,
          onChanged: (filter) {
            if (filter != null) cubit.setFilter(filter);
          },
          child: Wrap(
            spacing: 16,
            children: [
              for (final filter in LibraryFilter.values)
                _FilterRadio(filter: filter, enabled: state.offers(filter)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const _SearchField(),
      ],
    );
  }
}

/// The search bar, with a button that empties it. Its text follows the cubit,
/// which the pages share.
class _SearchField extends StatefulWidget {
  const _SearchField();

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  late final _text = TextEditingController(
    text: context.read<HangarCubit>().state.query,
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<HangarCubit>();
    return BlocConsumer<HangarCubit, HangarState>(
      listenWhen: (previous, current) => previous.query != current.query,
      listener: (_, state) {
        if (_text.text != state.query) _text.text = state.query;
      },
      buildWhen: (previous, current) =>
          previous.query.isEmpty != current.query.isEmpty,
      builder: (context, state) => TextField(
        key: const Key('hangar-search'),
        controller: _text,
        onChanged: cubit.search,
        decoration: InputDecoration(
          hintText: 'Search Aircraft',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: state.query.isEmpty
              ? null
              : IconButton(
                  key: const Key('hangar-search-clear'),
                  tooltip: 'Clear search',
                  onPressed: () => cubit.search(''),
                  icon: const Icon(Icons.close),
                ),
          border: const OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(28)),
          ),
        ),
      ),
    );
  }
}

class _FilterRadio extends StatelessWidget {
  const _FilterRadio({required this.filter, required this.enabled});

  final LibraryFilter filter;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Radio<LibraryFilter>(
            key: Key('hangar-filter-${filter.name}'),
            value: filter,
            enabled: enabled,
          ),
          Text(
            filter.label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: enabled ? null : theme.disabledColor,
            ),
          ),
        ],
      ),
    );
  }
}

/// One box of a grid; greyed out and dead when [onTap] is null.
class HangarBox extends StatelessWidget {
  /// Creates a box showing [label] and, under it, [detail].
  const HangarBox({required this.label, this.detail, this.onTap, super.key});

  /// The name in the box.
  final String label;

  /// A second, smaller line.
  final String? detail;

  /// What a tap does; null for an empty box.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = onTap != null;
    final colour = enabled ? null : theme.disabledColor;
    final more = detail;
    return Card.filled(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        enabled: enabled,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 68),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleSmall?.copyWith(color: colour),
                  ),
                  if (more != null)
                    Text(
                      more,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// [boxes] two to a row, each row as tall as its tallest box.
class HangarGrid extends StatelessWidget {
  /// Creates the grid.
  const HangarGrid(this.boxes, {super.key});

  /// The boxes, in reading order.
  final List<Widget> boxes;

  @override
  Widget build(BuildContext context) => Column(
    spacing: 10,
    children: [
      for (var i = 0; i < boxes.length; i += 2)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Expanded(child: boxes[i]),
              Expanded(
                child: i + 1 < boxes.length
                    ? boxes[i + 1]
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
    ],
  );
}

/// How many checklists a box stands for, as its second line.
String checklistCount(int count) =>
    count == 1 ? '1 checklist' : '$count checklists';

/// The eight categories; the empty ones are greyed out.
class CategoryGrid extends StatelessWidget {
  /// Creates the grid.
  const CategoryGrid({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<HangarCubit>().state;
    return HangarGrid([
      for (final category in AircraftCategory.values)
        HangarBox(
          key: Key('hangar-category-${category.name}'),
          label: category.label,
          onTap: state.inCategory(category).isEmpty
              ? null
              : () => context.push(Routes.categoryPath(category.name)),
        ),
    ]);
  }
}

/// Opens the installed [entry] and goes to its list of checklists.
Future<void> openInstalled(BuildContext context, LibraryEntry entry) async {
  final home = context.read<HomeCubit>();
  final router = GoRouter.of(context);
  await home.openEntry(entry);
  router.go(Routes.home);
  unawaited(router.push(Routes.list));
}

/// Asks, then removes [entry] from the device.
Future<void> _remove(BuildContext context, LibraryEntry entry) async {
  final hangar = context.read<HangarCubit>();
  final home = context.read<HomeCubit>();
  final wasOpen = home.openId == entry.id;
  final remove = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Remove ${entry.title}?'),
      content: const Text('The checklist is removed from this device.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Remove'),
        ),
      ],
    ),
  );
  if (remove != true) return;
  await hangar.remove(entry.id);
  if (wasOpen) home.closed();
}

/// The aircraft [entry] as a box: a tap opens it, the bin removes it.
class AircraftBox extends StatelessWidget {
  /// Creates the box.
  const AircraftBox(this.entry, {this.showManufacturer = false, super.key});

  /// The installed checklist.
  final LibraryEntry entry;

  /// Whether to name the manufacturer too.
  final bool showManufacturer;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      HangarBox(
        label: showManufacturer ? entry.title : entry.aircraft,
        detail: checklistCount(1),
        onTap: () => openInstalled(context, entry),
      ),
      Positioned(
        right: 0,
        top: 0,
        child: IconButton(
          tooltip: 'Remove ${entry.title}',
          iconSize: 18,
          onPressed: () => _remove(context, entry),
          icon: const Icon(Icons.delete_outline),
        ),
      ),
    ],
  );
}

/// What the loaded aircraft's checklist needs: installing, or updating when the
/// simulator's file differs from the installed one. Empty otherwise.
class SimulatorOffer extends StatelessWidget {
  /// Creates the offer.
  const SimulatorOffer({super.key});

  @override
  Widget build(BuildContext context) {
    final connection = _watchConnection(context);
    final live = switch (connection) {
      LinkConnected(:final aircraft) => aircraft,
      LinkAircraftChanged(:final live) => live,
      _ => null,
    };
    if (live == null || live.checklistPath == null) {
      return const SizedBox.shrink();
    }
    final entry = context.select(
      (HangarCubit c) => c.state.entries
          .where((e) => e.aircraftPath == live.aircraftPath)
          .firstOrNull,
    );
    final differs =
        entry != null &&
        (entry.checklistModified != live.checklistModified ||
            entry.checklistSize != live.checklistSize);
    if (entry != null && !differs) return const SizedBox.shrink();
    final install = _maybeInstall(context);
    if (install == null) return const SizedBox.shrink();
    return Card.outlined(
      key: const Key('hangar-offer'),
      margin: EdgeInsets.zero,
      child: ListTile(
        title: Text(entry?.title ?? live.developerName),
        subtitle: Text(
          differs ? 'Different checklist available' : 'Not installed',
        ),
        trailing: OutlinedButton(
          key: const Key('hangar-offer-button'),
          onPressed: () async {
            if (entry == null) {
              install.start();
              return;
            }
            await install.update(entry);
          },
          child: Text(differs ? 'Update' : 'Install'),
        ),
      ),
    );
  }
}

InstallCubit? _maybeInstall(BuildContext context) {
  try {
    return context.read<InstallCubit>();
  } on ProviderNotFoundException {
    return null;
  }
}

/// What the search found, in place of a grid while there is search text.
class SearchResults extends StatelessWidget {
  /// Creates the results, or [otherwise] when nothing is searched for.
  const SearchResults({required this.otherwise, super.key});

  /// The grid to show without a search.
  final Widget otherwise;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<HangarCubit>().state;
    if (state.query.trim().isEmpty) return otherwise;
    final matches = state.matches;
    if (matches.isEmpty) {
      return const Text('No aircraft found.', textAlign: TextAlign.center);
    }
    return HangarGrid([
      for (final entry in matches) AircraftBox(entry, showManufacturer: true),
    ]);
  }
}
