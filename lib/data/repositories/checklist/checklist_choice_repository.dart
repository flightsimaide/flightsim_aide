import '../../../domain/models/aircraft/checklist_choices.dart';
import '../../../utils/app_exception.dart';
import '../../../utils/result.dart';
import '../../services/flight_sim/companion_plugin_service.dart';
import '../../services/flight_sim/model/plugin_endpoint.dart';
import '../../services/flight_sim/plugin_session_source.dart';

/// Which checklist belongs to the loaded aircraft, when the simulator's
/// companion could not tell (Microsoft Flight Simulator, D-90): the list of
/// checklists to pick from and the pick itself. Repositories never throw; a
/// failure is an [Error] with an [AppException].
abstract class ChecklistChoiceRepository {
  /// The checklists the person can pick from, and the loaded aircraft's title.
  Future<Result<ChecklistChoices>> choices();

  /// Saves the pick: the loaded aircraft's title now uses [name]. A null
  /// [name] takes an earlier pick back. Afterwards the aircraft is fetched
  /// again, so the new checklist (or the same question) shows up at once.
  Future<Result<void>> choose(String? name);
}

/// [ChecklistChoiceRepository] over the companion's HTTP API, at the address
/// the session source knows.
class ChecklistChoiceRepositoryRemote implements ChecklistChoiceRepository {
  /// Creates the repository.
  ChecklistChoiceRepositoryRemote({
    required this.sessions,
    required this.companion,
  });

  /// Where the plugin answers.
  final PluginSessionSource sessions;

  /// The plugin's HTTP API.
  final CompanionPluginService companion;

  PluginEndpoint? get _endpoint {
    final session = sessions.current;
    return session == null
        ? null
        : PluginEndpoint(host: session.host, port: session.port);
  }

  @override
  Future<Result<ChecklistChoices>> choices() async {
    final endpoint = _endpoint;
    if (endpoint == null) return Error(PluginNotDetected());
    final result = await companion.getChecklists(endpoint);
    return switch (result) {
      Error(:final error) => Error(error),
      Ok(:final value) => Ok(
        ChecklistChoices(
          names: value.checklists,
          title: value.title,
          folder: value.folder,
        ),
      ),
    };
  }

  @override
  Future<Result<void>> choose(String? name) async {
    final endpoint = _endpoint;
    if (endpoint == null) return Error(PluginNotDetected());
    final result = await companion.chooseChecklist(endpoint, name);
    if (result is Error<void>) return result;
    final reloaded = await sessions.reload();
    return switch (reloaded) {
      Error(:final error) => Error(error),
      Ok() => const Ok(null),
    };
  }
}
