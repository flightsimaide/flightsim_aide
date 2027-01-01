// Prints the CAS messages the Hot Start CL650 shows now, read from the
// aircraft's ARINC 429 bus datarefs in the running X-Plane (web API, port
// 8086). It only reads.
//
//   dart run tools/cl650_cas.dart --aircraft <CL650 folder> [--watch]
//       [--bus L-DCU-2] [--api http://127.0.0.1:8086]
//   dart run tools/cl650_cas.dart --aircraft <CL650 folder>
//       --snapshot <file.json>      (a file made by tools/dataref_diff.dart)
//   dart run tools/cl650_cas.dart --aircraft <CL650 folder> --name "<MESSAGE>"
//       prints the dataref name of that message's bit, for a checklist
//       condition (`GRAMMAR.md` N8, plugin 0.18.0): 1 while it is active.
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
//  * Bit 62 of each word is the freshness flag: clear while the data is live,
//    set while the buffer is stale (the unpowered aircraft reads all ones). A
//    stale word is not read as messages.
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

/// Whether any of the eight base64 words has its freshness bit (62) set: the
/// buffer is stale and its message bits mean nothing.
bool isStale(List<String> words) {
  for (final w in words) {
    final bytes = base64Decode(w);
    if (bytes.length < 8 || (bytes[7] >> 6) & 1 == 1) return true;
  }
  return false;
}

/// The indexes of the set bits of the eight base64 words, or null when the
/// words are stale.
Set<int>? activeIndexes(List<String> words) {
  if (isStale(words)) return null;
  final out = <int>{};
  for (var s = 0; s < words.length; s++) {
    final bytes = base64Decode(words[s]);
    for (var k = 0; k < _perWord && (k >> 3) < bytes.length; k++) {
      if ((bytes[k >> 3] >> (k & 7)) & 1 == 1) out.add(s * _perWord + k);
    }
  }
  return out;
}

/// The plugin's name for the bit of message [index] (`PROTOCOL.md` section 9,
/// `name[byte].bit`): 1 while the message is active.
String bitName(String bus, int index) {
  final word = index ~/ _perWord;
  final k = index % _perWord;
  return '${_name(bus, word)}[${k >> 3}].${k & 7}';
}

String _name(String bus, int word) =>
    'abus/CL650/ARINC429/$bus/words/EICAS/${bus.startsWith('R-') ? 3 : 1}/MSGSET$word';

Future<void> main(List<String> args) async {
  String? aircraft;
  String? snapshot;
  var bus = 'L-DCU-2';
  var api = 'http://127.0.0.1:8086';
  var watch = false;
  String? message;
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
      case '--name' when i + 1 < args.length:
        message = args[++i];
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
  final wanted = message;
  if (wanted != null) {
    final hits = list.where(
      (m) => m.name.toLowerCase() == wanted.trim().toLowerCase(),
    );
    if (hits.isEmpty) {
      stderr.writeln('No message "$wanted" in the aircraft list.');
      exit(1);
    }
    for (final m in hits) {
      stdout.writeln('${bitName(bus, m.index)}\t${m.name} (${m.colour})');
    }
    return;
  }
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

  /// The active messages now; null when a word could not be read. A stale
  /// buffer gives an empty set and [stale] is true.
  var stale = false;
  Future<Set<int>?> now() async {
    final words = <String>[];
    for (final id in ids) {
      final v = await get('/api/v2/datarefs/$id/value');
      if (v is! String) return null;
      words.add(v);
    }
    final active = activeIndexes(words);
    stale = active == null;
    return active ?? <int>{};
  }

  var active = await now();
  if (active == null) {
    stderr.writeln('The message words could not be read.');
    exit(1);
  }
  _print(list, active, stale: stale);
  if (!watch) {
    client.close();
    return;
  }
  stdout.writeln('\nWatching; Ctrl+C to stop.');
  while (true) {
    await Future<void>.delayed(const Duration(seconds: 1));
    final next = await now();
    if (next == null) continue;
    if (stale) {
      stdout.writeln('! the message buffer is stale');
    }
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

void _print(List<CasMessage> list, Set<int>? active, {bool stale = false}) {
  if (active == null || stale) {
    stdout.writeln('The message buffer is stale (freshness bit set): no data.');
    return;
  }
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
    '[--watch] [--bus L-DCU-2] [--api url] [--snapshot file.json] '
    '[--name "MESSAGE"]',
  );
  exit(64);
}
