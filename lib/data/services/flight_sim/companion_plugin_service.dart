import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../../utils/app_exception.dart';
import '../../../utils/result.dart';
import 'model/plugin_endpoint.dart';
import 'model/raw_aircraft_info.dart';
import 'model/raw_checklist_choices.dart';
import 'model/raw_checklist_response.dart';
import 'model/raw_hello.dart';
import 'model/raw_pairing.dart';

/// The protocol version this app speaks.
const requiredProtocolVersion = 1;

/// The companion plugin's plain-HTTP API (`plugin/PROTOCOL.md` sections 2, 4
/// and 5). Every method returns a [Result]; nothing throws.
abstract class CompanionPluginService {
  /// `GET /v1/hello` on [host]:[port]. Returns the answer whatever protocol
  /// version it carries; the caller decides what a mismatch means.
  /// With [token] the hello also says what that token may do.
  Future<Result<RawHello>> getHello(String host, int port, {String? token});

  /// `POST /v1/pair` on [host]:[port] (`PROTOCOL.md` section 14): asks the
  /// user of the sim to let this device in. [name] is what the user knows the
  /// device by (its model), [details] its system.
  Future<Result<RawPairAnswer>> askToPair(
    String host,
    int port, {
    required String name,
    required String details,
  });

  /// `POST /v1/pair` with the [requestId] an earlier ask returned: how it
  /// went. An approved answer carries the token once.
  Future<Result<RawPairAnswer>> pollPairing(
    String host,
    int port,
    String requestId,
  );

  /// Whether the plugin lets [endpoint] in: a plain request that answers
  /// [PairingRequired] when the token is missing or no longer accepted.
  Future<Result<void>> checkAccess(PluginEndpoint endpoint);

  /// `GET /v1/aircraft`. A protocol version other than
  /// [requiredProtocolVersion] is a [PluginVersionMismatch].
  Future<Result<RawAircraftInfo>> getAircraft(PluginEndpoint endpoint);

  /// `GET /v1/checklist`, sending `If-None-Match` when [ifNoneMatch] is given.
  /// A `404` is [NoChecklistForAircraft].
  Future<Result<RawChecklistFetch>> getChecklist(
    PluginEndpoint endpoint, {
    String? ifNoneMatch,
  });

  /// `GET /v1/installed` (`PROTOCOL.md` section 15): every aircraft that has a
  /// checklist. A plugin without it is [PluginTooOld].
  Future<Result<List<RawAircraftInfo>>> getInstalledAircraft(
    PluginEndpoint endpoint,
  );

  /// `POST /v1/installed-checklist`: the file of the listed aircraft at
  /// [aircraftPath], byte for byte.
  Future<Result<Uint8List>> getInstalledChecklist(
    PluginEndpoint endpoint,
    String aircraftPath,
  );

  /// `GET /v1/checklists` (Microsoft Flight Simulator only; another simulator
  /// answers 404, which is a [ProtocolError]).
  Future<Result<RawChecklistChoices>> getChecklists(PluginEndpoint endpoint);

  /// `POST /v1/checklist-choice`: [checklist] is one of the listed names, or
  /// null to take the earlier pick for the loaded aircraft back. With
  /// [remember] false the checklist is used until the aircraft loads again and
  /// nothing is stored on the simulator's PC.
  Future<Result<void>> chooseChecklist(
    PluginEndpoint endpoint,
    String? checklist, {
    bool remember = true,
  });
}

/// [CompanionPluginService] over `package:http`.
class HttpCompanionPluginService implements CompanionPluginService {
  /// Creates the service. [client] is injected so tests can stub it.
  HttpCompanionPluginService({
    required this.client,
    this.timeout = const Duration(seconds: 3),
    this.catalogTimeout = const Duration(seconds: 30),
  });

  /// The HTTP client; injected so tests can stub it.
  final http.Client client;

  /// How long one request may take before it counts as unreachable.
  final Duration timeout;

  /// The same for the installed aircraft: the plugin reads every `.acf` it
  /// lists, and they can be large.
  final Duration catalogTimeout;

  /// Closes the HTTP client.
  void dispose() => client.close();

  @override
  Future<Result<RawHello>> getHello(
    String host,
    int port, {
    String? token,
  }) async {
    final response = await _get(
      Uri(scheme: 'http', host: host, port: port, path: '/v1/hello'),
      headers: {'Authorization': ?(token == null ? null : 'Bearer $token')},
    );
    return switch (response) {
      Error(:final error) => Error(error),
      Ok(:final value) => _parse(value, _hello),
    };
  }

  @override
  Future<Result<void>> checkAccess(PluginEndpoint endpoint) async {
    final response = await _get(
      endpoint.baseUri.replace(path: '/v1/aircraft'),
      headers: endpoint.authHeaders,
    );
    return switch (response) {
      Error(:final error) => Error(error),
      Ok(:final value) =>
        value.statusCode == 401 ? Error(PairingRequired()) : const Ok(null),
    };
  }

  @override
  Future<Result<RawPairAnswer>> askToPair(
    String host,
    int port, {
    required String name,
    required String details,
  }) => _pairRequest(host, port, {'name': name, 'details': details});

  @override
  Future<Result<RawPairAnswer>> pollPairing(
    String host,
    int port,
    String requestId,
  ) => _pairRequest(host, port, {'requestId': requestId});

  Future<Result<RawPairAnswer>> _pairRequest(
    String host,
    int port,
    Map<String, Object?> body,
  ) async {
    try {
      final response = await client
          .post(
            Uri(scheme: 'http', host: host, port: port, path: '/v1/pair'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(timeout);
      switch (response.statusCode) {
        case 403:
          return const Ok(RawPairDenied());
        case 410:
          return const Ok(RawPairExpired());
        case 429:
          return const Ok(RawPairBusy());
      }
      return _parse(response, (json) {
        if (_optString(json['status']) == 'approved') {
          return RawPairApproved(
            token: _string(json, 'token'),
            id: _string(json, 'id'),
            name: _optString(json['name']) ?? '',
            canWrite: json['access'] == 'write',
          );
        }
        return RawPairPending(_string(json, 'requestId'));
      }, acceptAccepted: true);
    } on TimeoutException {
      return Error(PluginUnreachable());
    } on SocketException catch (e) {
      return Error(PluginUnreachable(noRouteToHost: _isNoRoute(e)));
    } on http.ClientException catch (e) {
      return Error(PluginUnreachable(noRouteToHost: _isNoRoute(e)));
    } on HttpException {
      return Error(PluginUnreachable());
    }
  }

  @override
  Future<Result<RawAircraftInfo>> getAircraft(PluginEndpoint endpoint) async {
    final response = await _get(
      endpoint.baseUri.replace(path: '/v1/aircraft'),
      headers: endpoint.authHeaders,
    );
    return switch (response) {
      Error(:final error) => Error(error),
      Ok(:final value) => _parse(value, _aircraft),
    };
  }

  @override
  Future<Result<RawChecklistFetch>> getChecklist(
    PluginEndpoint endpoint, {
    String? ifNoneMatch,
  }) async {
    final response = await _get(
      endpoint.baseUri.replace(path: '/v1/checklist'),
      headers: {...endpoint.authHeaders, 'If-None-Match': ?ifNoneMatch},
    );
    return switch (response) {
      Error(:final error) => Error(error),
      Ok(:final value) => _checklist(value),
    };
  }

  @override
  Future<Result<List<RawAircraftInfo>>> getInstalledAircraft(
    PluginEndpoint endpoint,
  ) async {
    final response = await _get(
      endpoint.baseUri.replace(path: '/v1/installed'),
      headers: endpoint.authHeaders,
      within: catalogTimeout,
    );
    return switch (response) {
      Error(:final error) => Error(error),
      Ok(:final value) =>
        value.statusCode == 404
            ? Error(PluginTooOld())
            : _parse(value, _installed),
    };
  }

  @override
  Future<Result<Uint8List>> getInstalledChecklist(
    PluginEndpoint endpoint,
    String aircraftPath,
  ) async {
    try {
      final response = await client
          .post(
            endpoint.baseUri.replace(path: '/v1/installed-checklist'),
            headers: {
              'Content-Type': 'application/json',
              ...endpoint.authHeaders,
            },
            body: jsonEncode({'aircraftPath': aircraftPath}),
          )
          .timeout(catalogTimeout);
      if (response.statusCode == 200) return Ok(response.bodyBytes);
      if (response.statusCode == 401) return Error(PairingRequired());
      return Error(ProtocolError(_refusal(response)));
    } on TimeoutException {
      return Error(PluginUnreachable());
    } on SocketException catch (e) {
      return Error(PluginUnreachable(noRouteToHost: _isNoRoute(e)));
    } on http.ClientException catch (e) {
      return Error(PluginUnreachable(noRouteToHost: _isNoRoute(e)));
    } on HttpException {
      return Error(PluginUnreachable());
    }
  }

  List<RawAircraftInfo> _installed(Map<String, Object?> json) {
    final list = json['aircraft'];
    if (list is! List || list.any((a) => a is! Map<String, Object?>)) {
      throw ProtocolError('"aircraft" is missing or not a list of objects');
    }
    return [
      for (final a in list.cast<Map<String, Object?>>())
        RawAircraftInfo(
          protocolVersion: requiredProtocolVersion,
          generation: 0,
          icao: _optString(a['icao']) ?? '',
          description: _optString(a['description']) ?? '',
          aircraftPath: _string(a, 'aircraftPath'),
          checklistModified: _int(a, 'checklistModified'),
          checklistSize: _int(a, 'checklistSize'),
          name: _optString(a['name']) ?? '',
          manufacturer: _optString(a['manufacturer']) ?? '',
          developer: _optString(a['developer']) ?? '',
          categories: _words(a['categories']),
        ),
    ];
  }

  static List<String> _words(Object? value) => switch (value) {
    final List<Object?> list => list.whereType<String>().toList(),
    _ => const [],
  };

  @override
  Future<Result<RawChecklistChoices>> getChecklists(
    PluginEndpoint endpoint,
  ) async {
    final response = await _get(
      endpoint.baseUri.replace(path: '/v1/checklists'),
      headers: endpoint.authHeaders,
    );
    return switch (response) {
      Error(:final error) => Error(error),
      Ok(:final value) => _parse(value, _checklists),
    };
  }

  @override
  Future<Result<void>> chooseChecklist(
    PluginEndpoint endpoint,
    String? checklist, {
    bool remember = true,
  }) async {
    try {
      final response = await client
          .post(
            endpoint.baseUri.replace(path: '/v1/checklist-choice'),
            headers: {
              'Content-Type': 'application/json',
              ...endpoint.authHeaders,
            },
            body: jsonEncode({
              'checklist': checklist,
              if (!remember) 'remember': false,
            }),
          )
          .timeout(timeout);
      if (response.statusCode == 200) return const Ok(null);
      if (response.statusCode == 401) return Error(PairingRequired());
      return Error(ProtocolError(_refusal(response)));
    } on TimeoutException {
      return Error(PluginUnreachable());
    } on SocketException catch (e) {
      return Error(PluginUnreachable(noRouteToHost: _isNoRoute(e)));
    } on http.ClientException catch (e) {
      return Error(PluginUnreachable(noRouteToHost: _isNoRoute(e)));
    } on HttpException {
      return Error(PluginUnreachable());
    }
  }

  /// "HTTP 404 unknown_checklist" from an error answer.
  static String _refusal(http.Response response) {
    try {
      final json = jsonDecode(utf8.decode(response.bodyBytes));
      if (json is Map<String, Object?> && json['error'] is String) {
        return 'HTTP ${response.statusCode} ${json['error']}';
      }
    } on FormatException {
      // fall through to the plain status
    }
    return 'HTTP ${response.statusCode}';
  }

  Future<Result<http.Response>> _get(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration? within,
  }) async {
    try {
      final response = await client
          .get(uri, headers: headers)
          .timeout(within ?? timeout);
      return Ok(response);
    } on TimeoutException {
      return Error(PluginUnreachable());
    } on SocketException catch (e) {
      return Error(PluginUnreachable(noRouteToHost: _isNoRoute(e)));
    } on http.ClientException catch (e) {
      return Error(PluginUnreachable(noRouteToHost: _isNoRoute(e)));
    } on HttpException {
      return Error(PluginUnreachable());
    }
  }

  /// errno 65 is `EHOSTUNREACH` on Apple platforms. `package:http` wraps the
  /// socket error in a `ClientException`, keeping only its text.
  static bool _isNoRoute(Object error) => switch (error) {
    SocketException(:final osError) => osError?.errorCode == 65,
    http.ClientException(:final message) => message.contains('errno = 65'),
    _ => false,
  };

  Result<T> _parse<T>(
    http.Response response,
    T Function(Map<String, Object?>) build, {
    bool acceptAccepted = false,
  }) {
    if (response.statusCode == 401) return Error(PairingRequired());
    if (response.statusCode != 200 &&
        !(acceptAccepted && response.statusCode == 202)) {
      return Error(ProtocolError('HTTP ${response.statusCode}'));
    }
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      return Error(ProtocolError('the body is not valid JSON'));
    }
    if (json is! Map<String, Object?>) {
      return Error(ProtocolError('the body is not a JSON object'));
    }
    try {
      return Ok(build(json));
    } on AppException catch (e) {
      return Error(e);
    }
  }

  RawHello _hello(Map<String, Object?> json) {
    final version = _int(json, 'protocolVersion');
    final port = _int(json, 'port');
    final streamPath = _string(json, 'streamPath');
    final sim = json['sim'];
    final pairing = json['pairing'];
    final product = json['product'];
    final simMap = sim is Map<String, Object?>
        ? sim
        : const <String, Object?>{};
    return RawHello(
      protocolVersion: version,
      port: port,
      streamPath: streamPath,
      runId: _string(json, 'runId'),
      simKind: _optString(simMap['kind']),
      simVersion: _optString(simMap['version']),
      os: _optString(json['os']),
      pluginVersion: _optString(json['pluginVersion']),
      writes: json['writes'] is bool ? json['writes'] as bool : null,
      installId: _optString(json['installId']),
      paired: pairing is Map<String, Object?> && pairing['paired'] is bool
          ? pairing['paired'] as bool
          : null,
      canWrite: pairing is Map<String, Object?> && pairing['paired'] == true
          ? pairing['access'] == 'write'
          : null,
      maxSubscriptions: switch (_optInt(json['maxSubscriptions'])) {
        final int n when n > 0 => n,
        _ => RawHello.defaultMaxSubscriptions,
      },
      // A plugin older than 0.21.0 names no product; it is told apart by the
      // subscription limit it has advertised since 0.12.0.
      isFlightSimAide: product == null
          ? (_optInt(json['maxSubscriptions']) ?? 0) > 0
          : product == RawHello.flightSimAideProduct,
    );
  }

  RawChecklistChoices _checklists(Map<String, Object?> json) {
    final names = json['checklists'];
    if (names is! List || names.any((n) => n is! String)) {
      throw ProtocolError('"checklists" is missing or not a list of texts');
    }
    return RawChecklistChoices(
      checklists: List<String>.unmodifiable(names.cast<String>()),
      title: _optString(json['title']) ?? '',
      folder: _optString(json['folder']) ?? '',
      current: _optString(json['current']) ?? '',
      system: _optString(json['system']) ?? '',
    );
  }

  RawAircraftInfo _aircraft(Map<String, Object?> json) {
    final version = _int(json, 'protocolVersion');
    if (version != requiredProtocolVersion) {
      throw PluginVersionMismatch(
        found: version,
        required: requiredProtocolVersion,
      );
    }
    return RawAircraftInfo(
      protocolVersion: version,
      generation: _int(json, 'generation'),
      icao: _optString(json['icao']) ?? '',
      description: _optString(json['description']) ?? '',
      aircraftPath: _string(json, 'aircraftPath'),
      checklistPath: _optString(json['checklistPath']),
      checklistModified: _optInt(json['checklistModified']),
      checklistSize: _optInt(json['checklistSize']),
      choiceNeeded: json['choiceNeeded'] == true,
      name: _optString(json['name']) ?? '',
      manufacturer: _optString(json['manufacturer']) ?? '',
      developer: _optString(json['developer']) ?? '',
      categories: _words(json['categories']),
    );
  }

  Result<RawChecklistFetch> _checklist(http.Response response) {
    switch (response.statusCode) {
      case 304:
        return const Ok(NotModified());
      case 401:
        return Error(PairingRequired());
      case 404:
        return Error(NoChecklistForAircraft());
      case 200:
        final etag = response.headers['etag'];
        final generation = int.tryParse(
          response.headers['x-aircraft-generation'] ?? '',
        );
        if (etag == null || generation == null) {
          return Error(
            ProtocolError('the checklist answer lacks ETag or generation'),
          );
        }
        return Ok(
          RawChecklistResponse(
            bytes: response.bodyBytes,
            etag: etag,
            generation: generation,
          ),
        );
      default:
        return Error(ProtocolError('HTTP ${response.statusCode}'));
    }
  }

  static int _int(Map<String, Object?> json, String key) {
    final value = json[key];
    if (value is int) return value;
    throw ProtocolError('"$key" is missing or not an integer');
  }

  static String _string(Map<String, Object?> json, String key) {
    final value = json[key];
    if (value is String) return value;
    throw ProtocolError('"$key" is missing or not a string');
  }

  static String? _optString(Object? value) => value is String ? value : null;

  static int? _optInt(Object? value) => value is int ? value : null;
}
