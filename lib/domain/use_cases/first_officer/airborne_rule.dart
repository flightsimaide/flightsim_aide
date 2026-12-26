import 'package:equatable/equatable.dart';

/// Whether the aircraft is on the ground or in the air, as the first officer
/// sees it (D-108).
enum FlightPhase {
  /// On the ground, or not known: the first officer makes no moves of its own.
  onGround,

  /// In the air: the first officer may act when a checklist asks it to.
  airborne,
}

/// The settled phase and a change that is waiting to settle.
///
/// Pure data: the rule that moves it is [AirborneRule], and time comes in as
/// an argument, so nothing here reads a clock.
class AirborneState extends Equatable {
  /// A settled [phase] with an optional change under way.
  const AirborneState({
    this.phase = FlightPhase.onGround,
    this.pending,
    this.pendingSince,
  });

  /// The phase the rule has settled on. It starts on the ground.
  final FlightPhase phase;

  /// The phase the readings now show, while it differs from [phase] and has
  /// not yet held long enough; null when nothing is waiting.
  final FlightPhase? pending;

  /// When [pending] was first seen; null when nothing is waiting.
  final DateTime? pendingSince;

  /// Whether the settled phase is [FlightPhase.airborne].
  bool get isAirborne => phase == FlightPhase.airborne;

  @override
  List<Object?> get props => [phase, pending, pendingSince];
}

/// When the first officer counts the aircraft as airborne (D-108 (8)).
///
/// The on-ground reading false for [settle] is airborne, and true for [settle]
/// is on the ground again, so a bounce on landing or a flicker at lift-off
/// changes nothing. A reading that is not known puts the state on the ground
/// at once, the safe side. Readings arrive only when they change, so [settle]
/// must also be called as time passes.
class AirborneRule {
  /// A rule that waits [settle] before it believes a change.
  const AirborneRule({this.settle = const Duration(seconds: 2)});

  /// How long a change must hold before it counts.
  final Duration settle;

  /// Applies the time that has passed: a waiting change that has held for
  /// [settle] becomes the phase.
  AirborneState advance(AirborneState state, DateTime now) {
    final pending = state.pending;
    final since = state.pendingSince;
    if (pending == null || since == null || now.difference(since) < settle) {
      return state;
    }
    return AirborneState(phase: pending);
  }

  /// Applies a reading of the on-ground dataref at [now]; null means it is
  /// not known (no link, no value).
  AirborneState observe(
    AirborneState state, {
    required bool? onGround,
    required DateTime now,
  }) {
    final settled = advance(state, now);
    if (onGround == null) {
      return const AirborneState();
    }
    final target = onGround ? FlightPhase.onGround : FlightPhase.airborne;
    if (target == settled.phase) return AirborneState(phase: settled.phase);
    if (settled.pending == target) return settled;
    return AirborneState(
      phase: settled.phase,
      pending: target,
      pendingSince: now,
    );
  }

  /// Whether the first officer may move a switch now. A pilot's order always
  /// may, in any phase (D-108 (7)); on its own the first officer may only when
  /// the aircraft is airborne.
  bool mayAct(AirborneState state, {required bool pilotOrdered}) =>
      pilotOrdered || state.isAirborne;
}
