import 'package:flightsim_aide/data/services/flight_sim/companion_plugin_service.dart';
import 'package:flightsim_aide/data/services/flight_sim/flight_sim_connection_service.dart';
import 'package:flightsim_aide/data/services/flight_sim/model/plugin_endpoint.dart';
import 'package:flightsim_aide/data/services/flight_sim/model/raw_pairing.dart';
import 'package:flightsim_aide/data/services/flight_sim/model/sim_endpoint.dart';
import 'package:flightsim_aide/data/services/flight_sim/plugin_state.dart';
import 'package:flightsim_aide/data/services/local/device_identity_service.dart';
import 'package:flightsim_aide/domain/models/flight_sim/connection_event.dart';
import 'package:flightsim_aide/domain/models/flight_sim/pairing_phase.dart';
import 'package:flightsim_aide/utils/app_exception.dart';
import 'package:flightsim_aide/utils/result.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../../../../testing/fakes/plugin/fake_companion_plugin_server.dart';
import '../../../../testing/fakes/services/fake_device_identity_service.dart';
import '../../../../testing/fakes/services/fake_pairing_token_service.dart';
import '../../../../testing/fakes/services/manual_clock.dart';

// Approving devices (D-118, PROTOCOL.md section 14): the app against the fake
// plugin.

const _sim = SimEndpoint(host: '127.0.0.1', name: 'TESTSIM');

Future<void> waitFor(
  bool Function() condition, {
  String what = 'condition',
  ManualClock? clock,
  Duration timeout = const Duration(seconds: 5),
}) async {
  final end = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(end)) fail('timed out waiting for $what');
    // The app asks again every 2 seconds on this clock.
    clock?.advance(const Duration(seconds: 2));
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late FakeCompanionPluginServer server;
  late HttpCompanionPluginService companion;
  late FakePairingTokenService tokens;
  late FakeDeviceIdentityService identity;
  late ManualClock clock;
  late FlightSimConnectionService service;

  setUp(() async {
    server = await FakeCompanionPluginServer.start()
      ..pairingSupported = true
      ..stream.writes = false;
    companion = HttpCompanionPluginService(client: http.Client());
    tokens = FakePairingTokenService();
    identity = FakeDeviceIdentityService();
    clock = ManualClock();
    service = FlightSimConnectionService(
      companion: companion,
      clock: clock,
      ports: [server.port],
      probeTimeout: const Duration(seconds: 3),
      tokens: tokens,
      identity: identity,
    );
  });

  tearDown(() async {
    await service.dispose();
    companion.dispose();
    await server.close();
  });

  Future<String> waitingRequest() async {
    await service.connect(_sim);
    await waitFor(
      () => server.pendingRequests.isNotEmpty,
      what: 'the request in the plugin',
    );
    return server.pendingRequests.keys.single;
  }

  test('an unknown device asks by its model and system and waits', () async {
    await waitingRequest();
    final request = server.pendingRequests.values.single;
    expect(request.name, 'Test tablet');
    expect(request.details, 'Test OS 1');
    expect(request.address, isNotEmpty);
    final state = service.pluginState as PluginStatePairingNeeded;
    expect(state.installId, server.installId);
    expect(state.phase, PairingPhase.waiting);
    expect(service.isStreamConnected, isFalse);
    expect(server.requests['/v1/stream'], isNull);
    expect(
      service.connectionEvents.map((e) => e.kind),
      contains(ConnectionEventKind.pairingNeeded),
    );
  });

  test(
    'read only: the token is kept and the stream opens without writes',
    () async {
      final id = await waitingRequest();
      server.approve(id);
      await waitFor(
        () => service.isStreamConnected,
        what: 'the stream',
        clock: clock,
      );
      expect(tokens.tokens[server.installId], isNotNull);
      expect(service.pluginState, isA<PluginStateReady>());
      expect(service.pluginEndpoint?.token, tokens.tokens[server.installId]);
      expect(service.writesAllowed, isFalse);
    },
  );

  test('read and modify: the app learns it may write', () async {
    final id = await waitingRequest();
    server.approve(id, canWrite: true);
    await waitFor(
      () => service.isStreamConnected,
      what: 'the stream',
      clock: clock,
    );
    expect(service.writesAllowed, isTrue);
  });

  test('denied: the state says so and the button can ask again', () async {
    final id = await waitingRequest();
    server.deny(id);
    await waitFor(
      () =>
          (service.pluginState as PluginStatePairingNeeded).phase ==
          PairingPhase.denied,
      what: 'denied',
      clock: clock,
    );
    expect(tokens.tokens, isEmpty);
    expect(service.isStreamConnected, isFalse);
  });

  test(
    'a request that lapses is expired, and Ask again sends a new one',
    () async {
      final id = await waitingRequest();
      server.expire(id);
      await waitFor(
        () =>
            (service.pluginState as PluginStatePairingNeeded).phase ==
            PairingPhase.expired,
        what: 'expired',
        clock: clock,
      );
      expect(await service.pair(), isA<Ok<void>>());
      expect(
        (service.pluginState as PluginStatePairingNeeded).phase,
        PairingPhase.waiting,
      );
      await waitFor(
        () => server.pendingRequests.isNotEmpty,
        what: 'the new request',
      );
      expect(server.pendingRequests.keys.single, isNot(id));
    },
  );

  test(
    'the attempt restarts after the approval: the device collects it',
    () async {
      final id = await waitingRequest();
      server.approve(id);
      // Something restarts the connection before the app polls.
      await service.connect(_sim);
      await waitFor(
        () => service.isStreamConnected,
        what: 'the stream',
        clock: clock,
      );
      expect(server.pendingRequests, isEmpty);
      expect(tokens.tokens[server.installId], isNotNull);
    },
  );

  test('a token kept from an earlier approval connects at once', () async {
    final id = await waitingRequest();
    server.approve(id);
    await waitFor(
      () => service.isStreamConnected,
      what: 'the stream',
      clock: clock,
    );
    await service.disconnect();
    await service.connect(_sim);
    await waitFor(() => service.isStreamConnected, what: 'the stream again');
    expect(service.pluginState, isA<PluginStateReady>());
    expect(server.pendingRequests, isEmpty);
  });

  test(
    'the user forgot the device: the token goes and it asks again',
    () async {
      final id = await waitingRequest();
      server.approve(id);
      await waitFor(
        () => service.isStreamConnected,
        what: 'the stream',
        clock: clock,
      );
      await service.disconnect();
      server.forgetPaired();
      await service.connect(_sim);
      await waitFor(
        () => server.pendingRequests.isNotEmpty,
        what: 'a new request',
      );
      expect(tokens.tokens, isEmpty);
      expect(service.pluginState, isA<PluginStatePairingNeeded>());
    },
  );

  test(
    'forgotten while connected: the stream closes and it asks again',
    () async {
      final id = await waitingRequest();
      server.approve(id);
      await waitFor(
        () => service.isStreamConnected,
        what: 'the stream',
        clock: clock,
      );
      server.forgetPaired();
      await server.dropStreamConnections();
      await waitFor(
        () => server.pendingRequests.isNotEmpty,
        what: 'a new request',
        clock: clock,
      );
      expect(tokens.tokens, isEmpty);
      expect(service.pluginState, isA<PluginStatePairingNeeded>());
    },
  );

  test('a plugin that does not ask for approval connects as before', () async {
    server.pairingSupported = false;
    await service.connect(_sim);
    await waitFor(() => service.isStreamConnected, what: 'the stream');
    expect(service.pluginState, isA<PluginStateReady>());
  });

  group('over http', () {
    PluginEndpoint endpoint([String? token]) =>
        PluginEndpoint(host: '127.0.0.1', port: server.port, token: token);

    test('a request without a token is PairingRequired', () async {
      final result = await companion.getAircraft(endpoint());
      expect((result as Error).error, isA<PairingRequired>());
      expect(
        ((await companion.getChecklist(endpoint())) as Error).error,
        isA<PairingRequired>(),
      );
      expect(
        ((await companion.checkAccess(endpoint())) as Error).error,
        isA<PairingRequired>(),
      );
    });

    test('ask, poll, approved once, and the token works', () async {
      final asked = await companion.askToPair(
        '127.0.0.1',
        server.port,
        name: 'Tab',
        details: 'Android 11',
      );
      final pending = (asked as Ok).value as RawPairPending;
      expect(pending.requestId, hasLength(16));
      // The same device asking again gets the same request.
      final again = await companion.askToPair(
        '127.0.0.1',
        server.port,
        name: 'Tab',
        details: 'Android 11',
      );
      expect(
        ((again as Ok).value as RawPairPending).requestId,
        pending.requestId,
      );
      expect(
        (await companion.pollPairing(
          '127.0.0.1',
          server.port,
          pending.requestId,
        )).valueOrNull,
        isA<RawPairPending>(),
      );
      server.approve(pending.requestId, canWrite: true);
      final done = (await companion.pollPairing(
        '127.0.0.1',
        server.port,
        pending.requestId,
      )).valueOrNull;
      expect(done, isA<RawPairApproved>());
      final approved = done! as RawPairApproved;
      expect(approved.token, hasLength(32));
      expect(approved.canWrite, isTrue);
      expect(approved.name, 'Tab');
      expect(
        await companion.getAircraft(endpoint(approved.token)),
        isA<Ok<Object?>>(),
      );
      expect(
        await companion.checkAccess(endpoint(approved.token)),
        isA<Ok<Object?>>(),
      );
      expect(
        ((await companion.getAircraft(endpoint('0' * 32))) as Error).error,
        isA<PairingRequired>(),
      );
      // The token is handed over once.
      expect(
        (await companion.pollPairing(
          '127.0.0.1',
          server.port,
          pending.requestId,
        )).valueOrNull,
        isA<RawPairExpired>(),
      );
    });

    test('a denied device is told so', () async {
      final asked = await companion.askToPair(
        '127.0.0.1',
        server.port,
        name: 'Tab',
        details: '',
      );
      server.deny(((asked as Ok).value as RawPairPending).requestId);
      final again = await companion.askToPair(
        '127.0.0.1',
        server.port,
        name: 'Tab',
        details: '',
      );
      expect(again.valueOrNull, isA<RawPairDenied>());
    });

    test('the hello is open and says whether this token is approved', () async {
      var hello =
          (await companion.getHello('127.0.0.1', server.port) as Ok).value;
      expect(hello.installId, server.installId);
      expect(hello.needsApproval, isTrue);
      expect(hello.paired, isFalse);
      expect(hello.canWrite, isNull);
      server.pairedTokens['a' * 32] = false;
      hello = (await companion.getHello(
        '127.0.0.1',
        server.port,
        token: 'a' * 32,
      ) as Ok).value;
      expect(hello.paired, isTrue);
      expect(hello.canWrite, isFalse);
      server.setCanWrite('a' * 32, true);
      hello = (await companion.getHello(
        '127.0.0.1',
        server.port,
        token: 'a' * 32,
      ) as Ok).value;
      expect(hello.canWrite, isTrue);
    });

    test(
      'a plugin that does not ask for approval says nothing about it',
      () async {
        server.pairingSupported = false;
        final hello =
            (await companion.getHello('127.0.0.1', server.port) as Ok).value;
        expect(hello.installId, isNull);
        expect(hello.paired, isNull);
        expect(hello.needsApproval, isFalse);
      },
    );
  });

  group('the device identity', () {
    test('a maker and model read as people say them', () {
      expect(
        PlatformDeviceIdentityService.androidName('samsung', 'SM-T380'),
        'Samsung SM-T380',
      );
      expect(
        PlatformDeviceIdentityService.androidName('Google', 'Pixel 8'),
        'Google Pixel 8',
      );
      expect(
        PlatformDeviceIdentityService.androidName('Samsung', 'samsung SM-T380'),
        'Samsung SM-T380',
      );
      expect(PlatformDeviceIdentityService.androidName('', 'Tab'), 'Tab');
    });

    test('an Apple device the package does not know is named by its type', () {
      String name(String modelName) =>
          PlatformDeviceIdentityService.iosName(modelName, 'iPad');

      expect(name('iPad Pro 11-Inch (M4)'), 'iPad Pro 11-Inch (M4)');
      expect(name('Unknown device'), 'iPad');
      expect(name(''), 'iPad');
    });
  });
}
