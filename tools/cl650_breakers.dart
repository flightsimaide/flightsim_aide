// Lists every Hot Start CL650 circuit breaker that is pulled (the dataref
// reads 1; 0 is pushed in).
//
//   dart run tools/cl650_breakers.dart <pluginBaseUrl> [--all] [--names FILE]
//
// FILE lists the dataref names, one per line, name first and tab separated
// (the default is Documentation/Reference/datarefs/cl650_datarefs.txt, a local
// file that is not in the repository). Only names that start with CL650/CB/ and
// end with _value are used. --all also lists the breakers that are in.
// Reads through the plugin stream, at most 100 subscriptions per connection.
// Exit code: 0 all in, 1 some out or unreadable, 2 usage error.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  final positional = <String>[];
  var file = 'Documentation/Reference/datarefs/cl650_datarefs.txt';
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--names' && i + 1 < args.length) {
      file = args[++i];
    } else if (!args[i].startsWith('--')) {
      positional.add(args[i]);
    }
  }
  if (positional.length != 1 || !File(file).existsSync()) {
    stderr.writeln(
      'usage: dart run tools/cl650_breakers.dart <pluginBaseUrl> '
      '[--all] [--names FILE]  (names file not found: $file)',
    );
    exitCode = 2;
    return;
  }
  final base = Uri.parse(positional.first);
  final all = args.contains('--all');
  final names = File(file)
      .readAsLinesSync()
      .map((l) => l.split('\t').first)
      .where((n) => n.startsWith('CL650/CB/') && n.endsWith('_value'))
      .toList();
  final values = <String, num?>{};
  final unknown = <String>[];
  for (var start = 0; start < names.length; start += 100) {
    final chunk = names.sublist(
      start,
      start + 100 > names.length ? names.length : start + 100,
    );
    final WebSocket ws;
    try {
      ws = await WebSocket.connect(
        base.replace(scheme: 'ws', path: '/v1/stream').toString(),
      );
    } on Object catch (e) {
      stderr.writeln('cannot connect to $base: $e');
      exitCode = 1;
      return;
    }
    final got = <int, num?>{};
    final done = Completer<void>();
    ws.listen((m) {
      final j = jsonDecode(m as String) as Map<String, dynamic>;
      if (j['op'] == 'error' && j['id'] is int) {
        unknown.add(chunk[j['id'] as int]);
        got[j['id'] as int] = null;
      } else if (j['op'] == 'values') {
        (j['v'] as Map<String, dynamic>).forEach(
          (k, v) => got[int.parse(k)] = v as num?,
        );
      }
      if (got.length >= chunk.length && !done.isCompleted) done.complete();
    });
    for (var i = 0; i < chunk.length; i++) {
      ws.add(
        jsonEncode({'op': 'subscribe', 'id': i, 'name': chunk[i], 'hz': 1}),
      );
    }
    await done.future.timeout(const Duration(seconds: 15), onTimeout: () {});
    await ws.close();
    for (var i = 0; i < chunk.length; i++) {
      values[chunk[i]] = got[i];
    }
  }
  final out = values.entries.where((e) => e.value != 0).toList();
  stdout.writeln(
    '${names.length} breakers, ${values.values.where((v) => v == 0).length} in, '
    '${values.values.where((v) => v == 1).length} out, '
    '${values.values.where((v) => v == null).length} unreadable',
  );
  for (final e in out) {
    stdout.writeln(
      '${e.value == null ? "?" : "OUT"}  ${e.key.replaceFirst("CL650/CB/", "")}',
    );
  }
  if (out.isNotEmpty) exitCode = 1;
  if (all) {
    for (final e in values.entries.where((e) => e.value == 0)) {
      stdout.writeln('in   ${e.key.replaceFirst("CL650/CB/", "")}');
    }
  }
}
