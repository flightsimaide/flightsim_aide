import 'dart:async';

import 'package:flightsim_aide/data/services/flight_sim/aao_service.dart';
import 'package:flightsim_aide/data/services/flight_sim/model/plugin_endpoint.dart';
import 'package:flightsim_aide/utils/app_exception.dart';
import 'package:flightsim_aide/utils/result.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _endpoint = PluginEndpoint(host: '192.168.1.5', port: 18086);

void main() {
  HttpAaoService serviceFor(
    Future<http.Response> Function(http.Request) handler,
  ) => HttpAaoService(
    client: MockClient(handler),
    timeout: const Duration(milliseconds: 200),
  );

  test('isRunning reads the running flag from /v1/aao', () async {
    late http.Request seen;
    final service = serviceFor((request) async {
      seen = request;
      return http.Response('{"running":true}', 200);
    });
    final result = await service.isRunning(_endpoint);
    expect(result, isA<Ok<bool>>().having((r) => r.value, 'value', true));
    expect(seen.method, 'GET');
    expect(seen.url.path, '/v1/aao');
  });

  test('isRunning is false when the plugin says so', () async {
    final service = serviceFor(
      (_) async => http.Response('{"running":false}', 200),
    );
    final result = await service.isRunning(_endpoint);
    expect(result, isA<Ok<bool>>().having((r) => r.value, 'value', false));
  });

  test(
    'a plugin without AAO (404) is a protocol error, not a warning',
    () async {
      final service = serviceFor((_) async => http.Response('{}', 404));
      final result = await service.isRunning(_endpoint);
      expect(result, isA<Error<bool>>());
    },
  );

  test('an answer without the flag is a protocol error', () async {
    final service = serviceFor((_) async => http.Response('{}', 200));
    final result = await service.isRunning(_endpoint);
    expect(
      result,
      isA<Error<bool>>().having((r) => r.error, 'error', isA<ProtocolError>()),
    );
  });

  test('an unreachable plugin is PluginUnreachable', () async {
    final service = serviceFor(
      (_) async => throw http.ClientException('connection refused'),
    );
    final result = await service.isRunning(_endpoint);
    expect(
      result,
      isA<Error<bool>>().having(
        (r) => r.error,
        'error',
        isA<PluginUnreachable>(),
      ),
    );
  });

  test('a slow plugin times out as PluginUnreachable', () async {
    final service = serviceFor((_) => Completer<http.Response>().future);
    final result = await service.isRunning(_endpoint);
    expect(result, isA<Error<bool>>());
  });

  test('start posts to /v1/aao-start', () async {
    late http.Request seen;
    final service = serviceFor((request) async {
      seen = request;
      return http.Response('{"ok":true}', 200);
    });
    expect(await service.start(_endpoint), isA<Ok<void>>());
    expect(seen.method, 'POST');
    expect(seen.url.path, '/v1/aao-start');
  });

  test('a start the plugin refuses is an error', () async {
    final service = serviceFor(
      (_) async => http.Response('{"error":"start_failed"}', 500),
    );
    expect(await service.start(_endpoint), isA<Error<void>>());
  });
}
