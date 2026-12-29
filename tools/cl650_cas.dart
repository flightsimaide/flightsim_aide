// Prints the CAS messages the Hot Start CL650 shows now, read from the
// aircraft's ARINC 429 bus datarefs in the running X-Plane (web API, port
// 8086). It only reads.
//
//   dart run tools/cl650_cas.dart --aircraft <CL650 folder> [--watch]
//       [--bus L-DCU-2] [--api http://127.0.0.1:8086]
//   dart run tools/cl650_cas.dart --aircraft <CL650 folder>
//       --snapshot <file.json>      (a file made by tools/dataref_diff.dart)
//
// How it is decoded (measured on the aircraft, 2026-12-29):
//  * The DCUs publish the active messages on `EICAS/1/MSGSET0` to `MSGSET7` of
//    the buses L-DCU-2 and L-DCU-5 (`EICAS/3` on R-DCU-2 and R-DCU-5), all four
//    equal: `abus/CL650/ARINC429/<bus>/words/EICAS/1/MSGSETn`.
//  * Each word is 8 bytes, base64. It holds 62 messages: message number `i`
//    (counting the lines of `CAS_list.bconf` that start with `DEFNCAS` from 0)
//    is bit `i mod 62` of word `i div 62`, bit 0 being the lowest bit of the
//    first byte. A set bit is an active message, including the ones the CAS
//    button hides.
//  * The severity comes from the list: WARN red, CAUT yellow, ADV green,
//    INFO white.
//
// The message names are the aircraft's own and are read from its
// `plugins/systems/pl21/conf/CAS_list.bconf` at run time; this file holds none
// of them and none may be copied into the repository.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

const _perWord = 62;
const _words = 8;

class CasMessage {
  const CasMessage(this.index, this.name, this.severity);

  final int index;
  final String name;
  final String severity;

  String get colour => switch (severity) {
    'WARN' => 'red',
    'CAUT' => 'yellow',
    'ADV' => 'green',
    'INFO' => 'white',
    _ => '-',
  };
}

/// The messages of `CAS_list.bconf`, in file order.
List<CasMessage> readList(String text) {
  final out = <CasMessage>[];
  final line = RegExp(
    r'^DEFNCAS,\s*"([^"]*)"\s*,\s*"([^"]*)"',
    multiLine: true,
  );
  for (final m in line.allMatches(text)) {
    out.add(CasMessage(out.length, m.group(1)!, m.group(2)!));
  }
  return out;
}

/// The indexes of the set bits of the eight base64 words.
Set<int> activeIndexes(List<String> words) {
  final out = <int>{};
  for (var s = 0; s < words.length; s++) {
    final bytes = base64Decode(words[s]);
    for (var k = 0; k < _perWord && (k >> 3) < bytes.length; k++) {
      if ((bytes[k >> 3] >> (k & 7)) & 1 == 1) out.add(s * _perWord + k);
    }
  }
  return out;
}

String _name(String bus, int word) =>
    'abus/CL650/ARINC429/$bus/words/EICAS/${bus.startsWith('R-') ? 3 : 1}/MSGSET$word';

Future<void> main(List<String> args) async {
  String? aircraft;
  String? snapshot;
  var bus = 'L-DCU-2';
  var api = 'http://127.0.0.1:8086';
  var watch = false;
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--aircraft' when i + 1 < args.length:
        aircraft = args[++i];
      case '--snapshot' when i + 1 < args.length:
        snapshot = args[++i];
      case '--bus' when i + 1 < args.length:
        bus = args[++i];
      case '--api' when i + 1 < args.length:
        api = args[++i];
      case '--watch':
        watch = true;
      default:
        _usage();
    }
  }
  if (aircraft == null) _usage();
  final confFile = File(
    '$aircraft/plugins/systems/pl21/conf/CAS_list.bconf'.replaceAll('\\', '/'),
  );
  if (!confFile.existsSync()) {
    stderr.writeln('Not found: ${confFile.path}');
    exit(1);
  }
  final list = readList(confFile.readAsStringSync());
  stdout.writeln('${list.length} messages in the aircraft list.');

  Future<List<String>> read;
  final snap = snapshot;
  if (snap != null) {
    final data = (jsonDecode(File(snap).readAsStringSync()) as Map)
        .cast<String, Object?>();
    read = Future.value([
      for (var w = 0; w < _words; w++) data[_name(bus, w)] as String,
    ]);
    _print(list, activeIndexes(await read));
    return;
  }

  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  Future<Object?> get(String path) async {
    final response = await (await client.getUrl(Uri.parse('$api$path')))
        .close();
    final body = await utf8.decodeStream(response);
    if (response.statusCode != 200) return null;
    return (jsonDecode(body) as Map<String, Object?>)['data'];
  }

  final ids = <int>[];
  try {
    for (var w = 0; w < _words; w++) {
      final found = await get(
        '/api/v2/datarefs?filter%5Bname%5D=${Uri.encodeQueryComponent(_name(bus, w))}',
      );
      final id = (found is List && found.isNotEmpty)
          ? (found.first as Map)['id'] as int?
          : null;
      if (id == null) {
        stderr.writeln('No dataref ${_name(bus, w)}: is the CL650 loaded?');
        exit(1);
      }
      ids.add(id);
    }
  } on SocketException catch (e) {
    stderr.writeln('Cannot reach the X-Plane web API at $api: $e');
    exit(1);
  }

  Future<Set<int>?> now() async {
    final words = <String>[];
    for (final id in ids) {
      final v = await get('/api/v2/datarefs/$id/value');
      if (v is! String) return null;
      words.add(v);
    }
    return activeIndexes(words);
  }

  var active = await now();
  if (active == null) {
    stderr.writeln('The message words could not be read.');
    exit(1);
  }
  _print(list, active);
  if (!watch) {
    client.close();
    return;
  }
  stdout.writeln('\nWatching; Ctrl+C to stop.');
  while (true) {
    await Future<void>.delayed(const Duration(seconds: 1));
    final next = await now();
    if (next == null) continue;
    for (final i in next.difference(active!).toList()..sort()) {
      stdout.writeln('+ ${_label(list, i)}');
    }
    for (final i in active.difference(next).toList()..sort()) {
      stdout.writeln('- ${_label(list, i)}');
    }
    active = next;
  }
}

String _label(List<CasMessage> list, int i) => i < list.length
    ? '${list[i].name} (${list[i].colour})'
    : 'message $i (not in the list)';

void _print(List<CasMessage> list, Set<int> active) {
  const order = ['WARN', 'CAUT', 'ADV', 'INFO'];
  final known = [
    for (final i in active)
      if (i < list.length) list[i],
  ];
  known.sort((a, b) {
    final x = order.indexOf(a.severity), y = order.indexOf(b.severity);
    return (x < 0 ? 9 : x).compareTo(y < 0 ? 9 : y) != 0
        ? (x < 0 ? 9 : x).compareTo(y < 0 ? 9 : y)
        : a.index.compareTo(b.index);
  });
  stdout.writeln('${active.length} active:');
  for (final m in known) {
    stdout.writeln('  ${m.colour.padRight(6)} ${m.name}');
  }
  final unknown = active.where((i) => i >= list.length);
  if (unknown.isNotEmpty) {
    stdout.writeln(
      '  (${unknown.length} bits beyond the list: ${unknown.join(', ')})',
    );
  }
}

Never _usage() {
  stderr.writeln(
    'usage: dart run tools/cl650_cas.dart --aircraft <CL650 folder> '
    '[--watch] [--bus L-DCU-2] [--api url] [--snapshot file.json]',
  );
  exit(64);
}
