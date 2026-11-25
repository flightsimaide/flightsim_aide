import '../../../utils/app_exception.dart';
import '../../../utils/result.dart';
import '../../services/flight_sim/aao_service.dart';
import '../../services/flight_sim/model/plugin_endpoint.dart';
import '../../services/flight_sim/plugin_session_source.dart';

/// Axis and Ohs (AAO) on the simulator's PC, which the Stream Deck keys need
/// (Microsoft Flight Simulator only). Repositories never throw; a failure is
/// an [Error] with an [AppException].
abstract class AaoRepository {
  /// Whether AAO is running. An [Error] when the simulator cannot say (not
  /// connected, not reachable, or not a Microsoft Flight Simulator).
  Future<Result<bool>> isRunning();

  /// Asks the simulator's PC to start AAO. Windows shows its administrator
  /// question there.
  Future<Result<void>> start();
}

/// [AaoRepository] over the companion's HTTP API, at the address the session
/// source knows.
class AaoRepositoryRemote implements AaoRepository {
  /// Creates the repository.
  AaoRepositoryRemote({required this.sessions, required this.service});

  /// Where the plugin answers.
  final PluginSessionSource sessions;

  /// The companion's AAO requests.
  final AaoService service;

  PluginEndpoint? get _endpoint {
    final session = sessions.current;
    return session == null
        ? null
        : PluginEndpoint(host: session.host, port: session.port);
  }

  @override
  Future<Result<bool>> isRunning() async {
    final endpoint = _endpoint;
    if (endpoint == null) return Error(PluginNotDetected());
    return service.isRunning(endpoint);
  }

  @override
  Future<Result<void>> start() async {
    final endpoint = _endpoint;
    if (endpoint == null) return Error(PluginNotDetected());
    return service.start(endpoint);
  }
}
