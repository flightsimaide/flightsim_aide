import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../../utils/app_exception.dart';
import '../../../utils/result.dart';
import 'model/plugin_endpoint.dart';

/// The Microsoft Flight Simulator companion's AAO requests
/// (`plugin/PROTOCOL.md` section 12). Every method returns a [Result]; nothing
/// throws. A plugin without them (X-Plane) answers 404, which is a
/// [ProtocolError].
abstract class AaoService {
  /// `GET /v1/aao`: whether Axis and Ohs is running on the simulator's PC.
  Future<Result<bool>> isRunning(PluginEndpoint endpoint);

  /// `POST /v1/aao-start`: the companion runs its start script. Windows asks
  /// for the administrator permission on the simulator's PC; a [Result] of Ok
  /// only says the script was run, not that AAO is up.
  Future<Result<void>> start(PluginEndpoint endpoint);
}

/// [AaoService] over `package:http`.
class HttpAaoService implements AaoService {
  /// Creates the service. [client] is injected so tests can stub it.
  HttpAaoService({
    required this.client,
    this.timeout = const Duration(seconds: 3),
  });

  /// The HTTP client; injected so tests can stub it.
  final http.Client client;

  /// How long one request may take before it counts as unreachable.
  final Duration timeout;

  @override
  Future<Result<bool>> isRunning(PluginEndpoint endpoint) async {
    final response = await _send(
      () => client.get(endpoint.baseUri.replace(path: '/v1/aao')),
    );
    return switch (response) {
      Error(:final error) => Error(error),
      Ok(:final value) =>
        value.statusCode != 200
            ? Error(ProtocolError('HTTP ${value.statusCode}'))
            : _running(value.body),
    };
  }

  @override
  Future<Result<void>> start(PluginEndpoint endpoint) async {
    final response = await _send(
      () => client.post(endpoint.baseUri.replace(path: '/v1/aao-start')),
    );
    return switch (response) {
      Error(:final error) => Error(error),
      Ok(:final value) =>
        value.statusCode == 200
            ? const Ok(null)
            : Error(ProtocolError('HTTP ${value.statusCode}')),
    };
  }

  static Result<bool> _running(String body) {
    if (body.contains('"running":true')) return const Ok(true);
    if (body.contains('"running":false')) return const Ok(false);
    return Error(ProtocolError('"running" is missing'));
  }

  Future<Result<http.Response>> _send(
    Future<http.Response> Function() request,
  ) async {
    try {
      return Ok(await request().timeout(timeout));
    } on TimeoutException {
      return Error(PluginUnreachable());
    } on SocketException {
      return Error(PluginUnreachable());
    } on http.ClientException {
      return Error(PluginUnreachable());
    } on HttpException {
      return Error(PluginUnreachable());
    }
  }
}
