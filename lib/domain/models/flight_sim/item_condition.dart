import 'package:equatable/equatable.dart';

import 'dataref.dart';

/// A number-valued expression: the left side of a comparison and everything
/// to its right (`GRAMMAR.md` sections 8.3 and 8.4).
sealed class ValueExpr extends Equatable {
  /// Creates the node.
  const ValueExpr();

  /// The datarefs this expression reads, in order of appearance.
  Iterable<Dataref> get signals;
}

/// A literal number.
final class NumberExpr extends ValueExpr {
  /// Creates the node.
  const NumberExpr(this.value);

  /// The value.
  final double value;

  @override
  Iterable<Dataref> get signals => const [];

  @override
  List<Object?> get props => [value];
}

/// The current value of a dataref: the name before the colon, or `{name}`.
final class DatarefExpr extends ValueExpr {
  /// Creates the node.
  const DatarefExpr(this.dataref);

  /// The dataref.
  final Dataref dataref;

  @override
  Iterable<Dataref> get signals => [dataref];

  @override
  List<Object?> get props => [dataref];
}

/// A variable of the checklist run, set by a capture step (`Name="dataref"`,
/// `GRAMMAR.md` O12). It has no value until the capture has run.
final class VariableExpr extends ValueExpr {
  /// Creates the node.
  const VariableExpr(this.name);

  /// The name: a letter, then letters, digits and `_`.
  final String name;

  @override
  Iterable<Dataref> get signals => const [];

  @override
  List<Object?> get props => [name];
}

/// Unary minus.
final class NegateExpr extends ValueExpr {
  /// Creates the node.
  const NegateExpr(this.operand);

  /// The operand.
  final ValueExpr operand;

  @override
  Iterable<Dataref> get signals => operand.signals;

  @override
  List<Object?> get props => [operand];
}

/// The arithmetic operators of the right side.
enum ArithmeticOp {
  /// `+`.
  add,

  /// `-`.
  subtract,

  /// `*`.
  multiply,

  /// `/`.
  divide,

  /// `**`.
  power,
}

/// `left op right`.
final class BinaryExpr extends ValueExpr {
  /// Creates the node.
  const BinaryExpr(this.op, this.left, this.right);

  /// The op.
  final ArithmeticOp op;

  /// The left.
  final ValueExpr left;

  /// The right.
  final ValueExpr right;

  @override
  Iterable<Dataref> get signals => [...left.signals, ...right.signals];

  @override
  List<Object?> get props => [op, left, right];
}

/// The casts `(int)`, `(float)` and `(double)`.
enum CastType {
  /// `(int)`: truncates toward zero.
  integer,

  /// `(float)`: rounds to single precision.
  single,

  /// `(double)`: no change.
  double,
}

/// `(type) operand`.
final class CastExpr extends ValueExpr {
  /// Creates the node.
  const CastExpr(this.type, this.operand);

  /// The type.
  final CastType type;

  /// The operand.
  final ValueExpr operand;

  @override
  Iterable<Dataref> get signals => operand.signals;

  @override
  List<Object?> get props => [type, operand];
}

/// The functions the grammar knows.
enum ConditionFunction {
  /// `round(x)`: the nearest integer.
  round,

  /// `step(x)`: 1 when x >= 0, else 0.
  step,

  /// `closer_than(a, b, eps)`: 1 when abs(a - b) < eps, else 0.
  closerThan,

  /// `abs(x)`: the size of x, without its sign.
  abs,
}

/// `name(args)`.
final class CallExpr extends ValueExpr {
  /// Creates the node.
  const CallExpr(this.function, this.args);

  /// The function.
  final ConditionFunction function;

  /// The args.
  final List<ValueExpr> args;

  @override
  Iterable<Dataref> get signals => [for (final a in args) ...a.signals];

  @override
  List<Object?> get props => [function, args];
}

/// A condition on an item, a checklist's `sw_show` or a `sw_continue` link:
/// a tree of comparisons joined by and/or. There is no logical not (X4).
sealed class ItemCondition extends Equatable {
  /// Creates the node.
  const ItemCondition();

  /// Every dataref the condition needs, each once, in order of appearance.
  List<Dataref> get signals {
    final seen = <Dataref>{};
    return [
      for (final d in allSignals)
        if (seen.add(d)) d,
    ];
  }

  /// Every dataref read, with repeats, in order of appearance.
  Iterable<Dataref> get allSignals;

  /// Whether the condition remembers something between evaluations: a change
  /// since a baseline, or a crossing. Such a condition cannot be judged from
  /// one value alone.
  bool get needsMemory => switch (this) {
    CrossingCondition() ||
    ChangeCondition() ||
    DelayCondition() ||
    SeenCondition() ||
    SequenceCondition() => true,
    AndCondition(:final parts) ||
    OrCondition(:final parts) => parts.any((p) => p.needsMemory),
    CompareCondition() || RangeCondition() => false,
  };

  /// Whether the condition depends on the passing of time (`DELAY_SEC`), so it
  /// has to be evaluated again after a while even if no value changed.
  bool get usesTime => switch (this) {
    DelayCondition() => true,
    SeenCondition(:final inner) => inner.usesTime,
    SequenceCondition(:final steps) => steps.any(
      (s) => s is ConditionStep && s.condition.usesTime,
    ),
    AndCondition(:final parts) ||
    OrCondition(:final parts) => parts.any((p) => p.usesTime),
    CrossingCondition() ||
    ChangeCondition() ||
    CompareCondition() ||
    RangeCondition() => false,
  };
}

/// The operators that compare two numbers.
enum CompareOp {
  /// `=` or `==` or no operator (within 1e-6).
  equal,

  /// `!` or `!=`.
  notEqual,

  /// `<`.
  less,

  /// `>`.
  greater,

  /// `<=`.
  lessOrEqual,

  /// `>=`.
  greaterOrEqual,
}

/// `left OP right` (also the plain `name:value`, which is equal).
final class CompareCondition extends ItemCondition {
  /// Creates the node.
  const CompareCondition(this.left, this.op, this.right);

  /// The left.
  final ValueExpr left;

  /// The op.
  final CompareOp op;

  /// The right.
  final ValueExpr right;

  @override
  Iterable<Dataref> get allSignals => [...left.signals, ...right.signals];

  @override
  List<Object?> get props => [left, op, right];
}

/// `left:low|high`: low <= left <= high, both ends included.
final class RangeCondition extends ItemCondition {
  /// Creates the node.
  const RangeCondition(this.left, this.low, this.high);

  /// The left.
  final ValueExpr left;

  /// The low.
  final ValueExpr low;

  /// The high.
  final ValueExpr high;

  @override
  Iterable<Dataref> get allSignals => [
    ...left.signals,
    ...low.signals,
    ...high.signals,
  ];

  @override
  List<Object?> get props => [left, low, high];
}

/// `left:from:to`: a crossing from beyond `from` to beyond `to` (O5). Needs
/// memory. `left:a->b->c->d` is a chain (O11): the crossings a to b, b to c
/// and c to d one after the other; [more] holds the points after [to].
final class CrossingCondition extends ItemCondition {
  /// Creates the node.
  const CrossingCondition(
    this.left,
    this.from,
    this.to, [
    this.more = const [],
  ]);

  /// The left.
  final ValueExpr left;

  /// The from.
  final ValueExpr from;

  /// The to.
  final ValueExpr to;

  /// The points after [to] of a chain, in order. Empty for a plain crossing.
  final List<ValueExpr> more;

  @override
  Iterable<Dataref> get allSignals => [
    ...left.signals,
    ...from.signals,
    ...to.signals,
    for (final point in more) ...point.signals,
  ];

  @override
  List<Object?> get props => [left, from, to, more];
}

/// The change operators.
enum ChangeOp {
  /// `+>`: grew by more than the amount.
  rise,

  /// `-<`: shrank by more than the amount.
  fall,

  /// `><`: moved either way by more than the amount.
  either,
}

/// `left:+>n`, `-<n`, `><n`: change since the baseline (O6). Needs memory.
final class ChangeCondition extends ItemCondition {
  /// Creates the node.
  const ChangeCondition(this.left, this.op, this.amount);

  /// The left.
  final ValueExpr left;

  /// The op.
  final ChangeOp op;

  /// The amount.
  final ValueExpr amount;

  @override
  Iterable<Dataref> get allSignals => [...left.signals, ...amount.signals];

  @override
  List<Object?> get props => [left, op, amount];
}

/// All parts hold (`&&`).
final class AndCondition extends ItemCondition {
  /// Creates the node.
  AndCondition(List<ItemCondition> parts)
    : assert(parts.length >= 2),
      parts = List.unmodifiable(parts);

  /// The parts.
  final List<ItemCondition> parts;

  @override
  Iterable<Dataref> get allSignals => [for (final p in parts) ...p.allSignals];

  @override
  List<Object?> get props => [parts];
}

/// At least one part holds (`||`).
final class OrCondition extends ItemCondition {
  /// Creates the node.
  OrCondition(List<ItemCondition> parts)
    : assert(parts.length >= 2),
      parts = List.unmodifiable(parts);

  /// The parts.
  final List<ItemCondition> parts;

  @override
  Iterable<Dataref> get allSignals => [for (final p in parts) ...p.allSignals];

  @override
  List<Object?> get props => [parts];
}

/// `DELAY_SEC(n)`: met when [seconds] have passed since the step it stands in
/// became the active one (`GRAMMAR.md` O12). Outside a sequence the step is the
/// whole condition, which starts at its first evaluation.
final class DelayCondition extends ItemCondition {
  /// Creates the node.
  const DelayCondition(this.seconds);

  /// The seconds to wait.
  final double seconds;

  @override
  Iterable<Dataref> get allSignals => const [];

  @override
  List<Object?> get props => [seconds];
}

/// `SEEN(condition)`: met from the first moment [inner] holds, and stays met
/// until the step it stands in ends (`GRAMMAR.md` O13). It remembers that
/// something happened, so `SEEN(a)&&SEEN(b)` is met once both have held, in
/// any order and even if neither holds any more. Needs memory.
final class SeenCondition extends ItemCondition {
  /// Creates the node.
  const SeenCondition(this.inner);

  /// The condition watched for.
  final ItemCondition inner;

  @override
  Iterable<Dataref> get allSignals => inner.allSignals;

  @override
  List<Object?> get props => [inner];
}

/// One step of a [SequenceCondition].
sealed class SequenceStep extends Equatable {
  /// Creates the node.
  const SequenceStep();
}

/// `Name=expression`: stores the value of the expression, now, as the
/// variable `Name`. It is met at once.
final class CaptureStep extends SequenceStep {
  /// Creates the node.
  const CaptureStep(this.name, this.source);

  /// The variable.
  final String name;

  /// What is stored.
  final ValueExpr source;

  @override
  List<Object?> get props => [name, source];
}

/// A condition that has to hold before the next step starts.
final class ConditionStep extends SequenceStep {
  /// Creates the node.
  const ConditionStep(this.condition);

  /// The condition.
  final ItemCondition condition;

  @override
  List<Object?> get props => [condition];
}

/// Steps joined by `->` (`GRAMMAR.md` O12): each starts when the one before is
/// met, and the condition is met when the last one is. Needs memory.
final class SequenceCondition extends ItemCondition {
  /// Creates the node.
  const SequenceCondition(this.steps);

  /// The steps, in order.
  final List<SequenceStep> steps;

  @override
  Iterable<Dataref> get allSignals => [
    for (final step in steps)
      ...switch (step) {
        CaptureStep(:final source) => source.signals,
        ConditionStep(:final condition) => condition.allSignals,
      },
  ];

  @override
  List<Object?> get props => [steps];
}
