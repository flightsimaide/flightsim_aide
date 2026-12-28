import 'package:flightsim_aide/domain/models/checklist/checklist.dart';
import 'package:flightsim_aide/domain/models/checklist/checklist_item.dart';
import 'package:flightsim_aide/domain/models/checklist/checklist_progress.dart';
import 'package:flightsim_aide/domain/models/flight_sim/dataref.dart';
import 'package:flightsim_aide/domain/models/flight_sim/item_condition.dart';
import 'package:flightsim_aide/domain/use_cases/autocheck/condition_evaluator.dart';
import 'package:flightsim_aide/domain/use_cases/autocheck/undo_history.dart';
import 'package:flutter_test/flutter_test.dart';

// The undo record of an item (D-113).

ItemCondition _is(String name, double v) => CompareCondition(
  DatarefExpr(Dataref(name)),
  CompareOp.equal,
  NumberExpr(v),
);

ChecklistItem _check(String label, [ItemCondition? c]) =>
    ChecklistItem(ChecklistItemType.check, label, '', const [], const [], c);

void main() {
  final list = Checklist(
    name: 'Start',
    title: 'Start',
    items: [
      _check('a', _is('x/a', 1)),
      _check('b', AndCondition([_is('x/a', 1), _is('x/b', 1)])),
      _check('manual'),
    ],
  );

  ChecklistProgress ticked(Set<int> items) =>
      ChecklistProgress({'Start': items});

  test('a window records the datarefs that changed while it was open', () {
    final h = UndoHistory();
    h.observe(
      checklist: list,
      progress: ticked({}),
      values: const MapValues({'x/a': 0}),
      pointer: 0,
    );
    h.observe(
      checklist: list,
      progress: ticked({0}),
      values: const MapValues({'x/a': 1}),
      pointer: 1,
    );
    expect(h.take('Start', 0), {'x/a': 0});
    expect(h.take('Start', 0), isEmpty, reason: 'taken once');
  });

  test('only the later change is kept for an item that reuses a dataref', () {
    final h = UndoHistory();
    h.observe(
      checklist: list,
      progress: ticked({}),
      values: const MapValues({'x/a': 0, 'x/b': 0}),
      pointer: 0,
    );
    // Item 0 ticks with x/a set; item 1 opens with x/a already 1.
    h.observe(
      checklist: list,
      progress: ticked({0}),
      values: const MapValues({'x/a': 1, 'x/b': 0}),
      pointer: 1,
    );
    h.observe(
      checklist: list,
      progress: ticked({0, 1}),
      values: const MapValues({'x/a': 1, 'x/b': 1}),
      pointer: 2,
    );
    expect(h.take('Start', 1), {'x/b': 0}, reason: 'x/a did not change here');
    expect(h.take('Start', 0), {'x/a': 0});
  });

  test(
    'an item with no condition, or one that changed nothing, has no record',
    () {
      final h = UndoHistory();
      h.observe(
        checklist: list,
        progress: ticked({}),
        values: const MapValues({'x/a': 1}),
        pointer: 0,
      );
      h.observe(
        checklist: list,
        progress: ticked({0}),
        values: const MapValues({'x/a': 1}),
        pointer: 2,
      );
      expect(h.take('Start', 0), isEmpty);
      expect(h.take('Start', 2), isEmpty);
    },
  );

  test('a skipped item is passed over without a record', () {
    final h = UndoHistory();
    h.observe(
      checklist: list,
      progress: ticked({}),
      values: const MapValues({'x/a': 0}),
      pointer: 0,
    );
    h.observe(
      checklist: list,
      progress: ticked({}),
      values: const MapValues({'x/a': 1}),
      pointer: 1,
    );
    expect(h.take('Start', 0), isEmpty);
  });

  test('rebase keeps the undo itself from counting as a change', () {
    final h = UndoHistory();
    h.observe(
      checklist: list,
      progress: ticked({}),
      values: const MapValues({'x/a': 0}),
      pointer: 0,
    );
    h.observe(
      checklist: list,
      progress: ticked({0}),
      values: const MapValues({'x/a': 1}),
      pointer: 2,
    );
    h.take('Start', 0);
    h.rebase(list, 0, const MapValues({'x/a': 1}), const {'x/a': 0});
    h.observe(
      checklist: list,
      progress: ticked({0}),
      values: const MapValues({'x/a': 0}),
      pointer: 2,
    );
    expect(h.take('Start', 0), isEmpty);
  });

  test('names the plugin denies are never followed', () {
    expect(UndoHistory.isWritable('sim/cockpit/x'), isTrue);
    expect(UndoHistory.isWritable('sim/operation/x'), isFalse);
    expect(UndoHistory.isWritable('CL650/sw/a_value'), isFalse);
    expect(UndoHistory.isWritable('CL650/sw/a'), isTrue);
    expect(UndoHistory.isWritable('other/sw/a_value'), isTrue);
  });
}
