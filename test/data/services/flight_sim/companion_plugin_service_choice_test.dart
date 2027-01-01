import 'dart:async';
import 'dart:convert';

import 'package:flightsim_aide/data/services/flight_sim/companion_plugin_service.dart';
import 'package:flightsim_aide/data/services/flight_sim/model/plugin_endpoint.dart';
import 'package:flightsim_aide/data/services/flight_sim/model/raw_checklist_choices.dart';
import 'package:flightsim_aide/utils/app_exception.dart';
import 'package:flightsim_aide/utils/result.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

/// Answers every request with one status and body, and keeps the request.
class _Client extends http.BaseClient {
  _Client(this.status, this.body, {this.fail});
  final int status;
  final String body;
  final Object? fail;
  http.BaseRequest? last;
  String lastBody = '';

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    last = request;
    if (request is http.Request) lastBody = request.body;
    if (fail != null) throw fail!;
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      status,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
  }
}

const _endpoint = PluginEndpoint(host: '192.168.1.5', port: 18086);

void main() {
  group('aircraft', () {
    test('choiceNeeded is read, and is false when it is missing', () async {
      const base =
          '"protocolVersion":1,"generation":2,"icao":"","description":"X",'
          '"aircraftPath":"msfs/unmatched"';
      final needed = HttpCompanionPluginService(
        client: _Client(200, '{$base,"choiceNeeded":true}'),
      );
      expect(
        (await needed.getAircraft(_endpoint)).valueOrNull?.choiceNeeded,
        isTrue,
      );
      final plain = HttpCompanionPluginService(client: _Client(200, '{$base}'));
      expect(
        (await plain.getAircraft(_endpoint)).valueOrNull?.choiceNeeded,
        isFalse,
      );
    });
  });

  group('getChecklists', () {
    test('parses the names and the title', () async {
      final client = _Client(
        200,
        '{"checklists":["alpha","beta"],"title":"Plane X"}',
      );
      final result = await HttpCompanionPluginService(client: client)
          .getChecklists(_endpoint);
      expect(
        result.valueOrNull,
        const RawChecklistChoices(
          checklists: ['alpha', 'beta'],
          title: 'Plane X',
        ),
      );
      expect(client.last?.method, 'GET');
      expect(client.last?.url.path, '/v1/checklists');
    });

    test('the checklist in use is read when the companion names it', () async {
      final result = await HttpCompanionPluginService(
        client: _Client(
          200,
          '{"checklists":["alpha","beta"],"title":"T","current":"alpha"}',
        ),
      ).getChecklists(_endpoint);
      expect(result.valueOrNull?.current, 'alpha');
    });

    test('the folder is read when the companion names it', () async {
      final result = await HttpCompanionPluginService(
        client: _Client(
          200,
          '{"checklists":["alpha"],"title":"T","folder":"C:\\\\Sim"}',
        ),
      ).getChecklists(_endpoint);
      expect(result.valueOrNull?.folder, r'C:\Sim');
    });

    test('a missing title is empty', () async {
      final result = await HttpCompanionPluginService(
        client: _Client(200, '{"checklists":[]}'),
      ).getChecklists(_endpoint);
      expect(result.valueOrNull?.title, '');
      expect(result.valueOrNull?.checklists, isEmpty);
    });

    test('names that are not texts are a ProtocolError', () async {
      final result = await HttpCompanionPluginService(
        client: _Client(200, '{"checklists":[1,2],"title":""}'),
      ).getChecklists(_endpoint);
      expect(result.errorOrNull, isA<ProtocolError>());
    });

    test('another simulator answers 404, a ProtocolError', () async {
      final result = await HttpCompanionPluginService(
        client: _Client(404, '{"error":"not_found","message":"x"}'),
      ).getChecklists(_endpoint);
      expect(result.errorOrNull, isA<ProtocolError>());
    });
  });

  group('chooseChecklist', () {
    test('posts the name as JSON', () async {
      final client = _Client(200, '{"ok":true}');
      final result = await HttpCompanionPluginService(client: client)
          .chooseChecklist(_endpoint, 'beta');
      expect(result, isA<Ok<void>>());
      expect(client.last?.method, 'POST');
      expect(client.last?.url.path, '/v1/checklist-choice');
      expect(
        client.last?.headers['Content-Type'],
        contains('application/json'),
      );
      expect(jsonDecode(client.lastBody), {'checklist': 'beta'});
    });

    test('a pick that is not remembered says so', () async {
      final client = _Client(200, '{"ok":true}');
      await HttpCompanionPluginService(client: client)
          .chooseChecklist(_endpoint, 'beta', remember: false);
      expect(jsonDecode(client.lastBody), {
        'checklist': 'beta',
        'remember': false,
      });
    });

    test('null takes a pick back', () async {
      final client = _Client(200, '{"ok":true}');
      await HttpCompanionPluginService(client: client)
          .chooseChecklist(_endpoint, null);
      expect(jsonDecode(client.lastBody), {'checklist': null});
    });

    test('a refusal names the status and the code', () async {
      final result = await HttpCompanionPluginService(
        client: _Client(404, '{"error":"unknown_checklist","message":"x"}'),
      ).chooseChecklist(_endpoint, 'zeta');
      final error = result.errorOrNull;
      expect(error, isA<ProtocolError>());
      expect((error! as ProtocolError).detail, 'HTTP 404 unknown_checklist');
    });

    test('an answer that is not JSON still gives the status', () async {
      final result = await HttpCompanionPluginService(
        client: _Client(409, 'busy'),
      ).chooseChecklist(_endpoint, 'a');
      expect((result.errorOrNull! as ProtocolError).detail, 'HTTP 409');
    });

    test('a timeout is PluginUnreachable', () async {
      final result = await HttpCompanionPluginService(
        client: _Client(200, '', fail: TimeoutException('slow')),
      ).chooseChecklist(_endpoint, 'a');
      expect(result.errorOrNull, isA<PluginUnreachable>());
    });
  });
  group('installed aircraft', () {
    test('parses the list; unknown fields stay empty', () async {
      final client = _Client(
        200,
        '{"aircraft":[{"aircraftPath":"X/Jet.acf","checklistModified":5,'
        '"checklistSize":7,"name":"Jet","categories":["airliner"]}]}',
      );
      final result = await HttpCompanionPluginService(client: client)
          .getInstalledAircraft(_endpoint);
      final jet = result.valueOrNull!.single;
      expect(jet.aircraftPath, 'X/Jet.acf');
      expect(jet.checklistModified, 5);
      expect(jet.checklistSize, 7);
      expect(jet.name, 'Jet');
      expect(jet.developer, isEmpty);
      expect(jet.categories, ['airliner']);
      expect(client.last?.url.path, '/v1/installed');
    });

    test('a plugin without the list is too old', () async {
      final service = HttpCompanionPluginService(client: _Client(404, '{}'));
      expect(
        (await service.getInstalledAircraft(_endpoint)).errorOrNull,
        isA<PluginTooOld>(),
      );
    });

    test('one file is asked for by its path', () async {
      final client = _Client(200, 'sw_checklist:A');
      final result = await HttpCompanionPluginService(client: client)
          .getInstalledChecklist(_endpoint, 'X/Jet.acf');
      expect(utf8.decode(result.valueOrNull!), 'sw_checklist:A');
      expect(client.last?.url.path, '/v1/installed-checklist');
      expect(client.lastBody, '{"aircraftPath":"X/Jet.acf"}');
    });

    test('a refusal is an error', () async {
      final service = HttpCompanionPluginService(
        client: _Client(404, '{"error":"unknown_aircraft"}'),
      );
      final result = await service.getInstalledChecklist(_endpoint, 'x');
      expect(result.errorOrNull?.message, contains('unknown_aircraft'));
    });
  });
}
