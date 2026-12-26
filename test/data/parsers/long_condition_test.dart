import 'package:flightsim_aide/data/parsers/aircraft_workflow_parser.dart';
import 'package:flightsim_aide/domain/models/flight_sim/dataref.dart';
import 'package:flightsim_aide/domain/use_cases/autocheck/condition_evaluator.dart';
import 'package:flightsim_aide/domain/use_cases/autocheck/signals_for.dart';
import 'package:flutter_test/flutter_test.dart';

// An item that is met only when hundreds of datarefs have their right value
// (an aircraft with one dataref per circuit breaker or overhead switch). The
// names here are made up: nothing in this file belongs to an aircraft.

const _parser = AircraftWorkflowParser();
const _eval = ConditionEvaluator();

String _name(int i) => 'test/panel/item_$i/state';

String _line(int atoms) =>
    'sw_item:ALL IN|CHECKED:${[for (var i = 0; i < atoms; i++) '${_name(i)}:0'].join('&&')}';

Map<String, double?> _values(int atoms, {double v = 0}) => {
  for (var i = 0; i < atoms; i++) _name(i): v,
};

void main() {
  for (final atoms in [128, 397, 504]) {
    group('$atoms atoms joined by && on one line', () {
      late final doc = _parser.parse('sw_checklist:A\n${_line(atoms)}');

      test('parses with no warning and one condition', () {
        expect(doc.warnings, isEmpty);
        expect(doc.checklists.single.items.single.condition, isNotNull);
      });

      test('the checklist needs each name once, in order', () {
        final signals = signalsFor(doc.checklists.single);
        expect(signals, hasLength(atoms));
        expect(signals.first, Dataref(_name(0)));
        expect(signals.last, Dataref(_name(atoms - 1)));
      });

      test('met when every value is right', () {
        final c = doc.checklists.single.items.single.condition!;
        expect(
          _eval.evaluate(c, MapValues(_values(atoms)), ConditionState()),
          Tri.met,
        );
      });

      test('not met when one value is wrong, wherever it is', () {
        final c = doc.checklists.single.items.single.condition!;
        for (final i in [0, atoms ~/ 2, atoms - 1]) {
          final v = _values(atoms)..[_name(i)] = 1;
          expect(
            _eval.evaluate(c, MapValues(v), ConditionState()),
            Tri.notMet,
            reason: 'item $i is wrong',
          );
        }
      });

      test('unknown while one value is missing, even if another is wrong', () {
        final c = doc.checklists.single.items.single.condition!;
        final v = _values(atoms)
          ..[_name(1)] = null
          ..[_name(atoms - 1)] = 1;
        expect(_eval.evaluate(c, MapValues(v), ConditionState()), Tri.unknown);
      });

      test('a thousand evaluations are fast (about 20 ms measured)', () {
        final c = doc.checklists.single.items.single.condition!;
        final values = MapValues(_values(atoms));
        final watch = Stopwatch()..start();
        for (var i = 0; i < 1000; i++) {
          _eval.evaluate(c, values, ConditionState());
        }
        watch.stop();
        // Measured at a few milliseconds on a development machine; the bound
        // is loose so a slow runner does not fail it.
        expect(watch.elapsedMilliseconds, lessThan(5000));
      });
    });
  }

  test('more atoms than any checklist needs still parse without a crash', () {
    final doc = _parser.parse('sw_checklist:A\n${_line(1001)}');
    final item = doc.checklists.single.items.single;
    // The 1000-atom limit of GRAMMAR.md O12 is for the steps of a sequence;
    // a plain condition has none. Either way it must never throw.
    expect(doc.warnings.isNotEmpty || item.condition != null, isTrue);
  });
}
