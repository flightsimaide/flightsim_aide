import '../../../utils/app_exception.dart';
import '../../../utils/result.dart';
import '../../../utils/text_decoding.dart';
import '../flight_sim/companion_plugin_service.dart';
import '../flight_sim/model/raw_aircraft_info.dart';
import '../flight_sim/plugin_session_source.dart';

/// The simulator's installed aircraft that have a checklist, loaded or not.
abstract class AircraftCatalogService {
  /// Every such aircraft.
  Future<Result<List<RawAircraftInfo>>> aircraft();

  /// The checklist text of the listed aircraft at [aircraftPath].
  Future<Result<String>> checklist(String aircraftPath);
}

/// [AircraftCatalogService] over the companion plugin that is connected.
class NetworkAircraftCatalogService implements AircraftCatalogService {
  /// Creates the service.
  NetworkAircraftCatalogService({
    required this.sessions,
    required this.companion,
  });

  /// Which plugin is connected.
  final PluginSessionSource sessions;

  /// The plugin's HTTP API.
  final CompanionPluginService companion;

  @override
  Future<Result<List<RawAircraftInfo>>> aircraft() async {
    final session = sessions.current;
    if (session == null) return Error(PluginNotDetected());
    return companion.getInstalledAircraft(session.endpoint);
  }

  @override
  Future<Result<String>> checklist(String aircraftPath) async {
    final session = sessions.current;
    if (session == null) return Error(PluginNotDetected());
    final fetched = await companion.getInstalledChecklist(
      session.endpoint,
      aircraftPath,
    );
    return switch (fetched) {
      Error(:final error) => Error(error),
      Ok(:final value) => Ok(decodeChecklistText(value)),
    };
  }
}
