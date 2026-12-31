import 'package:flutter/material.dart';

/// PROTOTYPE (D-120, `PLAN.md` section 19): the home page's checklist library,
/// where checklists are added, listed and removed. The entries are examples and
/// the three add buttons do nothing yet.
class ChecklistLibrarySection extends StatefulWidget {
  /// Creates the section.
  const ChecklistLibrarySection({super.key});

  @override
  State<ChecklistLibrarySection> createState() =>
      _ChecklistLibrarySectionState();
}

typedef _Entry = ({String name, String source, bool different});

class _ChecklistLibrarySectionState extends State<ChecklistLibrarySection> {
  final List<_Entry> _entries = [
    (name: 'Example jet', source: 'From the simulator', different: true),
    (name: 'Example turboprop', source: 'Downloaded', different: false),
    (name: 'Example trainer', source: 'From this device', different: false),
  ];

  void _notBuilt(String what) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$what is not built yet.')));
  }

  Future<void> _remove(_Entry entry) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${entry.name}?'),
        content: const Text(
          'The checklist and its saved progress are removed from this device.',
        ),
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
    if (remove != true || !mounted) return;
    setState(() => _entries.remove(entry));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('My checklists', style: theme.textTheme.titleMedium),
          Text(
            'Prototype: example entries',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                key: const Key('library-add-web'),
                onPressed: () => _notBuilt('Get checklists'),
                icon: const Icon(Icons.public),
                label: const Text('Get checklists'),
              ),
              FilledButton.tonalIcon(
                key: const Key('library-add-sim'),
                onPressed: () => _notBuilt('Install from simulator'),
                icon: const Icon(Icons.flight),
                label: const Text('Install from simulator'),
              ),
              FilledButton.tonalIcon(
                key: const Key('library-add-file'),
                onPressed: () => _notBuilt('Import file'),
                icon: const Icon(Icons.file_open_outlined),
                label: const Text('Import file'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_entries.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text('No checklist installed yet.'),
            ),
          for (final entry in _entries)
            Card(
              child: ListTile(
                title: Text(entry.name),
                subtitle: Text(
                  entry.different
                      ? '${entry.source}\nDifferent checklist available'
                      : entry.source,
                ),
                isThreeLine: entry.different,
                onTap: () => _notBuilt('Opening a checklist'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (entry.different)
                      TextButton(
                        onPressed: () => _notBuilt('Update'),
                        child: const Text('Update'),
                      ),
                    IconButton(
                      tooltip: 'Remove ${entry.name}',
                      onPressed: () => _remove(entry),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
