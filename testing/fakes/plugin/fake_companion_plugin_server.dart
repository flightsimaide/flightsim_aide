import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'fake_plugin_stream_engine.dart';

/// Where the golden files live, relative to the project root.
const protocolFixtureDir = 'testing/fixtures/protocol';

/// A Dart implementation of the companion plugin protocol
/// (`plugin/PROTOCOL.md`) on loopback and an ephemeral port.
///
/// The fake is the specification: the plugin core and the real plugin must
/// answer the shared cases (`tools/protocol_contract.dart`) the same way.
/// State is set by the test; the defaults are the golden files.
class FakeCompanionPluginServer {
  FakeCompanionPluginServer._(this._server, this.stream, this._tickInterval) {
    final golden = jsonDecode(
      File('$protocolFixtureDir/aircraft_with_checklist.json')
          .readAsStringSync(),
    ) as Map<String, Object?>;
    _generation = golden['generation']! as int;
    stream.setSignal(generationSignal, _generation);
    icao = golden['icao']! as String;
    description = golden['description']! as String;
    aircraftPath = golden['aircraftPath']! as String;
    checklistPath = golden['checklistPath'] as String?;
    mtime = golden['checklistModified']! as int;
    checklistBytes = File('$protocolFixtureDir/checklist_sample.txt')
        .readAsBytesSync();
    _listen();
  }

  /// Starts the server on loopback. [port] 0 picks a free port. [now] is the
  /// clock of the stream engine and [tickInterval] how often it ticks (real
  /// time) while the server runs.
  static Future<FakeCompanionPluginServer> start({
    int port = 0,
    Now? now,
    Duration tickInterval = const Duration(milliseconds: 10),
    int maxSubscriptions = FakePluginStreamEngine.defaultMaxSubscriptions,
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    final values = jsonDecode(
      File('$protocolFixtureDir/stream_values.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final engine = FakePluginStreamEngine(
      now: now,
      signals: (values['signals']! as Map<String, Object?>).cast<String, num>(),
      arrays: {
        for (final e
            in (values['arrays'] as Map<String, Object?>? ?? {}).entries)
          e.key: (e.value! as List<Object?>).cast<num>(),
        for (final e
            in (values['bytes'] as Map<String, Object?>? ?? {}).entries)
          e.key: (e.value! as List<Object?>).cast<num>(),
      },
      byteArrays: (values['bytes'] as Map<String, Object?>? ?? {}).keys.toSet(),
      unsupported: (values['unsupported']! as List<Object?>)
          .cast<String>()
          .toSet(),
      maxSubscriptions: maxSubscriptions,
    );
    return FakeCompanionPluginServer._(server, engine, tickInterval);
  }

  /// How many requests each path has received (including failed ones).
  final Map<String, int> requests = {};

  /// The stream engine: set signals, faults and the ack delay here.
  final FakePluginStreamEngine stream;
  final Duration _tickInterval;
  Timer? _ticker;
  final List<WebSocket> _sockets = [];

  /// At most this many stream clients at once; the next gets 503.
  static const maxStreamClients = 4;

  /// The largest checklist the protocol serves.
  static const maxChecklistBytes = 2 * 1024 * 1024;

  HttpServer _server;

  Duration? _delayNext;
  bool _dropNext = false;
  bool _malformedNext = false;
  bool _changeAfterNextAircraft = false;

  // State set by the test.
  int protocolVersion = 1;
  String simKind = 'xplane';
  String simVersion = '12.1.4';

  /// The `os` the hello reports; null leaves the field out.
  String? os = 'windows';
  String pluginVersion = '0.1.0';

  /// The `product` the hello reports; null leaves the field out, as a plugin
  /// older than 0.21.0 or another plugin on the same ports does.
  String? product = 'flightsim_aide';

  /// Holds back the hello's answer, so that another server can answer first.
  Duration helloDelay = Duration.zero;

  /// The `runId` the hello reports; null leaves the field out. Tests change it
  /// to act out an X-Plane restart.
  String? runId = 'a1b2c3d4e5f60718';

  /// Whether this plugin asks the user to approve devices (`PROTOCOL.md`
  /// section 14, plugin 0.20.0): the hello then carries `installId` and
  /// `pairing`, and every request but the hello and `/v1/pair` needs a token.
  bool pairingSupported = false;

  /// The `installId` the hello reports.
  String installId = '0123456789abcdef';

  /// The tokens the user approved, each with whether it may write.
  final Map<String, bool> pairedTokens = {};

  /// Devices waiting for the user's answer, by request id.
  final Map<String, FakePairRequest> pendingRequests = {};

  /// Devices the user denied, by name and address.
  final Set<String> deniedDevices = {};

  /// The tokens of approved requests the device has not collected yet.
  final Map<String, ({String token, bool canWrite, String name})> _approved =
      {};

  final Set<String> _deniedIds = {};

  int _tokenCounter = 0;
  int _requestCounter = 0;

  /// The user approves the waiting request [requestId] (X-Plane's window).
  void approve(String requestId, {bool canWrite = false}) {
    final request = pendingRequests.remove(requestId)!;
    final token = (++_tokenCounter).toRadixString(16).padLeft(32, '0');
    pairedTokens[token] = canWrite;
    _approved[requestId] = (
      token: token,
      canWrite: canWrite,
      name: request.name,
    );
  }

  /// The user denies the waiting request [requestId].
  void deny(String requestId) {
    final request = pendingRequests.remove(requestId)!;
    _deniedIds.add(requestId);
    deniedDevices.add('${request.name}|${request.address}');
  }

  /// The request lapses without an answer.
  void expire(String requestId) => pendingRequests.remove(requestId);

  /// The user changes an approved device (the Devices window).
  void setCanWrite(String token, bool canWrite) =>
      pairedTokens[token] = canWrite;

  /// Forgets every approved device.
  void forgetPaired() => pairedTokens.clear();

  /// Whether the hello carries `maxSubscriptions`; false imitates a plugin
  /// older than 0.12.0.
  bool advertiseMaxSubscriptions = true;
  late int _generation;

  /// The Microsoft Flight Simulator companion's checklist list and pick
  /// (`PROTOCOL.md` section 11). Off, the two paths are 404 as on X-Plane;
  /// the `choice` scenario turns it on.
  bool choiceEnabled = false;

  /// The checklist names `GET /v1/checklists` lists.
  List<String> choiceChecklists = ['alpha', 'beta'];

  /// The loaded aircraft's title `GET /v1/checklists` reports.
  String choiceTitle = 'Test Plane';

  /// The listed name of the checklist in use; empty leaves the field out.
  String choiceCurrent = '';

  /// What the `system` field of the list says, empty to leave it out.
  String choiceSystem = '';

  /// The folder `/v1/checklists` names; empty leaves the field out.
  String choiceFolder = '<Community>/flightsimaide-checklists/checklists';

  /// Whether `/v1/aircraft` says `choiceNeeded`.
  bool choiceNeeded = false;

  /// The picks received, in order (null is a pick taken back).
  final List<String?> picks = [];

  /// The picks received with `remember` false, in order.
  final List<String?> temporaryPicks = [];

  /// Incremented on every aircraft load. Setting it also updates the
  /// `flightsim_aide/aircraft_generation` stream signal.
  int get generation => _generation;
  set generation(int v) {
    _generation = v;
    stream.setSignal(generationSignal, v);
  }

  late String icao;
  late String description;
  late String aircraftPath;
  String? checklistPath;
  Uint8List? checklistBytes;
  late int mtime;

  int get port => _server.port;

  Uri get baseUri => Uri.parse('http://127.0.0.1:$port');

  /// The ETag of the current checklist, or null without one.
  String? get etag {
    final bytes = checklistBytes;
    return bytes == null ? null : '"$mtime-${bytes.length}"';
  }

  /// Puts the server in one of the shared scenarios of `PROTOCOL.md`
  /// section 8: `default`, `no_checklist` or `oversize`.
  void useScenario(String name) {
    switch (name) {
      case 'choice':
        checklistBytes = File('$protocolFixtureDir/checklist_sample.txt')
            .readAsBytesSync();
        choiceEnabled = true;
      case 'default':
        checklistBytes = File('$protocolFixtureDir/checklist_sample.txt')
            .readAsBytesSync();
      case 'no_checklist':
        checklistBytes = null;
        choiceEnabled = false;
      case 'oversize':
        checklistBytes = Uint8List(3 * 1024 * 1024);
      default:
        throw ArgumentError('unknown scenario $name');
    }
  }

  /// The aircraft the plugin reports after [loadAircraft]: the generation
  /// goes up by one (wrapping at 2^31) and the checklist, if any, is new.
  void loadAircraft({
    required String icao,
    required String description,
    required String aircraftPath,
    String? checklistPath,
    List<int>? checklistBytes,
  }) {
    generation = (generation + 1) & 0x7fffffff;
    this.icao = icao;
    this.description = description;
    this.aircraftPath = aircraftPath;
    if (checklistBytes == null) {
      this.checklistBytes = null;
      this.checklistPath = null;
    } else {
      this.checklistBytes = Uint8List.fromList(checklistBytes);
      this.checklistPath =
          checklistPath ??
          '${aircraftPath.substring(0, aircraftPath.lastIndexOf('/'))}/clist.txt';
      mtime += 60000;
    }
  }

  /// A file edit while the sim runs: new mtime and size, the **same**
  /// generation (the generation counts aircraft loads, not file changes).
  void editChecklist(String text) {
    checklistBytes = Uint8List.fromList(utf8.encode(text));
    mtime += 1000;
  }

  /// A restored backup: the mtime goes **down** (the app must refetch on
  /// any difference, not only a newer time).
  void restoreOlder() {
    mtime -= 120000;
  }

  /// The next HTTP request waits [d] before it is answered.
  void delayNext(Duration d) => _delayNext = d;

  /// The next HTTP request has its connection closed without a response.
  void dropNext() => _dropNext = true;

  /// The next `/v1/aircraft` answer is truncated JSON.
  void malformedAircraft() => _malformedNext = true;

  /// After the next `/v1/aircraft` answer is sent, another aircraft is
  /// loaded, so the checklist request that follows sees a new generation.
  void changeAircraftBetweenRequests() => _changeAfterNextAircraft = true;

  /// Stops and starts again on a new port. State is kept.
  Future<void> restart() async {
    await dropStreamConnections();
    await _server.close(force: true);
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _listen();
  }

  /// From now on the stream sends no frame at all (heartbeat, values, pong),
  /// so a client can exercise its stale rule.
  void silence() => stream.silenced = true;

  /// Subscribes are acknowledged [d] later than the next tick.
  void delayAck(Duration d) => stream.ackDelay = d;

  /// Closes every open stream connection from the server side.
  Future<void> dropStreamConnections() async {
    for (final ws in List.of(_sockets)) {
      await ws.close();
    }
    _sockets.clear();
  }

  Future<void> close() async {
    _ticker?.cancel();
    await dropStreamConnections();
    await _server.close(force: true);
  }

  void _listen() {
    _ticker ??= Timer.periodic(_tickInterval, (_) => stream.tick());
    _server.listen(_handle);
  }

  Future<void> _handle(HttpRequest request) async {
    requests.update(request.uri.path, (n) => n + 1, ifAbsent: () => 1);
    final delay = _delayNext;
    if (delay != null) {
      _delayNext = null;
      await Future<void>.delayed(delay);
    }
    if (_dropNext) {
      _dropNext = false;
      final socket = await request.response.detachSocket();
      socket.destroy();
      return;
    }
    final res = request.response;
    final path = request.uri.hasAuthority ? null : request.uri.path;
    final head = request.method == 'HEAD';
    final served = {
      '/v1/hello',
      if (pairingSupported) '/v1/pair',
      '/v1/aircraft',
      '/v1/checklist',
      '/v1/stream',
      if (choiceEnabled) ...{'/v1/checklists', '/v1/checklist-choice'},
    };
    if (path == null || !served.contains(path)) {
      await _error(res, 404, 'not_found', 'No such path.', head: head);
      return;
    }
    if (pairingSupported &&
        path != '/v1/hello' &&
        path != '/v1/pair' &&
        !_paired(request)) {
      await _error(
        res,
        401,
        'unauthorized',
        'This device is not paired with the plugin.',
        head: head,
      );
      return;
    }
    if (path == '/v1/pair') {
      if (request.method != 'POST') {
        res.headers.set('allow', 'POST');
        await _error(
          res,
          405,
          'method_not_allowed',
          'Only POST is allowed.',
          head: false,
        );
        return;
      }
      await _pair(request);
      return;
    }
    if (path == '/v1/checklist-choice') {
      if (request.method != 'POST') {
        res.headers.set('allow', 'POST');
        await _error(
          res,
          405,
          'method_not_allowed',
          'Only POST is allowed.',
          head: head,
        );
        return;
      }
      await _choose(request);
      return;
    }
    if (request.method != 'GET' && !head) {
      res.headers.set('allow', 'GET, HEAD');
      await _error(
        res,
        405,
        'method_not_allowed',
        'Only GET and HEAD are supported.',
        head: false,
      );
      return;
    }
    switch (path) {
      case '/v1/hello':
        await _hello(request, head);
      case '/v1/aircraft':
        await _aircraft(request, head);
      case '/v1/checklist':
        await _checklist(request, head);
      case '/v1/checklists':
        await _json(res, 200, {
          'checklists': choiceChecklists,
          'title': choiceTitle,
          if (choiceCurrent.isNotEmpty) 'current': choiceCurrent,
          if (choiceSystem.isNotEmpty) 'system': choiceSystem,
          if (choiceFolder.isNotEmpty) 'folder': choiceFolder,
        }, head: head);
      default:
        await _streamRequest(request, head);
    }
  }

  String _tokenOf(HttpRequest request) {
    final header = request.headers.value('authorization') ?? '';
    return header.toLowerCase().startsWith('bearer ')
        ? header.substring(7).trim()
        : '';
  }

  bool _paired(HttpRequest request) =>
      pairedTokens.containsKey(_tokenOf(request));

  /// `POST /v1/pair`.
  Future<void> _pair(HttpRequest request) async {
    final res = request.response;
    final raw = await request.fold<List<int>>([], (a, b) => a..addAll(b));
    Object? json;
    try {
      json = jsonDecode(utf8.decode(raw));
    } on FormatException {
      json = null;
    }
    if (json is! Map<String, Object?> ||
        (json['name'] != null && json['name'] is! String) ||
        (json['requestId'] != null && json['requestId'] is! String)) {
      await _error(res, 400, 'bad_request', 'Not understood.', head: false);
      return;
    }
    final requestId = json['requestId'] as String?;
    if (requestId != null) {
      final done = _approved.remove(requestId);
      if (done != null) {
        await _json(res, 200, {
          'status': 'approved',
          'token': done.token,
          'id': done.token.substring(26),
          'name': done.name,
          'access': done.canWrite ? 'write' : 'read',
        }, head: false);
      } else if (pendingRequests.containsKey(requestId)) {
        await _json(res, 202, {
          'status': 'pending',
          'requestId': requestId,
        }, head: false);
      } else if (_deniedIds.contains(requestId)) {
        await _error(res, 403, 'denied', 'No.', head: false);
      } else {
        await _error(res, 410, 'expired', 'Ask again.', head: false);
      }
      return;
    }
    final name = (json['name'] as String?) ?? 'device';
    final address = request.connectionInfo?.remoteAddress.address ?? '';
    if (deniedDevices.contains('$name|$address')) {
      await _error(res, 403, 'denied', 'No.', head: false);
      return;
    }
    // An approved device that asks again collects its approval.
    for (final entry in _approved.entries) {
      if (entry.value.name == name) {
        final done = _approved.remove(entry.key)!;
        await _json(res, 200, {
          'status': 'approved',
          'token': done.token,
          'id': done.token.substring(26),
          'name': done.name,
          'access': done.canWrite ? 'write' : 'read',
        }, head: false);
        return;
      }
    }
    for (final existing in pendingRequests.values) {
      if (existing.name == name && existing.address == address) {
        await _json(res, 202, {
          'status': 'pending',
          'requestId': existing.id,
        }, head: false);
        return;
      }
    }
    final id = (++_requestCounter).toRadixString(16).padLeft(16, '0');
    pendingRequests[id] = FakePairRequest(
      id: id,
      name: name,
      details: (json['details'] as String?) ?? '',
      address: address,
    );
    await _json(res, 202, {'status': 'pending', 'requestId': id}, head: false);
  }

  /// `POST /v1/checklist-choice`.
  Future<void> _choose(HttpRequest request) async {
    final res = request.response;
    final raw = await request.fold<List<int>>([], (a, b) => a..addAll(b));
    if (raw.length > 1024) {
      await _error(res, 413, 'too_large', 'Body over 1 KB.', head: false);
      return;
    }
    Object? json;
    try {
      json = jsonDecode(utf8.decode(raw));
    } on FormatException {
      json = null;
    }
    if (json is! Map<String, Object?> || !json.containsKey('checklist')) {
      await _error(res, 400, 'bad_request', 'Not understood.', head: false);
      return;
    }
    final name = json['checklist'];
    if (name != null && name is! String) {
      await _error(res, 400, 'bad_request', 'Not understood.', head: false);
      return;
    }
    if (name != null && !choiceChecklists.contains(name)) {
      await _error(
        res,
        404,
        'unknown_checklist',
        'No checklist has that name.',
        head: false,
      );
      return;
    }
    final remember = json['remember'];
    if (remember != null && remember is! bool) {
      await _error(res, 400, 'bad_request', 'Not understood.', head: false);
      return;
    }
    if (remember == false) {
      temporaryPicks.add(name as String?);
    } else {
      picks.add(name as String?);
    }
    await _json(res, 200, {'ok': true}, head: false);
  }

  Future<void> _streamRequest(HttpRequest request, bool head) async {
    final res = request.response;
    if (head || !WebSocketTransformer.isUpgradeRequest(request)) {
      await _error(
        res,
        400,
        'upgrade_required',
        'This path needs a WebSocket upgrade.',
        head: head,
      );
      return;
    }
    if (_sockets.length >= maxStreamClients) {
      await _error(res, 503, 'limit', 'At most 4 stream clients.', head: false);
      return;
    }
    final ws = await WebSocketTransformer.upgrade(request);
    _sockets.add(ws);
    final client = stream.addClient((frame) {
      if (ws.readyState != WebSocket.open) return;
      try {
        ws.add(frame);
      } on StateError {
        // The socket closed between the check and the write (a client that
        // dropped or a restart); the listener's onDone removes the client.
      }
    });
    void gone() {
      stream.removeClient(client);
      _sockets.remove(ws);
    }

    ws.listen(
      (message) {
        if (message is String) {
          stream.receive(client, message);
        }
      },
      onDone: gone,
      onError: (Object _) => gone(),
    );
  }

  Future<void> _error(
    HttpResponse res,
    int status,
    String code,
    String message, {
    required bool head,
  }) => _json(res, status, {'error': code, 'message': message}, head: head);

  Future<void> _hello(HttpRequest request, bool head) async {
    if (helloDelay > Duration.zero) await Future<void>.delayed(helloDelay);
    await _json(request.response, 200, {
      'protocolVersion': protocolVersion,
      'product': ?product,
      'sim': {'kind': simKind, 'version': simVersion},
      'os': ?os,
      'pluginVersion': pluginVersion,
      'runId': ?runId,
      'port': port,
      'streamPath': '/v1/stream',
      if (stream.writes != null)
        'writes': pairingSupported
            ? (pairedTokens[_tokenOf(request)] ?? false)
            : stream.writes,
      if (pairingSupported) ...{
        'installId': installId,
        'pairing': {
          'paired': _paired(request),
          if (_paired(request))
            'access': pairedTokens[_tokenOf(request)]! ? 'write' : 'read',
        },
      },
      'maxSubscriptions': ?(advertiseMaxSubscriptions
          ? stream.maxSubscriptions
          : null),
    }, head: head);
  }

  Map<String, Object?> _aircraftMap() {
    final bytes = checklistBytes;
    return {
      'protocolVersion': protocolVersion,
      'generation': generation,
      'icao': icao,
      'description': description,
      'aircraftPath': aircraftPath,
      if (bytes != null) ...{
        'checklistPath': checklistPath,
        'checklistModified': mtime,
        'checklistSize': bytes.length,
      },
      if (choiceNeeded) 'choiceNeeded': true,
    };
  }

  Future<void> _aircraft(HttpRequest request, bool head) async {
    if (_malformedNext) {
      _malformedNext = false;
      final res = request.response;
      final bytes = utf8.encode('{"protocolVersion":1,"generation":');
      res.statusCode = 200;
      res.headers.set('content-type', 'application/json; charset=utf-8');
      res.contentLength = bytes.length;
      if (!head) res.add(bytes);
      await res.close();
      return;
    }
    await _json(request.response, 200, _aircraftMap(), head: head);
    if (_changeAfterNextAircraft) {
      _changeAfterNextAircraft = false;
      loadAircraft(
        icao: 'B738',
        description: 'Boeing 737-800',
        aircraftPath: 'Aircraft/Laminar Research/Boeing B737-800/b738.acf',
        checklistBytes: utf8.encode('sw_checklist:Other\nsw_item:A|B\n'),
      );
    }
  }

  Future<void> _checklist(HttpRequest request, bool head) async {
    final res = request.response;
    final bytes = checklistBytes;
    if (bytes == null) {
      await _error(
        res,
        404,
        'no_checklist',
        'The loaded aircraft has no checklist file.',
        head: head,
      );
      return;
    }
    if (bytes.length > maxChecklistBytes) {
      await _error(
        res,
        413,
        'too_large',
        'The checklist is larger than 2 MB.',
        head: head,
      );
      return;
    }
    final tag = etag!;
    if (_matches(request.headers.value('if-none-match'), tag)) {
      res.statusCode = 304;
      res.headers.set('etag', tag);
      await res.close();
      return;
    }
    res.statusCode = 200;
    res.headers
      ..set('content-type', 'text/plain')
      ..set('etag', tag)
      ..set(
        'last-modified',
        HttpDate.format(
          DateTime.fromMillisecondsSinceEpoch(mtime, isUtc: true),
        ),
      )
      ..set('x-aircraft-generation', '$generation');
    res.contentLength = bytes.length;
    if (!head) res.add(bytes);
    await res.close();
  }

  Future<void> _json(
    HttpResponse res,
    int status,
    Map<String, Object?> body, {
    required bool head,
  }) async {
    final bytes = utf8.encode(jsonEncode(body));
    res.statusCode = status;
    res.headers
      ..set('content-type', 'application/json; charset=utf-8')
      ..set('cache-control', 'no-store');
    res.contentLength = bytes.length;
    if (!head) res.add(bytes);
    await res.close();
  }

  /// `If-None-Match` matching: `*`, or a comma-separated list of (possibly
  /// weak) quoted values compared by exact string equality.
  static bool _matches(String? header, String etag) {
    if (header == null) return false;
    final h = header.trim();
    if (h == '*') return true;
    for (final part in h.split(',')) {
      var p = part.trim();
      if (p.startsWith('W/')) p = p.substring(2);
      if (p == etag) return true;
    }
    return false;
  }
}

/// A device waiting in the fake plugin for the user's answer.
class FakePairRequest {
  /// Creates the request.
  const FakePairRequest({
    required this.id,
    required this.name,
    required this.details,
    required this.address,
  });

  /// What the device polls with.
  final String id;

  /// The model the device gave.
  final String name;

  /// The system the device gave.
  final String details;

  /// The address it asked from.
  final String address;
}
