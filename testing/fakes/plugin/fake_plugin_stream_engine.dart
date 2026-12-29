import 'dart:convert';

/// A clock the engine reads, so tests can use fake time.
typedef Now = DateTime Function();

/// The reserved signal that follows the aircraft generation.
const generationSignal = 'flightsim_aide/aircraft_generation';

/// One connected stream client as the engine sees it.
class FakeStreamClient {
  FakeStreamClient._(this._send, DateTime now) : _lastFrameAt = now;

  final void Function(String frame) _send;
  final List<_Sub> _subs = [];
  final List<_Pending> _pending = [];
  final List<_Write> _writes = [];
  final List<DateTime> _writeTimes = [];
  final Map<String, DateTime> _begun = {};
  DateTime _lastFrameAt;
}

class _Sub {
  _Sub(this.id, this.name, this.hz, this.nextDue);
  final int id;
  final String name;
  final int hz;
  DateTime nextDue;

  /// What was last sent for this subscription; only a different value goes out
  /// (`plugin/PROTOCOL.md` section 9, "Changed values only").
  bool sent = false;
  Object? last;
  Duration get period => Duration(microseconds: 1000000 ~/ hz);
}

/// A `set` or `command` waiting for the next tick.
class _Write {
  _Write(this.id, this.name, {this.value, this.phase});
  final int id;
  final String name;
  final num? value; // set
  final String? phase; // command
}

class _Pending {
  _Pending(this.id, this.name, this.hz, this.readyAt);
  final int id;
  final String name;
  final int hz;
  final DateTime readyAt;
}

/// The stream half of the protocol (`plugin/PROTOCOL.md` section 7) with no
/// sockets: frames in, frames out, driven by [tick] and an injectable clock.
///
/// The plugin core's stream module and the real plugin must behave the same
/// way for the shared cases in `testing/fixtures/protocol/stream_cases.json`.
class FakePluginStreamEngine {
  FakePluginStreamEngine({
    Now? now,
    Map<String, num>? signals,
    Map<String, List<num>>? arrays,
    Set<String>? byteArrays,
    Set<String>? unsupported,
    this.maxSubscriptions = defaultMaxSubscriptions,
  }) : _now = now ?? DateTime.now,
       signals = {...?signals},
       arrays = {...?arrays},
       byteArrays = {...?byteArrays},
       unsupported = {...?unsupported};

  /// Subscriptions per connection (`plugin/PROTOCOL.md` section 9).
  static const defaultMaxSubscriptions = 1024;

  /// The most elements one range may cover (`plugin/PROTOCOL.md` section 10).
  static const maxRangeElements = 128;

  /// The cap this engine enforces and the hello advertises.
  final int maxSubscriptions;
  static const maxFrameBytes = 4096;
  static const heartbeatAfter = Duration(seconds: 1);

  final Now _now;

  /// Values by signal name. A name not in here is `unknown_name`.
  final Map<String, num> signals;

  /// Array datarefs by base name. `base[n]` reads element n; an index past the
  /// end is accepted and reads `null`; the bare base name is `unsupported`.
  /// `base[a..b]` reads the list of those elements that exist.
  final Map<String, List<num>> arrays;

  /// The arrays that are byte datarefs (a subset of the names of [arrays]):
  /// `base[n].b` is the bit b of byte n, and only for these.
  final Set<String> byteArrays;

  /// Names the plugin knows but cannot read as one number.
  final Set<String> unsupported;

  /// Whether clients may write (`plugin/PROTOCOL.md` section 12): null means
  /// this companion cannot (`unsupported`, the default), false that the
  /// switch is off (`forbidden`), true that it is on.
  bool? writes;

  /// Names `set` answers `unsupported` for (read only in the sim).
  final Set<String> readOnly = {};

  /// The commands this sim knows; any other is `unknown_name`.
  final Set<String> knownCommands = {};

  /// Every command run, in order: name and phase.
  final List<(String, String)> commandLog = [];

  /// Names writes may never touch, even with the switch on.
  static const deniedPrefixes = [
    'sim/operation/',
    'sim/system/',
    'sim/replay/',
    'sim/network/',
  ];

  /// The CL650 `_value` datarefs crash the aircraft when written, so they are denied too.
  static bool _isCl650Value(String name) =>
      name.startsWith('CL650/') && name.split('[').first.endsWith('_value');

  static const maxWritesPerSecond = 20;
  static const beginTimeout = Duration(seconds: 10);

  /// Extra time a subscribe waits before it is acknowledged (fault hook).
  Duration ackDelay = Duration.zero;

  /// Whether `base[a..b]` is understood. False imitates a plugin older than
  /// 0.3.0, which answers a range `bad_request`.
  bool supportRanges = true;

  /// When true no frame is sent at all (fault hook for the stale rule).
  bool silenced = false;

  final List<FakeStreamClient> _clients = [];

  /// How many clients are connected.
  int get clientCount => _clients.length;

  /// How many subscriptions are active or waiting for their acknowledgement,
  /// over all clients.
  int get subscriptionCount =>
      _clients.fold(0, (n, c) => n + c._subs.length + c._pending.length);

  /// Adds a client; [send] receives every server frame as JSON text.
  FakeStreamClient addClient(void Function(String frame) send) {
    final c = FakeStreamClient._(send, _now());
    _clients.add(c);
    return c;
  }

  void removeClient(FakeStreamClient client) {
    _endHeld(client, all: true);
    _clients.remove(client);
  }

  void _endHeld(FakeStreamClient c, {bool all = false}) {
    final now = _now();
    for (final name in c._begun.keys.toList()) {
      if (all || now.difference(c._begun[name]!) >= beginTimeout) {
        commandLog.add((name, 'end'));
        c._begun.remove(name);
      }
    }
  }

  /// Sets a signal. A change of [generationSignal] is sent at once to every
  /// subscriber, in addition to its periodic frames.
  void setSignal(String name, num value) {
    final changed = signals[name] != value;
    signals[name] = value;
    if (changed && name == generationSignal) {
      for (final c in _clients) {
        final v = <String, Object?>{};
        for (final s in c._subs.where((s) => s.name == name)) {
          v['${s.id}'] = _number(value);
          s
            ..sent = true
            ..last = v['${s.id}'];
        }
        if (v.isNotEmpty) _values(c, v);
      }
    }
  }

  /// Handles one client frame.
  void receive(FakeStreamClient client, String frame) {
    if (utf8.encode(frame).length > maxFrameBytes) {
      _error(client, null, 'bad_request', 'Frame is larger than 4 KB.');
      return;
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(frame);
    } on FormatException {
      _error(client, null, 'bad_request', 'Frame is not JSON.');
      return;
    }
    if (decoded is! Map<String, Object?> || decoded['op'] is! String) {
      _error(client, null, 'bad_request', 'Frame needs an op.');
      return;
    }
    final rawId = decoded['id'];
    final int? id = rawId is int && rawId >= 0 ? rawId : null;
    switch (decoded['op']! as String) {
      case 'subscribe':
        _subscribe(client, id, decoded);
      case 'unsubscribe':
        if (id == null) {
          _error(client, null, 'bad_request', 'unsubscribe needs an id.');
          break;
        }
        client._subs.removeWhere((s) => s.id == id);
        client._pending.removeWhere((p) => p.id == id);
      case 'ping':
        _send(client, {'op': 'pong'});
      case 'set':
      case 'command':
        _queueWrite(client, id, decoded);
      default:
        _error(client, id, 'bad_request', 'Unknown op.');
    }
  }

  void _queueWrite(FakeStreamClient c, int? id, Map<String, Object?> frame) {
    final isSet = frame['op'] == 'set';
    final name = frame['name'];
    final value = frame['value'];
    final phase = frame['phase'];
    final nameOk =
        name is String &&
        name.isNotEmpty &&
        name.length <= 200 &&
        !name.codeUnits.any((u) => u < 0x20 || u == 0x7f);
    final parsed = nameOk ? _parseName(name) : null;
    if (id == null ||
        !nameOk ||
        (isSet &&
            (parsed == null ||
                !parsed.ok ||
                parsed.last != null ||
                value is! num ||
                !value.isFinite)) ||
        (!isSet &&
            phase != null &&
            phase != 'once' &&
            phase != 'begin' &&
            phase != 'end')) {
      _error(c, id, 'bad_request', 'Invalid ${isSet ? 'set' : 'command'}.');
      return;
    }
    if (writes == null) {
      _error(c, id, 'unsupported', 'Writes are not supported.');
      return;
    }
    if (writes == false) {
      _error(c, id, 'forbidden', 'Writes are off.');
      return;
    }
    if (deniedPrefixes.any(name.startsWith) || _isCl650Value(name)) {
      _error(c, id, 'forbidden', 'That name may not be written.');
      return;
    }
    final now = _now();
    c._writeTimes.removeWhere(
      (t) => now.difference(t) >= const Duration(seconds: 1),
    );
    if (c._writeTimes.length >= maxWritesPerSecond) {
      _error(c, id, 'limit', 'Too many writes.');
      return;
    }
    c._writeTimes.add(now);
    c._writes.add(
      _Write(
        id,
        name,
        value: isSet ? value as num : null,
        phase: isSet ? null : (phase as String?) ?? 'once',
      ),
    );
  }

  void _runWrites(FakeStreamClient c) {
    for (final w in c._writes.toList()) {
      c._writes.remove(w);
      if (writes != true) {
        _error(c, w.id, 'forbidden', 'Writes are off.');
        continue;
      }
      if (w.phase == null) {
        final p = _parseName(w.name);
        if (readOnly.contains(p.base)) {
          _error(c, w.id, 'unsupported', 'Cannot be written.');
        } else if (p.index == null && signals.containsKey(p.base)) {
          setSignal(p.base, w.value!);
          _send(c, {'op': 'done', 'id': w.id});
        } else if (p.index != null && arrays.containsKey(p.base)) {
          final list = arrays[p.base]!;
          if (p.index! < list.length) list[p.index!] = w.value!;
          _send(c, {'op': 'done', 'id': w.id});
        } else {
          _error(c, w.id, 'unknown_name', 'No such name.');
        }
        continue;
      }
      if (!knownCommands.contains(w.name)) {
        _error(c, w.id, 'unknown_name', 'No such name.');
        continue;
      }
      commandLog.add((w.name, w.phase!));
      if (w.phase == 'begin') c._begun[w.name] = _now();
      if (w.phase == 'end') c._begun.remove(w.name);
      _send(c, {'op': 'done', 'id': w.id});
    }
  }

  void _subscribe(FakeStreamClient c, int? id, Map<String, Object?> frame) {
    final name = frame['name'];
    final hz = frame['hz'];
    final nameOk =
        name is String &&
        name.isNotEmpty &&
        name.length <= 200 &&
        !name.codeUnits.any((u) => u < 0x20 || u == 0x7f);
    if (id == null ||
        !nameOk ||
        hz is! int ||
        hz < 1 ||
        hz > 60 ||
        !_parseName(name).ok ||
        (!supportRanges && _parseName(name).last != null)) {
      _error(c, id, 'bad_request', 'Invalid subscribe.');
      return;
    }
    final replacing =
        c._subs.any((s) => s.id == id) || c._pending.any((p) => p.id == id);
    if (!replacing && c._subs.length + c._pending.length >= maxSubscriptions) {
      _error(c, id, 'limit', 'At most $maxSubscriptions subscriptions.');
      return;
    }
    c._subs.removeWhere((s) => s.id == id);
    c._pending.removeWhere((p) => p.id == id);
    c._pending.add(_Pending(id, name, hz, _now().add(ackDelay)));
  }

  /// One flight-loop tick: resolves pending subscribes, then sends what is
  /// due and a heartbeat after a second of silence.
  void tick() {
    final now = _now();
    for (final c in List.of(_clients)) {
      _runWrites(c);
      _endHeld(c);
      for (final p
          in c._pending.where((p) => !p.readyAt.isAfter(now)).toList()) {
        c._pending.remove(p);
        final parsed = _parseName(p.name);
        final known = parsed.index == null
            ? signals.containsKey(p.name)
            : parsed.bit == null
            ? arrays.containsKey(parsed.base)
            : byteArrays.contains(parsed.base);
        if (parsed.index == null &&
            (unsupported.contains(p.name) || arrays.containsKey(p.name))) {
          _error(c, p.id, 'unsupported', 'Not a single number.');
        } else if (!known) {
          _error(c, p.id, 'unknown_name', 'No such signal.');
        } else {
          c._subs.add(_Sub(p.id, p.name, p.hz, now));
          _send(c, {'op': 'subscribed', 'id': p.id});
        }
      }
      final v = <String, Object?>{};
      for (final s in c._subs) {
        if (s.nextDue.isAfter(now)) continue;
        final value = _read(s.name);
        var next = s.nextDue.add(s.period);
        if (!next.isAfter(now)) next = now.add(s.period);
        s.nextDue = next;
        // The generation keeps its period: the app retries a failed aircraft
        // fetch on its next value.
        if (s.name != generationSignal && s.sent && _same(s.last, value)) {
          continue;
        }
        s
          ..sent = true
          ..last = value;
        v['${s.id}'] = value;
      }
      if (v.isNotEmpty) {
        _values(c, v);
      } else if (now.difference(c._lastFrameAt) >= heartbeatAfter) {
        c._lastFrameAt = now;
        _send(c, {'op': 'hb'});
      }
    }
  }

  /// `base`, `base[n]` and the range `base[a..b]` (decimal digits, at most 6
  /// each, `a <= b`, at most 128 elements); anything else with a bracket in
  /// it is not [ok].
  static ({bool ok, String base, int? index, int? last, int? bit}) _parseName(
    String name,
  ) {
    const bad = (ok: false, base: '', index: null, last: null, bit: null);
    final m = RegExp(r'^(.*)\[(\d{1,6})(?:\.\.(\d{1,6}))?\](?:\.([0-7]))?$')
        .firstMatch(name);
    final base = m == null ? name : m.group(1)!;
    if (base.contains('[') || base.contains(']')) {
      return (ok: false, base: name, index: null, last: null, bit: null);
    }
    final first = m == null ? null : int.parse(m.group(2)!);
    final last = m?.group(3) == null ? null : int.parse(m!.group(3)!);
    final bit = m?.group(4) == null ? null : int.parse(m!.group(4)!);
    if (last != null &&
        (last < first! || last - first + 1 > maxRangeElements || bit != null)) {
      return bad;
    }
    return (ok: true, base: base, index: first, last: last, bit: bit);
  }

  Object? _read(String name) {
    final p = _parseName(name);
    if (p.index == null) return _number(signals[name]!);
    final list = arrays[p.base]!;
    if (p.last != null) {
      // A range: the elements that exist, cut short where the array ends.
      return [
        for (var i = p.index!; i <= p.last! && i < list.length; i++)
          _number(list[i]),
      ];
    }
    if (p.index! >= list.length) return null;
    final bit = p.bit;
    return bit == null
        ? _number(list[p.index!])
        : (list[p.index!].toInt() >> bit) & 1;
  }

  /// Sends [v] as one `values` frame, or as several when it would pass
  /// [maxFrameBytes] (`plugin/PROTOCOL.md` section 7): the same `t`, ids in
  /// order and none twice. A single entry that is too large goes alone.
  void _values(FakeStreamClient c, Map<String, Object?> v) {
    c._lastFrameAt = _now();
    final t = c._lastFrameAt.millisecondsSinceEpoch;
    int size(Map<String, Object?> m) =>
        utf8.encode(jsonEncode({'op': 'values', 't': t, 'v': m})).length;
    var group = <String, Object?>{};
    for (final e in v.entries) {
      if (group.isNotEmpty &&
          size({...group, e.key: e.value}) > maxFrameBytes) {
        _send(c, {'op': 'values', 't': t, 'v': group});
        group = {};
      }
      group[e.key] = e.value;
    }
    _send(c, {'op': 'values', 't': t, 'v': group});
  }

  void _error(FakeStreamClient c, int? id, String code, String message) {
    _send(c, {'op': 'error', 'id': ?id, 'code': code, 'message': message});
  }

  void _send(FakeStreamClient c, Map<String, Object?> frame) {
    if (silenced) return;
    c._send(jsonEncode(frame));
  }

  /// Equal on the wire: the same number, both `null`, or the same list.
  static bool _same(Object? a, Object? b) {
    if (a is List && b is List) {
      return a.length == b.length &&
          Iterable<int>.generate(a.length).every((i) => a[i] == b[i]);
    }
    return a == b;
  }

  /// Integers stay integers, non-finite numbers become null.
  static Object? _number(num v) => v is double && !v.isFinite ? null : v;
}
