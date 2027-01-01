import '../../models/checklist/checklist.dart';
import '../../models/checklist/checklist_progress.dart';
import '../../models/flight_sim/dataref.dart';
import 'condition_evaluator.dart';

/// What the sim changed while an item was the one auto waited on, so that
/// unticking the item can put those datarefs back (D-113).
///
/// An item's *window* opens when it becomes the pointer item and closes when it
/// is ticked (by auto or by hand). The datarefs of its condition whose value
/// differs from the start of the window are what the window changed; the values
/// they had at the start are kept as the item's undo record. The record only
/// holds changes of that window: a dataref set during an earlier item and used
/// again by this item's condition is put back to what it was when this item's
/// window opened, not further back. Unticking the earlier item then undoes the
/// earlier window.
///
/// Only the datarefs a plain condition reads are followed. A condition that
/// remembers something (change, crossing, sequence) or waits for time has
/// nothing sensible to put back, and an item with no condition has no datarefs.
class UndoHistory {
  final Map<String, Map<String, double>> _open = {};
  final Map<String, Map<String, double>> _records = {};

  static String _key(String name, int index) => '$name\u0000$index';

  /// Whether the plugin lets a client write [name] (`PROTOCOL.md` section 12):
  /// not the areas it denies, and not the CL650 raw switch states, which crash
  /// the aircraft's plugin when written.
  static bool isWritable(String name) {
    const denied = [
      'sim/operation/',
      'sim/system/',
      'sim/replay/',
      'sim/network/',
    ];
    if (denied.any(name.startsWith)) return false;
    if (name.startsWith('CL650/') && name.endsWith('_value')) return false;
    return true;
  }

  static bool _same(double a, double b) =>
      (a - b).abs() <= 1e-6 * (1 + a.abs() + b.abs());

  Map<String, double> _snapshot(Checklist checklist, int index, ValueLookup v) {
    final condition = checklist.items[index].condition;
    if (condition == null || condition.needsMemory || condition.usesTime) {
      return const {};
    }
    final out = <String, double>{};
    for (final dataref in condition.signals) {
      final value = v.valueOf(dataref);
      if (value != null && isWritable(dataref.wireName)) {
        out[dataref.wireName] = value;
      }
    }
    return out;
  }

  /// Looks at [checklist] with the current [values]: closes the window of an
  /// item that was ticked, drops the window of one that was passed over, and
  /// opens one for the pointer item [pointer].
  void observe({
    required Checklist checklist,
    required ChecklistProgress progress,
    required ValueLookup values,
    required int? pointer,
  }) {
    final prefix = '${checklist.name}\u0000';
    for (final key in _open.keys.toList()) {
      if (!key.startsWith(prefix)) continue;
      final index = int.parse(key.substring(prefix.length));
      final start = _open[key]!;
      if (progress.isChecked(checklist.name, index)) {
        final changed = <String, double>{};
        for (final entry in start.entries) {
          final ref = Dataref.tryParse(entry.key);
          final now = ref == null ? null : values.valueOf(ref);
          if (now != null && !_same(now, entry.value)) {
            changed[entry.key] = entry.value;
          }
        }
        _open.remove(key);
        if (changed.isEmpty) {
          _records.remove(key);
        } else {
          _records[key] = changed;
        }
      } else if (index != pointer) {
        _open.remove(key); // skipped or passed over: nothing to undo
      }
    }
    if (pointer != null && !_open.containsKey(_key(checklist.name, pointer))) {
      final start = _snapshot(checklist, pointer, values);
      if (start.isNotEmpty) _open[_key(checklist.name, pointer)] = start;
    }
  }

  /// Takes the undo record of item [index] of [checklist]: the datarefs its
  /// window changed, with the values they had when it opened. The record is
  /// forgotten. Empty when the item changed nothing.
  Map<String, double> take(String checklist, int index) {
    final key = _key(checklist, index);
    _open.remove(key);
    return _records.remove(key) ?? const {};
  }

  /// After the values of [written] were put back for item [index], opens the
  /// window of that item again with them as its start, so the change the undo
  /// itself makes is not taken for a change of the sim.
  void rebase(
    Checklist checklist,
    int index,
    ValueLookup values,
    Map<String, double> written,
  ) {
    final start = {..._snapshot(checklist, index, values), ...written};
    if (start.isNotEmpty) _open[_key(checklist.name, index)] = start;
  }

  /// Forgets everything about [checklist] (Reset).
  void resetChecklist(String checklist) {
    final prefix = '$checklist\u0000';
    _open.removeWhere((key, _) => key.startsWith(prefix));
    _records.removeWhere((key, _) => key.startsWith(prefix));
  }
}
