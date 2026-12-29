// Finds which datarefs change between two states of the running X-Plane, for
// example the CL650 with an empty CAS and with CAS messages showing.
//
//   dart run tools/dataref_diff.dart snapshot <file.json> [--prefix CL650/]...
//       [--api http://127.0.0.1:8086]
//   dart run tools/dataref_diff.dart diff <before.json> <after.json>
//       [--noise <before2.json>] [--prefix <text>]...
//
// `snapshot` reads the value of every dataref through X-Plane's web API (port
// 8086) and saves them as one JSON object, name to value. It only reads. With
// no `--prefix` it reads every dataref (about 11,000 on the CL650, around a
// minute); with one or more it reads only the names that start with it.
//
// `diff` lists the datarefs whose value differs. Arrays are compared element
// by element and shown as `name[index]`; a byte (`data`) dataref that holds
// text is shown as that text. Many datarefs move all the time (clocks, noise).
// Take a second snapshot of the SAME state as `before` and pass it as
// `--noise`: every name that differs between the two is left out.
//
// The saved files hold values from your sim: keep them out of the repository
// (`Documentation/Reference/datarefs/` is ignored by git).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  if (args.isEmpty) _usage();
  final rest = args.sublist(1);
  switch (args.first) {
    case 'snapshot':
      await _snapshot(rest);
    case 'diff':
      _diff(rest);
    default:
      _usage();
  }
}

Never _usage() {
  stderr.writeln(
    'usage:\n'
    '  dart run tools/dataref_diff.dart snapshot <file.json> '
    '[--prefix text]... [--api url]\n'
    '  dart run tools/dataref_diff.dart diff <before.json> <after.json> '
    '[--noise <before2.json>] [--prefix text]...',
  );
  exit(64);
}

({List<String> positional, List<String> prefixes, String? api, String? noise})
_parse(List<String> args) {
  final positional = <String>[];
  final prefixes = <String>[];
  String? api;
  String? noise;
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--prefix' when i + 1 < args.length:
        prefixes.add(args[++i]);
      case '--api' when i + 1 < args.length:
        api = args[++i];
      case '--noise' when i + 1 < args.length:
        noise = args[++i];
      default:
        if (args[i].startsWith('--')) _usage();
        positional.add(args[i]);
    }
  }
  return (positional: positional, prefixes: prefixes, api: api, noise: noise);
}

bool _wanted(String name, List<String> prefixes) =>
    prefixes.isEmpty || prefixes.any(name.startsWith);

Future<void> _snapshot(List<String> args) async {
  final a = _parse(args);
  if (a.positional.length != 1) _usage();
  final base = a.api ?? 'http://127.0.0.1:8086';
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  Future<Object?> get(String path) async {
    final request = await client.getUrl(Uri.parse('$base$path'));
    final response = await request.close();
    final body = await utf8.decodeStream(response);
    if (response.statusCode != 200) return null;
    return (jsonDecode(body) as Map<String, Object?>)['data'];
  }

  final Object? list;
  try {
    list = await get('/api/v2/datarefs');
  } on SocketException catch (e) {
    stderr.writeln('Cannot reach the X-Plane web API at $base: $e');
    exit(1);
  }
  final entries = [
    for (final e in (list as List? ?? const []).cast<Map<String, Object?>>())
      if (_wanted(e['name'] as String, a.prefixes)) e,
  ];
  stdout.writeln('Reading ${entries.length} datarefs...');
  final values = <String, Object?>{};
  var next = 0;
  var failed = 0;
  Future<void> worker() async {
    while (next < entries.length) {
      final e = entries[next++];
      try {
        final value = await get('/api/v2/datarefs/${e['id']}/value');
        if (value != null) values[e['name'] as String] = value;
      } on Object {
        failed++;
      }
    }
  }

  await Future.wait([for (var i = 0; i < 24; i++) worker()]);
  client.close();
  final sorted = Map.fromEntries(
    values.entries.toList()..sort((x, y) => x.key.compareTo(y.key)),
  );
  File(a.positional.single).writeAsStringSync(jsonEncode(sorted));
  stdout.writeln(
    'Saved ${sorted.length} values to ${a.positional.single}'
    '${failed > 0 ? ' ($failed could not be read)' : ''}.',
  );
}

Map<String, Object?> _load(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, Object?>();

/// One value flattened to `name` or `name[index]` entries.
Map<String, Object?> _flat(Map<String, Object?> snapshot) {
  final out = <String, Object?>{};
  snapshot.forEach((name, value) {
    if (value is List) {
      for (var i = 0; i < value.length; i++) {
        out['$name[$i]'] = value[i];
      }
    } else {
      out[name] = value;
    }
  });
  return out;
}

bool _same(Object? a, Object? b) {
  if (a is num && b is num) {
    return (a - b).abs() <= 1e-6 * (1 + a.abs() + b.abs());
  }
  return a == b;
}

/// Shows base64 text as text when it is printable, else as it is.
String _show(Object? v) {
  if (v is String) {
    try {
      final bytes = base64Decode(v);
      final text = utf8
          .decode(bytes, allowMalformed: false)
          .replaceAll('\u0000', '');
      if (text.isNotEmpty && RegExp(r'^[\x20-\x7e\n\r\t]+$').hasMatch(text)) {
        return '"${text.trim()}"';
      }
    } on Object {
      // not base64 text: show it as it is
    }
    return '"$v"';
  }
  return '$v';
}

void _diff(List<String> args) {
  final a = _parse(args);
  if (a.positional.length != 2) _usage();
  final before = _flat(_load(a.positional[0]));
  final after = _flat(_load(a.positional[1]));
  final noisy = <String>{};
  final noiseFile = a.noise;
  if (noiseFile != null) {
    final other = _flat(_load(noiseFile));
    for (final e in before.entries) {
      if (other.containsKey(e.key) && !_same(e.value, other[e.key])) {
        noisy.add(e.key);
      }
    }
  }
  final names = {...before.keys, ...after.keys}.toList()..sort();
  var shown = 0;
  for (final name in names) {
    if (!_wanted(name, a.prefixes) || noisy.contains(name)) continue;
    final x = before[name];
    final y = after[name];
    if (before.containsKey(name) && after.containsKey(name) && _same(x, y)) {
      continue;
    }
    stdout.writeln('$name\t${_show(x)}\t->\t${_show(y)}');
    shown++;
  }
  stdout.writeln(
    '\n$shown changed, ${noisy.length} left out as noise '
    '(${before.length} values before, ${after.length} after).',
  );
}
