import 'dart:math' as math;
import 'dart:typed_data';

import '../../models/flight_sim/dataref.dart';
import '../../models/flight_sim/item_condition.dart';
import 'numeric_equality.dart';

/// The result of evaluating a condition.
enum Tri {
  /// The condition holds.
  met,

  /// The condition does not hold.
  notMet,

  /// A value the condition needs is missing, so nothing can be said
  /// (`GRAMMAR.md` N4, decision D-63).
  unknown,
}

/// Where the evaluator reads dataref values from.
abstract interface class ValueLookup {
  /// The current number of [dataref], or null when the app has no value.
  double? valueOf(Dataref dataref);
}

/// A [ValueLookup] over a map keyed by wire name.
class MapValues implements ValueLookup {
  /// Creates a lookup; a name that is absent or null has no value.
  const MapValues(this.values);

  /// Numbers by wire name (`name` or `name[n]`).
  final Map<String, double?> values;

  @override
  double? valueOf(Dataref dataref) => values[dataref.wireName];
}

enum _Cross { none, init, trig }

/// The memory one condition needs between evaluations: the baseline of each
/// change operator and the state of each crossing (`GRAMMAR.md` O5, O6).
///
/// One [ConditionState] belongs to one condition of one checklist run. It
/// starts empty; the first evaluation is the activation moment that takes the
/// baselines. Create a new one to reset. Keys are the position of the atom in
/// the tree, so the same tree must be evaluated each time.
class ConditionState {
  /// Creates an empty state.
  ConditionState();

  final Map<int, double?> _baselines = {};
  final Map<int, _Cross> _crossings = {};
  final Map<int, int> _stages = {};
  final Set<int> _seen = {};

  /// The step of a [SequenceCondition] being waited for, and when it began
  /// (seconds). A plain condition begins at its first evaluation.
  int _step = 0;
  double? _stepStartedAt;

  /// What the current call was given (see [ConditionEvaluator.evaluate]).
  Map<String, double>? _variables;
  double? _now;

  /// Forgets the memory kept for the atoms of one step.
  void _forgetStep(int step) {
    final low = (step + 1) * _stepKeys;
    bool inStep(int key) => key >= low && key < low + _stepKeys;
    _baselines.removeWhere((key, _) => inStep(key));
    _crossings.removeWhere((key, _) => inStep(key));
    _stages.removeWhere((key, _) => inStep(key));
    _seen.removeWhere(inStep);
  }
}

/// How many atoms one step of a sequence may have: the memory of the atoms of
/// step n is kept under the numbers from (n + 1) * 1000.
const _stepKeys = 1000;

/// Evaluates conditions. Pure apart from the [ConditionState] it is given.
class ConditionEvaluator {
  /// Creates an evaluator.
  const ConditionEvaluator();

  /// Evaluates [condition] against [values], reading and updating [state].
  ///
  /// Every atom is evaluated at every call so the memory of the change and
  /// crossing atoms advances (`GRAMMAR.md` O9, app rule). A value that is
  /// missing makes the whole condition [Tri.unknown], even if another part
  /// would decide (N4): the condition is never partly evaluated.
  ///
  /// [variables] is the checklist run's variables: a capture step writes them
  /// and an expression reads them. Without it a [SequenceCondition] is
  /// [Tri.unknown]. [nowSeconds] is the time for `DELAY_SEC`; without it a
  /// delay is [Tri.unknown].
  Tri evaluate(
    ItemCondition condition,
    ValueLookup values,
    ConditionState state, {
    Map<String, double>? variables,
    double? nowSeconds,
  }) {
    state._variables = variables;
    state._now = nowSeconds;
    try {
      return _node(condition, values, state, _Counter());
    } finally {
      state._variables = null;
      state._now = null;
    }
  }

  Tri _node(
    ItemCondition c,
    ValueLookup values,
    ConditionState state,
    _Counter counter,
  ) {
    switch (c) {
      case AndCondition(:final parts):
        return _combine(parts, values, state, counter, all: true);
      case OrCondition(:final parts):
        return _combine(parts, values, state, counter, all: false);
      case CompareCondition(:final left, :final op, :final right):
        counter.next();
        final a = evaluateExpr(left, values, state._variables);
        final b = evaluateExpr(right, values, state._variables);
        if (a == null || b == null) return Tri.unknown;
        return _tri(switch (op) {
          CompareOp.equal => numbersEqual(a, b),
          CompareOp.notEqual => !numbersEqual(a, b),
          CompareOp.less => a < b,
          CompareOp.greater => a > b,
          CompareOp.lessOrEqual => a <= b,
          CompareOp.greaterOrEqual => a >= b,
        });
      case RangeCondition(:final left, :final low, :final high):
        counter.next();
        final x = evaluateExpr(left, values, state._variables);
        final lo = evaluateExpr(low, values, state._variables);
        final hi = evaluateExpr(high, values, state._variables);
        if (x == null || lo == null || hi == null) return Tri.unknown;
        return _tri(lo <= x && x <= hi);
      case CrossingCondition(:final left, :final from, :final to, :final more):
        final key = counter.next();
        final x = evaluateExpr(left, values, state._variables);
        if (x == null) return Tri.unknown;
        final points = <double>[];
        for (final point in [from, to, ...more]) {
          final v = evaluateExpr(point, values, state._variables);
          if (v == null) return Tri.unknown;
          points.add(v);
        }
        return _tri(_crossing(state, key, x, points));
      case DelayCondition(:final seconds):
        counter.next();
        final now = state._now;
        if (now == null) return Tri.unknown;
        final began = state._stepStartedAt ??= now;
        return _tri(now - began >= seconds);
      case SeenCondition(:final inner):
        // The inner condition is always evaluated, so its own memory moves on.
        final key = counter.next();
        final r = _node(inner, values, state, counter);
        if (r == Tri.met) state._seen.add(key);
        if (state._seen.contains(key)) return Tri.met;
        return r;
      case SequenceCondition(:final steps):
        return _sequence(steps, values, state);
      case ChangeCondition(:final left, :final op, :final amount):
        final key = counter.next();
        final x = evaluateExpr(left, values, state._variables);
        final n = evaluateExpr(amount, values, state._variables);
        // The baseline is the value at the first evaluation. With no value
        // then there is no baseline, for good (O6).
        if (!state._baselines.containsKey(key)) state._baselines[key] = x;
        if (x == null || n == null) return Tri.unknown;
        final base = state._baselines[key];
        if (base == null) return Tri.notMet;
        return _tri(switch (op) {
          ChangeOp.rise => x - base > n,
          ChangeOp.fall => base - x > n,
          ChangeOp.either => (x - base).abs() > n,
        });
    }
  }

  /// Runs the steps in order, from the one waited for (`GRAMMAR.md` O12). A
  /// capture is met at once; a condition step is evaluated with its own
  /// memory, which starts when the step does.
  Tri _sequence(
    List<SequenceStep> steps,
    ValueLookup values,
    ConditionState state,
  ) {
    final variables = state._variables;
    final now = state._now;
    if (variables == null) return Tri.unknown;
    var at = state._step;
    state._stepStartedAt ??= now;
    while (at < steps.length) {
      switch (steps[at]) {
        case CaptureStep(:final name, :final source):
          final v = evaluateExpr(source, values, variables);
          if (v == null) {
            state._step = at;
            return Tri.unknown;
          }
          variables[name] = v;
        case ConditionStep(:final condition):
          final counter = _Counter(base: (at + 1) * _stepKeys);
          final r = _node(condition, values, state, counter);
          if (r != Tri.met) {
            state._step = at;
            return r;
          }
      }
      at++;
      state._stepStartedAt = now;
      state._forgetStep(at);
    }
    state._step = at;
    return Tri.met;
  }

  Tri _combine(
    List<ItemCondition> parts,
    ValueLookup values,
    ConditionState state,
    _Counter counter, {
    required bool all,
  }) {
    // Evaluate every part (no short circuit) so the memory advances.
    final results = [for (final p in parts) _node(p, values, state, counter)];
    if (results.contains(Tri.unknown)) return Tri.unknown;
    final met = all
        ? results.every((r) => r == Tri.met)
        : results.any((r) => r == Tri.met);
    return _tri(met);
  }

  /// The crossing state machine of the plugin (`checkTrig`, O5). A chain of
  /// more than two [points] runs one crossing after the other (O11): when a
  /// stage fires, the next one is armed at once, because the value is then on
  /// the side the next crossing starts from. Only the last stage is true.
  bool _crossing(ConditionState state, int key, double x, List<double> points) {
    var stage = state._stages[key] ?? 0;
    var s = state._crossings[key] ?? _Cross.none;
    final last = points.length - 2;
    final a = points[stage];
    final b = points[stage + 1];
    if (a < b) {
      switch (s) {
        case _Cross.none || _Cross.trig:
          if (x <= a) s = _Cross.init;
        case _Cross.init:
          if (x >= b) s = _Cross.trig;
      }
    } else {
      switch (s) {
        case _Cross.none || _Cross.trig:
          if (x >= a) s = _Cross.init;
        case _Cross.init:
          if (x <= b) s = _Cross.trig;
      }
    }
    if (s == _Cross.trig && stage < last) {
      stage++;
      s = _Cross.init;
    }
    state._stages[key] = stage;
    state._crossings[key] = s;
    return s == _Cross.trig && stage == last;
  }

  /// The number an expression stands for, or null when a dataref it reads has
  /// no value.
  double? evaluateExpr(
    ValueExpr e,
    ValueLookup values, [
    Map<String, double>? variables,
  ]) {
    switch (e) {
      case NumberExpr(:final value):
        return value;
      case DatarefExpr(:final dataref):
        return values.valueOf(dataref);
      case VariableExpr(:final name):
        return variables?[name];
      case NegateExpr(:final operand):
        final v = evaluateExpr(operand, values, variables);
        return v == null ? null : -v;
      case BinaryExpr(:final op, :final left, :final right):
        final a = evaluateExpr(left, values, variables);
        final b = evaluateExpr(right, values, variables);
        if (a == null || b == null) return null;
        return switch (op) {
          ArithmeticOp.add => a + b,
          ArithmeticOp.subtract => a - b,
          ArithmeticOp.multiply => a * b,
          ArithmeticOp.divide => a / b,
          ArithmeticOp.power => math.pow(a, b).toDouble(),
        };
      case CastExpr(:final type, :final operand):
        final v = evaluateExpr(operand, values, variables);
        if (v == null) return null;
        return switch (type) {
          CastType.integer => v.isFinite ? v.truncateToDouble() : v,
          CastType.single => (Float32List(1)..[0] = v)[0],
          CastType.double => v,
        };
      case CallExpr(:final function, :final args):
        final v = [for (final a in args) evaluateExpr(a, values, variables)];
        if (v.contains(null)) return null;
        return switch (function) {
          ConditionFunction.round =>
            v[0]!.isFinite ? v[0]!.roundToDouble() : v[0],
          ConditionFunction.step => v[0]! >= 0 ? 1.0 : 0.0,
          ConditionFunction.closerThan =>
            (v[0]! - v[1]!).abs() < v[2]! ? 1.0 : 0.0,
          ConditionFunction.abs => v[0]!.abs(),
        };
    }
  }

  Tri _tri(bool met) => met ? Tri.met : Tri.notMet;
}

class _Counter {
  _Counter({this.base = 0});

  final int base;
  int _n = 0;
  int next() => base + _n++;
}
