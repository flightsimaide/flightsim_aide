import 'package:flightsim_aide/data/repositories/flight_sim/aao_repository.dart';
import 'package:flightsim_aide/data/services/flight_sim/aao_service.dart';
import 'package:flightsim_aide/data/services/flight_sim/model/plugin_endpoint.dart';
import 'package:flightsim_aide/data/services/flight_sim/model/plugin_session.dart';
import 'package:flightsim_aide/data/services/flight_sim/model/raw_aircraft_info.dart';
import 'package:flightsim_aide/data/services/flight_sim/plugin_session_source.dart';
import 'package:flightsim_aide/utils/app_exception.dart';
import 'package:flightsim_aide/utils/result.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Service extends Mock implements AaoService {}

class _Sessions implements PluginSessionSource {
  _Sessions(this.current);
  @override
  PluginSession? current;

  @override
  Stream<PluginSession?> get changes => const Stream.empty();

  @override
  Future<Result<PluginSession>> reload() async => Error(PluginUnreachable());
}

const _session = PluginSession(
  host: '192.168.1.5',
  port: 18086,
  aircraft: RawAircraftInfo(
    protocolVersion: 1,
    generation: 1,
    icao: '',
    description: 'Plane X',
    aircraftPath: 'msfs/x',
  ),
);
const _endpoint = PluginEndpoint(host: '192.168.1.5', port: 18086);

void main() {
  setUpAll(() => registerFallbackValue(_endpoint));

  test('asks the plugin at the session address', () async {
    final service = _Service();
    when(() => service.isRunning(_endpoint))
        .thenAnswer((_) async => const Ok(false));
    when(() => service.start(_endpoint))
        .thenAnswer((_) async => const Ok(null));
    final repository = AaoRepositoryRemote(
      sessions: _Sessions(_session),
      service: service,
    );
    expect(await repository.isRunning(), isA<Ok<bool>>());
    expect(await repository.start(), isA<Ok<void>>());
    verify(() => service.isRunning(_endpoint)).called(1);
    verify(() => service.start(_endpoint)).called(1);
  });

  test('without a session nothing is asked', () async {
    final service = _Service();
    final repository = AaoRepositoryRemote(
      sessions: _Sessions(null),
      service: service,
    );
    expect(
      await repository.isRunning(),
      isA<Error<bool>>().having(
        (r) => r.error,
        'error',
        isA<PluginNotDetected>(),
      ),
    );
    expect(await repository.start(), isA<Error<void>>());
    verifyNever(() => service.isRunning(any()));
    verifyNever(() => service.start(any()));
  });
}
