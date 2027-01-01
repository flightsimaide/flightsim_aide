import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/library/checklist_library_repository.dart';
import '../../../domain/models/library/aircraft_category.dart';
import '../../../domain/models/library/manufacturer_lists.dart';
import '../../connection/widgets/connection_status_indicator.dart';
import '../cubit/manufacturers_cubit.dart';

/// The manufacturers of each category: the built-in ones, locked, and the
/// user's own, which can be added, renamed and removed.
class ManufacturersScreen extends StatelessWidget {
  /// Creates the page.
  const ManufacturersScreen({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) =>
        ManufacturersCubit(context.read<ChecklistLibraryRepository>()),
    child: const _Page(),
  );
}

class _Page extends StatelessWidget {
  const _Page();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Manufacturers'),
        actions: const [ConnectionStatusIndicator()],
      ),
      body: BlocBuilder<ManufacturersCubit, ManufacturerLists>(
        builder: (context, lists) => ListView(
          children: [
            for (final category in AircraftCategory.values)
              ExpansionTile(
                key: Key('makers-${category.name}'),
                title: Text(category.label),
                children: [
                  for (final name in lists.of(category))
                    _Maker(name: name, added: lists.isAdded(name)),
                  ListTile(
                    key: Key('makers-add-${category.name}'),
                    leading: const Icon(Icons.add),
                    title: const Text('Add manufacturer'),
                    onTap: () => _edit(context, category: category),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _Maker extends StatelessWidget {
  const _Maker({required this.name, required this.added});

  final String name;
  final bool added;

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(name),
    trailing: added
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Rename $name',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _edit(context, from: name),
              ),
              IconButton(
                tooltip: 'Remove $name',
                icon: const Icon(Icons.delete_outline),
                onPressed: () =>
                    context.read<ManufacturersCubit>().remove(name),
              ),
            ],
          )
        : const Icon(Icons.lock_outline, semanticLabel: 'Built in'),
  );
}

/// Asks for a name, to add to [category] or to give to [from]. A refused name
/// keeps the dialog open and says why.
Future<void> _edit(
  BuildContext context, {
  AircraftCategory? category,
  String from = '',
}) => showDialog<void>(
  context: context,
  builder: (_) => BlocProvider.value(
    value: context.read<ManufacturersCubit>(),
    child: _NameDialog(category: category, from: from),
  ),
);

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.category, required this.from});

  final AircraftCategory? category;
  final String from;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.from);
  String? _refused;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final cubit = context.read<ManufacturersCubit>();
    final category = widget.category;
    final refused = category != null
        ? await cubit.add(category, _name.text)
        : await cubit.rename(widget.from, _name.text);
    if (!mounted) return;
    if (refused == null) {
      Navigator.of(context).pop();
    } else {
      setState(() => _refused = refused);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.category == null ? 'Rename manufacturer' : 'Add manufacturer',
    ),
    content: TextField(
      key: const Key('makers-name'),
      controller: _name,
      autofocus: true,
      maxLength: 40,
      textCapitalization: TextCapitalization.words,
      decoration: InputDecoration(labelText: 'Name', errorText: _refused),
      onSubmitted: (_) => _save(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const Key('makers-save'),
        onPressed: _save,
        child: const Text('Save'),
      ),
    ],
  );
}
