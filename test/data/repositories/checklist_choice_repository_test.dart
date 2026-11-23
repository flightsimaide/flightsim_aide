import 'dart:async';

import 'package:flightsim_aide/data/repositories/checklist/checklist_choice_repository.dart';
import 'package:flightsim_aide/data/services/flight_sim/companion_plugin_service.dart';
import 'package:flightsim_aide/data/services/flight_sim/model/plugin_endpoint.dart';
import 'package:flightsim_aide/data/services/flight_sim/model/plugin_session.dart';
import 'package:flightsim_aide/data/services/flight_sim/model/raw_aircraft_info.dart';
import 'package:flightsim_aide/data/services/flight_sim/model/raw_checklist_choices.dart';
import 'package:flightsim_aide/data/services/flight_sim/plugin_session_source.dart';
import 'package:flightsim_aide/domain/models/aircraft/checklist_choices.dart';
import 'package:flightsim_aide/utils/app_exception.dart';
import 'package:flightsim_aide/utils/result.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Companion extends Mock implements CompanionPluginService {}

class _Sessions implements PluginSessionSource {
  _Sessions(this.current);
  @override
  PluginSession? current;
  int reloads = 0;
  Result<PluginSession> reloadResult = Error<PluginSession>(
    PluginUnreachable(),
  );

  @override
  Stream<PluginSession?> get changes => const Stream.empty();

  @override
  Future<Result<PluginSession>> reload() async {
    reloads++;
    return reloadResult;
  }
}

const _aircraft = RawAircraftInfo(
  protocolVersion: 1,
  generation: 3,
  icao: '',
  description: 'Plane X',
  aircraftPath: 'msfs/unmatched',
  choiceNeeded: true,
);
const _session = PluginSession(
  host: '192.168.1.5',
  port: 18086,
  aircraft: _aircraft,
);

void main() {
  late _Companion companion;
  late _Sessions sessions;
  late ChecklistChoiceRepositoryRemote repository;

  setUpAll(() {
    registerFallbackValue(const PluginEndpoint(host: 'h', port: 1));
  });

  setUp(() {
    companion = _Companion();
    sessions = _Sessions(_session);
    sessions.reloadResult = const Ok(_session);
    repository = ChecklistChoiceRepositoryRemote(
      sessions: sessions,
      companion: companion,
    );
  });

  test('choices asks the plugin the session points at', () async {
    when(() => companion.getChecklists(any())).thenAnswer(
      (_) async => const Ok(
        RawChecklistChoices(checklists: ['a', 'b'], title: 'Plane X'),
      ),
    );
    final result = await repository.choices();
    expect(
      result.valueOrNull,
      const ChecklistChoices(names: ['a', 'b'], title: 'Plane X'),
    );
    final endpoint =
        verify(() => companion.getChecklists(captureAny())).captured.single
            as PluginEndpoint;
    expect(endpoint.host, '192.168.1.5');
    expect(endpoint.port, 18086);
  });

  test('without a session there is nobody to ask', () async {
    sessions.current = null;
    expect((await repository.choices()).errorOrNull, isA<PluginNotDetected>());
    expect(
      (await repository.choose('a')).errorOrNull,
      isA<PluginNotDetected>(),
    );
    verifyNever(() => companion.getChecklists(any()));
  });

  test('a failed list is passed on', () async {
    when(() => companion.getChecklists(any()))
        .thenAnswer((_) async => Error(PluginUnreachable()));
    expect((await repository.choices()).errorOrNull, isA<PluginUnreachable>());
  });

  test('a pick is saved and the aircraft fetched again', () async {
    when(() => companion.chooseChecklist(any(), any()))
        .thenAnswer((_) async => const Ok(null));
    expect(await repository.choose('beta'), isA<Ok<void>>());
    verify(() => companion.chooseChecklist(any(), 'beta')).called(1);
    expect(sessions.reloads, 1);
  });

  test('taking a pick back sends null', () async {
    when(() => companion.chooseChecklist(any(), any()))
        .thenAnswer((_) async => const Ok(null));
    await repository.choose(null);
    verify(() => companion.chooseChecklist(any(), null)).called(1);
  });

  test('a refused pick does not reload', () async {
    when(() => companion.chooseChecklist(any(), any())).thenAnswer(
      (_) async => Error(ProtocolError('HTTP 404 unknown_checklist')),
    );
    expect((await repository.choose('zeta')).errorOrNull, isA<ProtocolError>());
    expect(sessions.reloads, 0);
  });

  test('a failed reload after a saved pick is reported', () async {
    when(() => companion.chooseChecklist(any(), any()))
        .thenAnswer((_) async => const Ok(null));
    sessions.reloadResult = Error(PluginUnreachable());
    expect(
      (await repository.choose('a')).errorOrNull,
      isA<PluginUnreachable>(),
    );
  });
}
