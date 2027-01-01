import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../domain/models/library/aircraft_category.dart';
import '../../../domain/models/library/checklist_download.dart';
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

/// The connection state, or null without a connection (file and sample
/// sources). Rebuilds the caller when it changes.
ConnectionViewState? _watchConnection(BuildContext context) {
  try {
    return context.watch<ConnectionCubit>().state;
  } on ProviderNotFoundException {
    return null;
  }
}

/// A titled part of the home page: its name down the side, then [child].
class HomeGroup extends StatelessWidget {
  /// Creates the group.
  const HomeGroup({required this.label, required this.child, super.key});

  /// The name on the side strip.
  final String label;

  /// What the group holds, centred when there is room to spare.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card.filled(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: theme.colorScheme.surfaceContainerLow,
      // The strip is laid behind the content, so that it is as tall as the
      // group whether that is given a height or takes its own.
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: _stripWidth,
            child: ColoredBox(
              color: theme.colorScheme.outlineVariant,
              child: Center(
                child: RotatedBox(
                  quarterTurns: 3,
                  // A short group shrinks its name rather than cut it.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Semantics(
                      header: true,
                      child: Text(
                        label.toUpperCase(),
                        maxLines: 1,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.onSurface,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(_stripWidth + 12, 12, 12, 12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [child],
            ),
          ),
        ],
      ),
    );
  }
}

const _stripWidth = 34.0;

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
          Padding(
            key: const Key('hangar-none'),
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'No Checklist Selected',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          Padding(
            key: const Key('hangar-current'),
            padding: const EdgeInsets.all(4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(_title(current), style: theme.textTheme.headlineMedium),
                const SizedBox(height: 16),
                Text(
                  '${current.title} · ${current.done} of ${current.total}',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 16),
                LinearProgressIndicator(
                  value: current.total == 0 ? 0 : current.done / current.total,
                  semanticsLabel: 'Checklist progress',
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  key: const Key('hangar-continue'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                  ),
                  onPressed: () => context
                    ..push(Routes.list)
                    ..push(Routes.detailPath(current.name)),
                  icon: const Icon(Icons.chevron_right),
                  label: const Text('Continue'),
                ),
              ],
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
      color: Theme.of(context).colorScheme.surface,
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

/// The Hangar: folder tabs over the installed aircraft, and the looking glass
/// that opens the search.
class HangarTabs extends StatelessWidget {
  /// Creates the tabs.
  const HangarTabs({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = context.watch<HangarCubit>().state;
    final shown = state.shownTab;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          spacing: 4,
          children: [
            for (final tab in HangarTab.values)
              Expanded(
                // "Manufacturer" is the longest word.
                flex: tab == HangarTab.manufacturer ? 4 : 3,
                child: _FolderTab(
                  key: Key('hangar-tab-${tab.name}'),
                  label: tab.label,
                  selected: tab == shown,
                  onTap: () => context.read<HangarCubit>().setTab(tab),
                ),
              ),
            // Opens its own page, so it is never the selected one.
            Expanded(
              flex: 2,
              child: _FolderTab(
                key: const Key('hangar-tab-edit'),
                label: 'Edit',
                selected: false,
                onTap: () => context.push(Routes.editChecklists),
              ),
            ),
            IconButton(
              key: const Key('hangar-search-open'),
              tooltip: 'Search checklists',
              color: theme.colorScheme.primary,
              onPressed: () => _search(context),
              icon: const Icon(Icons.search),
            ),
          ],
        ),
        Container(
          constraints: const BoxConstraints(minHeight: 300),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(
                shown == HangarTab.values.first ? 0 : 12,
              ),
              topRight: const Radius.circular(12),
              bottomLeft: const Radius.circular(12),
              bottomRight: const Radius.circular(12),
            ),
          ),
          child: switch (shown) {
            HangarTab.favorites => AircraftList(
              state.favorites,
              empty: 'Tap the star on an aircraft to add it here.',
            ),
            HangarTab.name => AircraftList(
              state.byName,
              empty: 'Nothing is installed yet.',
            ),
            HangarTab.category => const CategoryGrid(),
            HangarTab.manufacturer => const ManufacturerGrid(),
          },
        ),
      ],
    );
  }
}

class _FolderTab extends StatelessWidget {
  const _FolderTab({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
    );
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? theme.colorScheme.surfaceContainerHighest
            : Colors.transparent,
        shape: selected
            ? shape
            : shape.copyWith(
                side: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: selected ? 48 : 40,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: selected
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One installed aircraft: a tap opens it, the star marks it, a swipe to the left
/// removes it.
class AircraftRow extends StatelessWidget {
  /// Creates the row.
  const AircraftRow(this.entry, {super.key});

  /// The installed checklist.
  final LibraryEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Dismissible(
        key: Key('swipe-${entry.id}'),
        direction: DismissDirection.endToStart,
        confirmDismiss: (_) => _confirmRemove(context, entry),
        onDismissed: (_) => _remove(context, entry),
        background: ColoredBox(
          color: theme.colorScheme.errorContainer,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: 8,
              children: [
                Text(
                  'Remove',
                  style: TextStyle(color: theme.colorScheme.onErrorContainer),
                ),
                Icon(
                  Icons.delete_outline,
                  color: theme.colorScheme.onErrorContainer,
                ),
              ],
            ),
          ),
        ),
        child: Material(
          color: theme.colorScheme.surface,
          child: ListTile(
            key: Key('aircraft-${entry.id}'),
            leading: const Icon(Icons.flight),
            title: Text(entry.title),
            subtitle: Text(entry.category.label),
            onTap: () => openInstalled(context, entry),
            trailing: IconButton(
              tooltip: entry.favorite
                  ? 'Remove ${entry.title} from favorites'
                  : 'Add ${entry.title} to favorites',
              isSelected: entry.favorite,
              color: entry.favorite ? theme.colorScheme.primary : null,
              onPressed: () =>
                  context.read<HangarCubit>().toggleFavorite(entry),
              icon: const Icon(Icons.star_border),
              selectedIcon: const Icon(Icons.star),
            ),
          ),
        ),
      ),
    );
  }
}

/// [entries] one under another, or [empty] when there are none.
class AircraftList extends StatelessWidget {
  /// Creates the list.
  const AircraftList(this.entries, {required this.empty, super.key});

  /// What to list.
  final List<LibraryEntry> entries;

  /// What to say instead of an empty list.
  final String empty;

  @override
  Widget build(BuildContext context) => entries.isEmpty
      ? Padding(
          padding: const EdgeInsets.all(24),
          child: Text(empty, textAlign: TextAlign.center),
        )
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [for (final entry in entries) AircraftRow(entry)],
        );
}

/// The manufacturers that have something installed.
class ManufacturerGrid extends StatelessWidget {
  /// Creates the grid.
  const ManufacturerGrid({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<HangarCubit>().state;
    final unnamed = state.madeBy('');
    if (state.entries.isEmpty) {
      return const AircraftList([], empty: 'Nothing is installed yet.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        HangarGrid([
          for (final name in state.manufacturers)
            HangarBox(
              key: Key('hangar-maker-$name'),
              label: name,
              detail: checklistCount(state.madeBy(name).length),
              onTap: () => context.push(Routes.makerPath(name)),
            ),
        ]),
        // An aircraft with no manufacturer has no box to be behind.
        for (final entry in unnamed) AircraftRow(entry),
      ],
    );
  }
}

// The browser is tried on Android and iOS only.
bool get _hasBrowser =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

/// Shows the three ways to add a checklist.
Future<void> showAddSheet(BuildContext context) async {
  ConnectionViewState? connection;
  try {
    connection = context.read<ConnectionCubit>().state;
  } on ProviderNotFoundException {
    // File and sample sources have no connection.
  }
  final install = _maybeInstall(context);
  final connected = connection != null && isLinkConnected(connection);
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              'Add new checklist',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          ListTile(
            key: const Key('library-add-web'),
            leading: const Icon(Icons.public),
            title: const Text('Get checklists'),
            subtitle: _hasBrowser
                ? null
                : const Text('Not on this device: use Import file'),
            enabled: _hasBrowser && install != null,
            onTap: () => Navigator.of(context).pop('web'),
          ),
          ListTile(
            key: const Key('library-add-sim'),
            leading: const Icon(Icons.flight),
            title: const Text('Install from simulator'),
            enabled: connected && install != null,
            onTap: () => Navigator.of(context).pop('sim'),
          ),
          ListTile(
            key: const Key('library-add-file'),
            leading: const Icon(Icons.file_open_outlined),
            title: const Text('Import file'),
            enabled: install != null,
            onTap: () => Navigator.of(context).pop('file'),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted) return;
  switch (choice) {
    case 'sim':
      await install?.chooseFromSimulator();
    case 'web':
      final wanted = await context.push<ChecklistDownload>(
        Routes.getChecklists,
      );
      if (wanted != null) await install?.chooseDownload(wanted);
    case 'file':
      await install?.chooseFile();
  }
}

Future<void> _search(BuildContext context) async {
  final hangar = context.read<HangarCubit>()..resetSearch();
  final entry = await showDialog<LibraryEntry>(
    context: context,
    builder: (_) =>
        BlocProvider.value(value: hangar, child: const _SearchDialog()),
  );
  if (entry == null || !context.mounted) return;
  await openInstalled(context, entry);
}

/// The search: a field, the source radios and the results. A double tap on a
/// result, or a tap and then Select, closes it with that entry.
class _SearchDialog extends StatefulWidget {
  const _SearchDialog();

  @override
  State<_SearchDialog> createState() => _SearchDialogState();
}

class _SearchDialogState extends State<_SearchDialog> {
  final _text = TextEditingController();
  String? _picked;

  /// Runs while a second tap on [_picked] counts as a double tap. Waiting for
  /// one with `onDoubleTap` would delay every single tap.
  Timer? _double;

  @override
  void dispose() {
    _double?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _tap(LibraryEntry entry) {
    if (_picked == entry.id && (_double?.isActive ?? false)) {
      Navigator.of(context).pop(entry);
      return;
    }
    _double?.cancel();
    _double = Timer(kDoubleTapTimeout, () {});
    setState(() => _picked = entry.id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cubit = context.read<HangarCubit>();
    final state = context.watch<HangarCubit>().state;
    final matches = state.matches;
    final picked = matches.where((e) => e.id == _picked).firstOrNull;
    return AlertDialog(
      title: const Text('Search checklists'),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            TextField(
              key: const Key('hangar-search'),
              controller: _text,
              autofocus: true,
              onChanged: cubit.search,
              decoration: InputDecoration(
                hintText: 'Aircraft or manufacturer',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: state.query.isEmpty
                    ? null
                    : IconButton(
                        key: const Key('hangar-search-clear'),
                        tooltip: 'Clear search',
                        onPressed: () {
                          _text.clear();
                          cubit.search('');
                        },
                        icon: const Icon(Icons.close),
                      ),
                border: const OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(28)),
                ),
              ),
            ),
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
            if (matches.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('No aircraft found.', textAlign: TextAlign.center),
              ),
            for (final entry in matches)
              Material(
                type: MaterialType.transparency,
                child: ListTile(
                  key: Key('search-result-${entry.id}'),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  selected: entry.id == _picked,
                  selectedTileColor: theme.colorScheme.secondaryContainer,
                  selectedColor: theme.colorScheme.onSecondaryContainer,
                  leading: Icon(
                    entry.id == _picked ? Icons.check : Icons.flight,
                  ),
                  title: Text(entry.title),
                  subtitle: Text(entry.category.label),
                  onTap: () => _tap(entry),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('search-close'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
        FilledButton(
          key: const Key('search-select'),
          onPressed: picked == null
              ? null
              : () => Navigator.of(context).pop(picked),
          child: const Text('Select'),
        ),
      ],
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
      color: theme.colorScheme.surface,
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
/// Asks before a swiped row goes.
Future<bool> _confirmRemove(BuildContext context, LibraryEntry entry) async =>
    await showDialog<bool>(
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
            key: const Key('remove-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    ) ??
    false;

Future<void> _remove(BuildContext context, LibraryEntry entry) async {
  final home = context.read<HomeCubit>();
  final wasOpen = home.openId == entry.id;
  final removing = context.read<HangarCubit>().remove(entry.id);
  if (wasOpen) home.closed();
  await removing;
}
