import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../domain/models/library/aircraft_category.dart';
import '../../../domain/models/library/library_entry.dart';
import '../../../utils/result.dart';
import '../../home/cubit/hangar_cubit.dart';
import '../../home/cubit/hangar_state.dart';
import '../../home/cubit/home_cubit.dart';

/// What is being dragged: one checklist, or a manufacturer's folder with the
/// checklists in it.
typedef _Dragged = ({String label, List<LibraryEntry> entries, bool folder});

const _indent = 24.0;

/// The installed checklists as folders: category, manufacturer, checklist. A
/// checklist or a manufacturer is held and dragged to move it; categories are
/// fixed.
class EditChecklistsScreen extends StatefulWidget {
  /// Creates the page.
  const EditChecklistsScreen({super.key});

  @override
  State<EditChecklistsScreen> createState() => _EditChecklistsScreenState();
}

class _EditChecklistsScreenState extends State<EditChecklistsScreen> {
  // Folders start open; these are the ones the user closed.
  final _closed = <String>{};
  // Categories showing every manufacturer, empty ones too.
  final _revealed = <AircraftCategory>{};
  // Manufacturer folders this page took a checklist from: they stay, even
  // empty, so that it can be dragged back.
  final _kept = <String>{};
  // Empty folders shown at half size. They are never hidden, which would look
  // like removed.
  final _small = <String>{};
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _toggle(String folder) => setState(() {
    if (!_closed.remove(folder)) _closed.add(folder);
  });

  static String _folder(AircraftCategory category, String maker) =>
      '${category.name}/$maker';

  /// The manufacturers shown under [category]: those with checklists, those
  /// this page emptied, and all the others when they are asked for.
  Set<String> _makers(HangarState state, AircraftCategory category) {
    final prefix = '${category.name}/';
    return {
      for (final e in state.entries)
        if (e.category == category) e.manufacturer,
      for (final folder in _kept)
        if (folder.startsWith(prefix)) folder.substring(prefix.length),
      if (_revealed.contains(category)) ...state.lists.of(category),
    };
  }

  /// Shows every manufacturer of [category], or goes back to those it had, with
  /// the emptied ones at half size.
  void _toggleEmpty(AircraftCategory category) => setState(() {
    final prefix = '${category.name}/';
    if (_revealed.add(category)) {
      _closed.remove(category.name);
      _small.removeWhere((f) => f.startsWith(prefix));
    } else {
      _revealed.remove(category);
      _small.addAll(_kept.where((f) => f.startsWith(prefix)));
    }
  });

  /// Keeps the folder [entry] is in, before it leaves it.
  void _keep(LibraryEntry entry) {
    final folder = _folder(entry.category, entry.manufacturer);
    _small.remove(folder);
    _kept.add(folder);
  }

  /// Scrolls while something is held near the top or the bottom.
  void _dragged(DragUpdateDetails details) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !_scroll.hasClients) return;
    final y = box.globalToLocal(details.globalPosition).dy;
    final step = y < 120 ? -12.0 : (y > box.size.height - 80 ? 12.0 : 0.0);
    if (step == 0) return;
    _scroll.jumpTo(
      (_scroll.offset + step).clamp(0.0, _scroll.position.maxScrollExtent),
    );
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _refile(
    LibraryEntry entry, {
    AircraftCategory? category,
    String? manufacturer,
    String? aircraft,
  }) async {
    final home = context.read<HomeCubit>();
    _keep(entry);
    final result = await context.read<HangarCubit>().refile(
      entry,
      category: category,
      manufacturer: manufacturer,
      aircraft: aircraft,
    );
    switch (result) {
      case Ok(:final value):
        await home.refiled(value);
      case Error(:final error):
        _say(error.message);
      case null:
    }
  }

  Future<void> _move(
    _Dragged dragged,
    AircraftCategory category, [
    String? manufacturer,
  ]) async {
    for (final entry in dragged.entries) {
      await _refile(entry, category: category, manufacturer: manufacturer);
      if (!mounted) return;
    }
  }

  Future<void> _remove(String label, List<LibraryEntry> entries) async {
    final cubit = context.read<HangarCubit>();
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove?'),
        content: Text(
          entries.length == 1
              ? '$label will be removed.'
              : '$label and its ${entries.length} checklists will be removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('edit-remove-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    for (final entry in entries) {
      _keep(entry);
      await cubit.remove(entry.id);
    }
  }

  Future<void> _edit(LibraryEntry entry) async {
    final lists = context.read<HangarCubit>().state.lists;
    final typed = await showDialog<({String manufacturer, String aircraft})>(
      context: context,
      builder: (_) =>
          _EditDialog(entry: entry, manufacturers: lists.of(entry.category)),
    );
    if (typed == null || !mounted) return;
    await _refile(
      entry,
      manufacturer: typed.manufacturer,
      aircraft: typed.aircraft,
    );
  }

  Future<void> _renameFolder(String from) async {
    final cubit = context.read<HangarCubit>();
    final to = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(from),
    );
    if (to == null) return;
    final entries = cubit.state.entries
        .where((e) => e.manufacturer == from)
        .toList();
    final refused = await cubit.renameManufacturer(from, to);
    if (refused != null) return _say(refused);
    if (!mounted) return;
    // The old name has no folder to keep.
    _kept.removeWhere((f) => f.endsWith('/$from'));
    final home = context.read<HomeCubit>();
    for (final e in entries) {
      await home.refiled(
        e.filed(
          category: e.category,
          manufacturer: to.trim(),
          aircraft: e.aircraft,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<HangarCubit>().state;
    return Scaffold(
      appBar: AppBar(title: const Text('Edit checklists')),
      body: SafeArea(
        child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
          children: [
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Press and hold to move. Tap a checklist to change its name. '
                'Double-tap a category to show all its manufacturers.',
              ),
            ),
            for (final category in AircraftCategory.values)
              ..._category(state, category),
          ],
        ),
      ),
    );
  }

  List<Widget> _category(HangarState state, AircraftCategory category) {
    final theme = Theme.of(context);
    final entries = state.entries.where((e) => e.category == category);
    final makers = <String, List<LibraryEntry>>{};
    for (final maker in _makers(state, category)) {
      makers[maker] = [];
    }
    for (final e in entries) {
      makers.putIfAbsent(e.manufacturer, () => []).add(e);
    }
    final names = makers.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final open = !_closed.contains(category.name) && names.isNotEmpty;
    return [
      _Target(
        key: Key('edit-category-${category.name}'),
        accepts: (d) => d.entries.any((e) => e.category != category),
        onDrop: (d) => _move(d, category),
        child: InkWell(
          onTap: () => _toggle(category.name),
          onDoubleTap: () => _toggleEmpty(category),
          child: ListTile(
            dense: true,
            leading: Icon(open ? Icons.folder_open : Icons.folder),
            title: Text(category.label, style: theme.textTheme.titleMedium),
            textColor: entries.isEmpty ? theme.colorScheme.outline : null,
            iconColor: entries.isEmpty ? theme.colorScheme.outline : null,
          ),
        ),
      ),
      if (open)
        for (final maker in names)
          ..._maker(state, category, maker, makers[maker]!),
    ];
  }

  List<Widget> _maker(
    HangarState state,
    AircraftCategory category,
    String maker,
    List<LibraryEntry> entries,
  ) {
    final folder = _folder(category, maker);
    final label = maker.isEmpty ? 'No manufacturer' : maker;
    final open = !_closed.contains(folder);
    final sorted = [...entries]
      ..sort(
        (a, b) => a.aircraft.toLowerCase().compareTo(b.aircraft.toLowerCase()),
      );
    return [
      _Target(
        key: Key('edit-maker-$folder'),
        accepts: (d) =>
            !d.folder &&
            d.entries.any(
              (e) => e.category != category || e.manufacturer != maker,
            ),
        onDrop: (d) => _move(d, category, maker),
        child: sorted.isEmpty
            ? _emptyFolder(folder, label)
            : _row(
                depth: 1,
                dragged: (label: label, entries: sorted, folder: true),
                icon: open ? Icons.folder_open : Icons.folder,
                onTap: () => _toggle(folder),
                actions: [
                  // The built-in names cannot be changed (D-127).
                  if (state.lists.isAdded(maker))
                    IconButton(
                      tooltip: 'Rename $label',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _renameFolder(maker),
                    ),
                  IconButton(
                    tooltip: 'Remove $label',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _remove(label, sorted),
                  ),
                ],
              ),
      ),
      if (open)
        for (final entry in sorted)
          _row(
            depth: 2,
            key: Key('edit-entry-${entry.id}'),
            dragged: (label: entry.aircraft, entries: [entry], folder: false),
            icon: Icons.description_outlined,
            onTap: () => _edit(entry),
            actions: [
              IconButton(
                tooltip: 'Remove ${entry.title}',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _remove(entry.title, [entry]),
              ),
            ],
          ),
    ];
  }

  /// A manufacturer with nothing in it: something to drop on, which a tap
  /// shrinks to half size and back.
  Widget _emptyFolder(String folder, String label) {
    final theme = Theme.of(context);
    final grey = theme.colorScheme.outline;
    final small = _small.contains(folder);
    final scale = small ? 0.5 : 1.0;
    final style = theme.textTheme.bodyMedium!;
    return InkWell(
      onTap: () => setState(() {
        if (!_small.remove(folder)) _small.add(folder);
      }),
      child: Container(
        height: 48 * scale,
        padding: const EdgeInsets.only(left: 16 + _indent),
        child: Row(
          spacing: 16 * scale,
          children: [
            Icon(Icons.folder_outlined, size: 24 * scale, color: grey),
            Text(
              label,
              style: style.copyWith(
                color: grey,
                fontSize: (style.fontSize ?? 14) * scale,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A row that a tap opens and a held finger picks up.
  Widget _row({
    required int depth,
    required _Dragged dragged,
    required IconData icon,
    required VoidCallback onTap,
    required List<Widget> actions,
    Key? key,
  }) {
    final tile = ListTile(
      key: key,
      dense: true,
      contentPadding: EdgeInsets.only(left: 16 + depth * _indent, right: 4),
      leading: Icon(icon),
      title: Text(dragged.label),
      onTap: onTap,
      trailing: Row(mainAxisSize: MainAxisSize.min, children: actions),
    );
    return LongPressDraggable<_Dragged>(
      data: dragged,
      delay: const Duration(milliseconds: 300),
      // Above the finger, which would otherwise hide it. Where it is dropped
      // is still decided by the finger.
      dragAnchorStrategy: (_, _, _) => const Offset(48, 96),
      onDragUpdate: _dragged,
      feedback: _Held(label: dragged.label, icon: icon),
      childWhenDragging: Opacity(opacity: 0.4, child: tile),
      child: tile,
    );
  }
}

/// What follows the finger, large enough to read.
class _Held extends StatelessWidget {
  const _Held({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      key: const Key('edit-held'),
      elevation: 8,
      color: theme.colorScheme.primaryContainer,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Icon(icon, size: 32, color: theme.colorScheme.onPrimaryContainer),
            Text(
              label,
              style: theme.textTheme.headlineSmall?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A folder something can be dropped on, marked while it would take it.
class _Target extends StatelessWidget {
  const _Target({
    required this.accepts,
    required this.onDrop,
    required this.child,
    super.key,
  });

  final bool Function(_Dragged) accepts;
  final void Function(_Dragged) onDrop;
  final Widget child;

  @override
  Widget build(BuildContext context) => DragTarget<_Dragged>(
    onWillAcceptWithDetails: (details) => accepts(details.data),
    onAcceptWithDetails: (details) => onDrop(details.data),
    builder: (context, over, _) {
      final scheme = Theme.of(context).colorScheme;
      return Material(
        color: over.isEmpty ? Colors.transparent : scheme.primaryContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: over.isEmpty
              ? BorderSide.none
              : BorderSide(color: scheme.primary, width: 3),
        ),
        child: child,
      );
    },
  );
}

class _EditDialog extends StatefulWidget {
  const _EditDialog({required this.entry, required this.manufacturers});

  final LibraryEntry entry;
  final List<String> manufacturers;

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late final _maker = TextEditingController(text: widget.entry.manufacturer);
  late final _name = TextEditingController(text: widget.entry.aircraft);

  @override
  void dispose() {
    _maker.dispose();
    _name.dispose();
    super.dispose();
  }

  void _save() {
    if (_name.text.trim().isEmpty) return;
    Navigator.of(context)
        .pop((manufacturer: _maker.text, aircraft: _name.text));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        TextField(
          key: const Key('edit-manufacturer'),
          controller: _maker,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            labelText: 'Manufacturer',
            suffixIcon: PopupMenuButton<String>(
              tooltip: 'Pick a manufacturer',
              icon: const Icon(Icons.arrow_drop_down),
              onSelected: (value) => _maker.text = value,
              itemBuilder: (context) => [
                for (final m in widget.manufacturers)
                  PopupMenuItem(value: m, child: Text(m)),
              ],
            ),
          ),
        ),
        TextField(
          key: const Key('edit-name'),
          controller: _name,
          decoration: const InputDecoration(labelText: 'Name'),
          onSubmitted: (_) => _save(),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const Key('edit-save'),
        onPressed: _save,
        child: const Text('Save'),
      ),
    ],
  );
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog(this.name);

  final String name;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _name = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Rename manufacturer'),
    content: TextField(
      controller: _name,
      autofocus: true,
      onSubmitted: (value) => Navigator.of(context).pop(value),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_name.text),
        child: const Text('Save'),
      ),
    ],
  );
}
