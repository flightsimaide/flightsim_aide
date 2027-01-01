import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../../testing/fakes/plugin/fake_plugin_stream_engine.dart';

const _onGround = 'sim/flightmodel/failures/onground_any';

class _Clock {
  DateTime now = DateTime.utc(2026, 10, 24, 12);
  DateTime call() => now;
  void advance(Duration d) => now = now.add(d);
}

void main() {
  late _Clock clock;
  late FakePluginStreamEngine engine;
  late List<Map<String, Object?>> out;
  late FakeStreamClient client;

  setUp(() {
    clock = _Clock();
    engine = FakePluginStreamEngine(
      now: clock.call,
      signals: {_onGround: 1, 'flightsim_aide/aircraft_generation': 12},
      arrays: {
        'arr/float': [0.25, 0.5],
        'arr/int': [3, 0],
      },
      unsupported: {'array/dataref'},
    );
    out = [];
    client = engine.addClient(
      (s) => out.add(jsonDecode(s) as Map<String, Object?>),
    );
  });

  void send(Object frame) =>
      engine.receive(client, frame is String ? frame : jsonEncode(frame));

  void sub(int id, String name, int hz) =>
      send({'op': 'subscribe', 'id': id, 'name': name, 'hz': hz});

  /// Advances the fake clock in [step] ticks for [total]. With [bump] that
  /// signal changes after every tick (only changed values are sent).
  void run(
    Duration total, {
    Duration step = const Duration(milliseconds: 10),
    String? bump,
  }) {
    var left = total;
    while (left > Duration.zero) {
      clock.advance(step);
      engine.tick();
      if (bump != null) engine.setSignal(bump, engine.signals[bump]! + 1);
      left -= step;
    }
  }

  Iterable<Map<String, Object?>> ops(String op) =>
      out.where((f) => f['op'] == op);

  group('subscribe', () {
    test('is acknowledged at the next tick, not before', () {
      sub(1, _onGround, 2);
      expect(out, isEmpty);
      engine.tick();
      expect(out.first, {'op': 'subscribed', 'id': 1});
      expect(out[1]['op'], 'values');
    });

    test('unknown name gets unknown_name and no values', () {
      sub(2, 'no/such', 1);
      engine.tick();
      expect(out.single['op'], 'error');
      expect(out.single['id'], 2);
      expect(out.single['code'], 'unknown_name');
      run(const Duration(seconds: 2));
      expect(ops('values'), isEmpty);
    });

    test('an unsupported type gets unsupported', () {
      sub(3, 'array/dataref', 1);
      engine.tick();
      expect(out.single['code'], 'unsupported');
    });

    group('array elements', () {
      test('an element reads its value, int and float', () {
        sub(1, 'arr/float[1]', 1);
        sub(2, 'arr/int[0]', 1);
        engine.tick();
        expect(ops('subscribed').map((f) => f['id']), [1, 2]);
        expect(ops('values').single['v'], {'1': 0.5, '2': 3});
      });

      test('an index past the end is accepted and reads null', () {
        sub(1, 'arr/float[99]', 1);
        engine.tick();
        expect(ops('subscribed').single['id'], 1);
        expect(ops('values').single['v'], {'1': null});
      });

      test(
        'the bare array is unsupported, an index on a scalar is unknown',
        () {
          sub(1, 'arr/float', 1);
          sub(2, '$_onGround[0]', 1);
          sub(3, 'no/such[0]', 1);
          engine.tick();
          expect(ops('error').map((f) => f['code']), [
            'unsupported',
            'unknown_name',
            'unknown_name',
          ]);
        },
      );

      test('a malformed index is a bad request', () {
        for (final name in [
          'arr/float[',
          'arr/float[]',
          'arr/float[a]',
          'arr/float[-1]',
          'arr/float[1]x',
          'arr/float[1][2]',
          'arr/float[1234567]',
        ]) {
          out.clear();
          sub(1, name, 1);
          expect(out.single['code'], 'bad_request', reason: name);
        }
      });
    });

    test('bad frames get bad_request', () {
      send('not json');
      send({'op': 'subscribe', 'id': 4, 'hz': 1});
      send({'op': 'subscribe', 'id': 5, 'name': _onGround, 'hz': 0});
      send({'op': 'subscribe', 'id': 6, 'name': _onGround, 'hz': 61});
      send({'op': 'subscribe', 'id': 7, 'name': _onGround, 'hz': 1.5});
      send({'op': 'subscribe', 'id': -1, 'name': _onGround, 'hz': 1});
      send({'op': 'frobnicate'});
      send([1, 2]);
      send('x' * 5000);
      expect(out, hasLength(9));
      expect(out.every((f) => f['code'] == 'bad_request'), isTrue);
      expect(out[1]['id'], 4);
      expect(out[0].containsKey('id'), isFalse);
    });

    test('unsubscribe without an id is a bad request', () {
      send({'op': 'unsubscribe'});
      expect(out.single, containsPair('code', 'bad_request'));
    });

    test('set is unsupported when this companion cannot write', () {
      send({'op': 'set', 'id': 7, 'name': _onGround, 'value': 0});
      expect(out.single, containsPair('code', 'unsupported'));
      expect(out.single['id'], 7);
    });
  });

  group('writes (section 12)', () {
    void set(int id, String name, Object? value) =>
        send({'op': 'set', 'id': id, 'name': name, 'value': value});
    void command(int id, String name, [String? phase]) =>
        send({'op': 'command', 'id': id, 'name': name, 'phase': ?phase});

    test('the switch off makes both forbidden at once', () {
      engine.writes = false;
      set(1, _onGround, 0);
      command(2, 'cmd/a');
      expect(out.map((f) => f['code']), ['forbidden', 'forbidden']);
      expect(out.map((f) => f['id']), [1, 2]);
    });

    test('a denied name is forbidden even with the switch on', () {
      engine.writes = true;
      set(1, 'sim/operation/quit', 1);
      command(2, 'sim/system/reload');
      expect(out.map((f) => f['code']), ['forbidden', 'forbidden']);
    });

    test('a CL650 _value dataref is forbidden, its switch is not', () {
      engine.writes = true;
      set(1, 'CL650/overhead/ext_lts/wing_insp_value', 1);
      set(2, 'CL650/x/array_value[3]', 1);
      expect(out.map((f) => f['code']), ['forbidden', 'forbidden']);
    });

    test('a set runs at the next tick and is answered done', () {
      engine.writes = true;
      set(1, _onGround, 0);
      set(2, 'arr/float[1]', 0.75);
      expect(out, isEmpty);
      run(const Duration(milliseconds: 10));
      expect(ops('done').map((f) => f['id']), [1, 2]);
      expect(engine.signals[_onGround], 0);
      expect(engine.arrays['arr/float']![1], 0.75);
    });

    test('unknown names and read-only names are refused after the tick', () {
      engine.writes = true;
      engine.readOnly.add(_onGround);
      set(1, 'no/such', 1);
      set(2, _onGround, 1);
      command(3, 'no/such/command');
      run(const Duration(milliseconds: 10));
      expect(out.map((f) => f['code']), [
        'unknown_name',
        'unsupported',
        'unknown_name',
      ]);
    });

    test('a bad write is a bad request that names its id', () {
      engine.writes = true;
      send({'op': 'set', 'id': 4, 'name': _onGround});
      send({'op': 'set', 'id': 5, 'name': 'a[0..2]', 'value': 1});
      send({'op': 'command', 'id': 6, 'name': 'a', 'phase': 'hold'});
      send({'op': 'set', 'name': 'a', 'value': 1});
      expect(out.map((f) => f['code']), List.filled(4, 'bad_request'));
      expect(out.map((f) => f['id']), [4, 5, 6, null]);
    });

    test(
      'the 21st write in a second is limited, and it lifts after a second',
      () {
        engine.writes = true;
        for (var i = 0; i < 21; i++) {
          set(i, _onGround, 0);
        }
        expect(out.single, containsPair('code', 'limit'));
        expect(out.single['id'], 20);
        out.clear();
        clock.advance(const Duration(milliseconds: 1001));
        set(30, _onGround, 0);
        run(const Duration(milliseconds: 10));
        expect(ops('done').map((f) => f['id']), contains(30));
      },
    );

    test('a command runs once, or begins and ends', () {
      engine.writes = true;
      engine.knownCommands.addAll(['cmd/a', 'cmd/b']);
      command(1, 'cmd/a');
      command(2, 'cmd/b', 'begin');
      command(3, 'cmd/b', 'end');
      run(const Duration(milliseconds: 10));
      expect(engine.commandLog, [
        ('cmd/a', 'once'),
        ('cmd/b', 'begin'),
        ('cmd/b', 'end'),
      ]);
      expect(ops('done'), hasLength(3));
    });

    test('a held command is ended when the client leaves or after 10 s', () {
      engine.writes = true;
      engine.knownCommands.add('cmd/b');
      command(1, 'cmd/b', 'begin');
      run(const Duration(milliseconds: 10));
      engine.removeClient(client);
      expect(engine.commandLog.last, ('cmd/b', 'end'));

      engine.commandLog.clear();
      final other = engine.addClient(
        (s) => out.add(jsonDecode(s) as Map<String, Object?>),
      );
      engine.receive(
        other,
        jsonEncode({
          'op': 'command',
          'id': 1,
          'name': 'cmd/b',
          'phase': 'begin',
        }),
      );
      run(const Duration(seconds: 9));
      expect(engine.commandLog, [('cmd/b', 'begin')]);
      run(const Duration(seconds: 2));
      expect(engine.commandLog.last, ('cmd/b', 'end'));
    });
  });

  group('values', () {
    test('arrive at the requested rate', () {
      sub(1, _onGround, 2);
      run(const Duration(seconds: 2), bump: _onGround);
      expect(ops('values').length, inInclusiveRange(4, 5));
      expect(ops('values').first['v'], {'1': 1});
    });

    test('an unchanged value is sent once, and the heartbeat stays', () {
      sub(1, _onGround, 10);
      run(const Duration(milliseconds: 3500));
      expect(ops('values'), hasLength(1));
      expect(ops('hb'), hasLength(3));
    });

    test(
      'a changed value goes out at the next period, an unchanged one not',
      () {
        sub(1, _onGround, 10);
        sub(2, 'arr/float[0]', 10);
        run(const Duration(milliseconds: 500));
        expect(ops('values'), hasLength(1)); // both first values, in one frame
        out.clear();
        engine.setSignal(_onGround, 0);
        run(const Duration(milliseconds: 500));
        expect(ops('values').single['v'], {'1': 0});
      },
    );

    test('a range is sent whole when one element changes', () {
      sub(1, 'arr/float[0..1]', 10);
      run(const Duration(milliseconds: 300));
      expect(ops('values'), hasLength(1));
      out.clear();
      run(const Duration(milliseconds: 300));
      expect(ops('values'), isEmpty);
      engine.arrays['arr/float']![1] = 0.75;
      run(const Duration(milliseconds: 300));
      expect(ops('values').single['v'], {
        '1': [0.25, 0.75],
      });
    });

    test('never faster than hz', () {
      sub(1, _onGround, 60);
      run(
        const Duration(seconds: 1),
        step: const Duration(milliseconds: 1),
        bump: _onGround,
      );
      expect(ops('values').length, lessThanOrEqualTo(61));
      expect(ops('values').length, greaterThan(55));
    });

    test('latest value wins when the sender is late', () {
      sub(1, _onGround, 10);
      engine.tick();
      out.clear();
      clock.advance(const Duration(seconds: 1));
      engine.setSignal(_onGround, 0);
      engine.tick();
      expect(ops('values'), hasLength(1));
      expect(ops('values').single['v'], {'1': 0});
      clock.advance(const Duration(milliseconds: 20));
      engine.tick();
      expect(ops('values'), hasLength(1), reason: 'no catch-up burst');
    });

    test('t is the sample time in epoch milliseconds', () {
      sub(1, _onGround, 1);
      engine.tick();
      expect(ops('values').single['t'], clock.now.millisecondsSinceEpoch);
    });

    test('two subscriptions share one frame when due together', () {
      sub(1, _onGround, 2);
      sub(2, 'flightsim_aide/aircraft_generation', 2);
      engine.tick();
      expect(ops('values').single['v'], {'1': 1, '2': 12});
    });

    test('unsubscribe stops values', () {
      sub(1, _onGround, 10);
      run(const Duration(milliseconds: 300));
      send({'op': 'unsubscribe', 'id': 1});
      out.clear();
      run(const Duration(seconds: 1));
      expect(ops('values'), isEmpty);
    });

    test('a repeated id replaces the subscription', () {
      sub(1, _onGround, 1);
      engine.tick();
      sub(1, 'flightsim_aide/aircraft_generation', 1);
      run(const Duration(milliseconds: 100));
      expect(ops('values').last['v'], {'1': 12});
    });

    test('integers print as integers and non-finite as null', () {
      engine.setSignal('i', 7);
      engine.setSignal('nan', double.nan);
      final raw = <String>[];
      final c = engine.addClient(raw.add);
      engine.receive(
        c,
        jsonEncode({'op': 'subscribe', 'id': 1, 'name': 'i', 'hz': 1}),
      );
      engine.receive(
        c,
        jsonEncode({'op': 'subscribe', 'id': 2, 'name': 'nan', 'hz': 1}),
      );
      engine.tick();
      final values = raw.firstWhere((s) => s.contains('"values"'));
      expect(values, contains('"1":7,'));
      expect(values, contains('"2":null'));
    });
  });

  group('housekeeping', () {
    test('ping gets pong at once', () {
      send({'op': 'ping'});
      expect(out.single, {'op': 'pong'});
    });

    test('heartbeat after 1 s of idle, not before', () {
      run(const Duration(milliseconds: 900));
      expect(ops('hb'), isEmpty);
      run(const Duration(milliseconds: 200));
      expect(ops('hb'), hasLength(1));
    });

    test('values frames count as activity for the heartbeat', () {
      sub(1, _onGround, 5);
      run(const Duration(seconds: 3), bump: _onGround);
      expect(ops('hb'), isEmpty);
    });

    test('generation is delivered at subscribe and at every change', () {
      sub(1, 'flightsim_aide/aircraft_generation', 1);
      engine.tick();
      expect(ops('values').single['v'], {'1': 12});
      out.clear();
      engine.setSignal('flightsim_aide/aircraft_generation', 13);
      expect(ops('values').single['v'], {'1': 13}, reason: 'at once, no tick');
    });

    test('generation keeps its period, changed or not', () {
      sub(1, 'flightsim_aide/aircraft_generation', 2);
      run(const Duration(seconds: 2));
      expect(ops('values'), hasLength(4));
    });

    test('values that do not fit 4 KB go out as several frames', () {
      for (var i = 0; i < 6; i++) {
        engine.arrays['big/$i'] = [
          for (var k = 0; k < 128; k++) 0.12345678901234567 + k,
        ];
        sub(i + 1, 'big/$i[0..127]', 10);
      }
      engine.tick();
      final frames = ops('values').toList();
      expect(frames.length, greaterThanOrEqualTo(3));
      final ids = <String>[];
      for (final f in frames) {
        expect(jsonEncode(f).length, lessThanOrEqualTo(4096));
        ids.addAll((f['v']! as Map<String, Object?>).keys);
      }
      expect(ids, ['1', '2', '3', '4', '5', '6']);
    });

    test('1025th subscription is over the limit, a replaced id is not', () {
      for (var i = 1; i <= 1024; i++) {
        sub(i, _onGround, 1);
      }
      expect(out, isEmpty);
      sub(1025, _onGround, 1);
      expect(out.single['code'], 'limit');
      expect(out.single['id'], 1025);
      out.clear();
      sub(1, _onGround, 2);
      expect(out, isEmpty);
    });

    test('removing a client stops its frames', () {
      sub(1, _onGround, 10);
      engine.removeClient(client);
      run(const Duration(seconds: 2));
      expect(out, isEmpty);
    });

    test('silence sends nothing at all', () {
      sub(1, _onGround, 10);
      engine.silenced = true;
      run(const Duration(seconds: 3));
      send({'op': 'ping'});
      expect(out, isEmpty);
    });

    test('ack delay holds back the acknowledgement', () {
      engine.ackDelay = const Duration(milliseconds: 500);
      sub(1, _onGround, 2);
      run(const Duration(milliseconds: 400));
      expect(out, isEmpty);
      run(const Duration(milliseconds: 200));
      expect(out.first['op'], 'subscribed');
    });
  });

  test(
    'clientCount and subscriptionCount follow clients and subscriptions',
    () {
      expect(engine.clientCount, 1);
      expect(engine.subscriptionCount, 0);
      sub(1, _onGround, 2);
      sub(2, 'flightsim_aide/aircraft_generation', 1);
      expect(engine.subscriptionCount, 2);
      send({'op': 'unsubscribe', 'id': 1});
      expect(engine.subscriptionCount, 1);
      engine.removeClient(client);
      expect(engine.clientCount, 0);
      expect(engine.subscriptionCount, 0);
    },
  );
}
