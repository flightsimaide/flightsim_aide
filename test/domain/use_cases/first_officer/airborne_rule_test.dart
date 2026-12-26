import 'package:flightsim_aide/domain/use_cases/first_officer/airborne_rule.dart';
import 'package:flutter_test/flutter_test.dart';

// The airborne rule (D-108 (7) and (8)).

final t0 = DateTime.utc(2026, 12, 26, 12);
DateTime at(double seconds) =>
    t0.add(Duration(milliseconds: (seconds * 1000).round()));

void main() {
  const rule = AirborneRule();

  AirborneState observe(AirborneState s, bool? onGround, double t) =>
      rule.observe(s, onGround: onGround, now: at(t));

  group('settling', () {
    test('it starts on the ground', () {
      expect(const AirborneState().isAirborne, isFalse);
      expect(const AirborneState().phase, FlightPhase.onGround);
    });

    test('a reading of on the ground changes nothing', () {
      final s = observe(const AirborneState(), true, 0);
      expect(s, const AirborneState());
    });

    test('not on the ground for 2 seconds is airborne', () {
      var s = observe(const AirborneState(), false, 0);
      expect(s.isAirborne, isFalse);
      expect(s.pending, FlightPhase.airborne);
      s = rule.advance(s, at(1.9));
      expect(s.isAirborne, isFalse);
      s = rule.advance(s, at(2));
      expect(s.isAirborne, isTrue);
      expect(s.pending, isNull);
    });

    test('a reading after the time also settles it', () {
      var s = observe(const AirborneState(), false, 0);
      s = observe(s, false, 2.5);
      expect(s.isAirborne, isTrue);
    });

    test('a flicker at lift-off starts the count again', () {
      var s = observe(const AirborneState(), false, 0);
      s = observe(s, true, 1);
      expect(s, const AirborneState());
      s = observe(s, false, 1.5);
      s = rule.advance(s, at(3));
      expect(s.isAirborne, isFalse);
      s = rule.advance(s, at(3.5));
      expect(s.isAirborne, isTrue);
    });

    test('the same reading repeated does not restart the count', () {
      var s = observe(const AirborneState(), false, 0);
      s = observe(s, false, 1);
      s = observe(s, false, 2);
      expect(s.isAirborne, isTrue);
    });

    test('on the ground for 2 seconds after a flight is on the ground', () {
      var s = observe(const AirborneState(), false, 0);
      s = rule.advance(s, at(2));
      s = observe(s, true, 100);
      expect(s.isAirborne, isTrue, reason: 'a touchdown is not yet believed');
      s = rule.advance(s, at(101.9));
      expect(s.isAirborne, isTrue);
      s = rule.advance(s, at(102));
      expect(s.isAirborne, isFalse);
    });

    test('a bounce on landing keeps it airborne', () {
      var s = observe(const AirborneState(), false, 0);
      s = rule.advance(s, at(2));
      s = observe(s, true, 100);
      s = observe(s, false, 100.8);
      expect(s.isAirborne, isTrue);
      expect(s.pending, isNull);
      s = rule.advance(s, at(110));
      expect(s.isAirborne, isTrue);
    });

    test('a settle time of another length is used', () {
      const quick = AirborneRule(settle: Duration(milliseconds: 500));
      var s = quick.observe(const AirborneState(), onGround: false, now: at(0));
      s = quick.advance(s, at(0.5));
      expect(s.isAirborne, isTrue);
    });
  });

  group('a reading that is not known', () {
    test('puts the state on the ground at once', () {
      var s = observe(const AirborneState(), false, 0);
      s = rule.advance(s, at(2));
      expect(s.isAirborne, isTrue);
      s = observe(s, null, 50);
      expect(s, const AirborneState());
    });

    test('drops a change that was waiting', () {
      var s = observe(const AirborneState(), false, 0);
      s = observe(s, null, 1);
      s = rule.advance(s, at(5));
      expect(s.isAirborne, isFalse);
    });

    test('then a real reading counts from the start', () {
      var s = observe(const AirborneState(), null, 0);
      s = observe(s, false, 10);
      s = rule.advance(s, at(11));
      expect(s.isAirborne, isFalse);
      s = rule.advance(s, at(12));
      expect(s.isAirborne, isTrue);
    });
  });

  group('mayAct', () {
    test('on its own, only in the air', () {
      expect(rule.mayAct(const AirborneState(), pilotOrdered: false), isFalse);
      expect(
        rule.mayAct(
          const AirborneState(phase: FlightPhase.airborne),
          pilotOrdered: false,
        ),
        isTrue,
      );
    });

    test('a pilot order may act on the ground and before it has settled', () {
      expect(rule.mayAct(const AirborneState(), pilotOrdered: true), isTrue);
      final waiting = observe(const AirborneState(), false, 0);
      expect(rule.mayAct(waiting, pilotOrdered: true), isTrue);
      expect(rule.mayAct(waiting, pilotOrdered: false), isFalse);
    });
  });
}
