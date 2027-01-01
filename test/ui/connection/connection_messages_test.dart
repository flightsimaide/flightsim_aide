import 'package:flightsim_aide/domain/models/aircraft/aircraft_identity.dart';
import 'package:flightsim_aide/domain/models/flight_sim/connection_event.dart';
import 'package:flightsim_aide/domain/models/flight_sim/discovered_sim.dart';
import 'package:flightsim_aide/domain/models/flight_sim/simulator.dart';
import 'package:flightsim_aide/ui/connection/cubit/connection_state.dart';
import 'package:flightsim_aide/ui/connection/widgets/checklist_sections.dart';
import 'package:flightsim_aide/ui/connection/widgets/connection_messages.dart';
import 'package:flutter_test/flutter_test.dart';

// AC-9: plugin not detected text
// AC-14: no checklist for this aircraft text
// AC-27: no network and not responding texts

const _cessna = AircraftIdentity(
  icao: 'C172',
  description: 'Cessna 172',
  aircraftPath: 'a.acf',
  checklistPath: 'clist.txt',
);
const _bare = AircraftIdentity(
  icao: 'PA28',
  description: 'Piper Archer',
  aircraftPath: 'b.acf',
);

void main() {
  test('the aircraft line names the simulator of the computer', () {
    const msfs = DiscoveredSim(
      host: '10.0.0.5',
      name: 'PC',
      simulator: Simulator.msfs,
    );
    expect(aircraftLine(_cessna), 'X-Plane Cessna 172');
    expect(
      aircraftLine(_cessna, msfs),
      'Microsoft Flight Simulator Cessna 172',
    );
  });

  test('no network text is shown for LinkNoNetwork', () {
    final m = messageFor(const LinkNoNetwork());
    expect(m.headline, 'Network is off');
  });

  test('sim not responding shows the last seen time', () {
    final m = messageFor(
      LinkSimUnreachable(lastSeen: DateTime(2026, 10, 25, 14, 32)),
    );
    expect(
      m.headline,
      'X-Plane is not responding. Last seen 14:32. Retrying...',
    );
  });

  test('the messages name the simulator of the computer', () {
    const msfs = DiscoveredSim(
      host: '10.0.0.7',
      name: 'FLIGHT-PC',
      simulator: Simulator.msfs,
    );
    expect(
      messageFor(const LinkSimUnreachable(computer: msfs)).headline,
      'Microsoft Flight Simulator is not responding. Retrying...',
    );
    expect(
      messageFor(const LinkNoChecklist(_cessna, computer: msfs)).headline,
      'Connected to Microsoft Flight Simulator on FLIGHT-PC',
    );
    expect(
      messageFor(const LinkConnecting(hint: true, computer: msfs)).note,
      contains('flightsim_aide_msfs.exe'),
    );
    expect(
      messageFor(const LinkConnecting(hint: true)).note,
      contains('Plugin Admin'),
    );
  });

  test('sim not responding without a last seen time has no time', () {
    expect(
      messageFor(const LinkSimUnreachable()).headline,
      'X-Plane is not responding. Retrying...',
    );
  });

  test('an unanswered typed address is the waiting panel with a red box', () {
    final m = messageFor(const LinkSimUnreachable(manualAddress: '10.0.0.7'));
    expect(m.headline, waitingHeadline);
    expect(m.spinning, isTrue);
    expect(m.warning, 'Using Manual IP address 10.0.0.7');
    expect(m.detail, isEmpty);
    expect(m.offersManualIp, isTrue);
    expect(m.offersCancel, isTrue);
    expect(m.cancelLabel, 'Rediscover IP address');
    expect([m.offersRetry, m.offersDetails], everyElement(isFalse));
  });

  test('last seen time is zero padded', () {
    final m = messageFor(
      LinkSimUnreachable(lastSeen: DateTime(2026, 1, 1, 7, 5)),
    );
    expect(m.headline, contains('07:05'));
  });

  test('searching says waiting, with the no-activity text, at any time', () {
    for (final state in [const LinkSearching()]) {
      final m = messageFor(state);
      expect(m.headline, 'Waiting for connection');
      expect(
        m.detail,
        'FlightSim Aide requires a network connection to X-Plane or Microsoft '
        'Flight Simulator. '
        'Press Details for more information.',
      );
    }
  });

  test('the rest of the no-activity text is for the Details page', () {
    expect(
      noActivityDetails,
      'To connect, install the FlightSim Aide plugin for X-Plane or the '
      'FlightSim Aide companion for Microsoft Flight Simulator (run '
      'FlightSimAide-MSFS-Setup.exe), then run the simulator. FlightSim Aide '
      'will automatically connect to it.\n\n'
      'If it keeps waiting with X-Plane, X-Plane may not be announcing itself '
      'on the network. This happens on a PC where Windows has reserved the UDP '
      'port that X-Plane uses for its announcement (49707), for example with '
      'Hyper-V or WSL installed. Open the simulator\'s Log.txt and look for '
      '"Failed to init multicast *BEACON* socket".\n\n'
      'With Microsoft Flight Simulator the companion starts about 90 seconds '
      'after the simulator opens and announces itself on UDP port 18094. Check '
      'that flightsim_aide_msfs.exe is running in Task Manager and that '
      'Windows Firewall allows it on private networks.\n\n'
      'Use Enter IP address and type the PC\'s address to connect without the '
      'announcement.',
    );
  });

  test('searching offers Enter IP address and Details, not Retry', () {
    for (final state in [const LinkSearching()]) {
      final m = messageFor(state);
      expect(m.offersRetry, isFalse, reason: '$state');
      expect(m.offersManualIp, isTrue, reason: '$state');
      expect(m.offersDetails, isTrue, reason: '$state');
      expect(m.headline, waitingHeadline);
      expect(m.spinning, isTrue);
    }
  });

  test(
    'no network has no buttons: it clears itself when the network returns',
    () {
      final m = messageFor(const LinkNoNetwork());
      expect([
        m.offersRetry,
        m.offersManualIp,
        m.offersDetails,
        m.offersCancel,
        m.offersReload,
      ], everyElement(isFalse));
      expect(
        m.detail,
        'FlightSim Aide requires an ethernet or wifi connection to operate. '
        'Please turn on your device network.',
      );
    },
  );

  test('local network denied offers all three buttons', () {
    final m = messageFor(const LinkLocalNetworkDenied());
    expect([
      m.offersRetry,
      m.offersManualIp,
      m.offersDetails,
    ], everyElement(isTrue));
  });

  test('a plugin that is too old is found, so no Enter IP address', () {
    final m = messageFor(const LinkVersionMismatch(found: 2, required: 1));
    expect(m.offersRetry, isTrue);
    expect(m.offersDetails, isTrue);
    expect(m.offersManualIp, isFalse);
  });

  test('X-Plane is not responding shows the waiting hourglass', () {
    expect(messageFor(const LinkSimUnreachable()).spinning, isTrue);
    expect(
      messageFor(const LinkSimUnreachable(manualAddress: '10.0.0.7')).spinning,
      isTrue,
    );
  });

  test('X-Plane is not responding offers Retry, Enter IP and Details', () {
    final m = messageFor(const LinkSimUnreachable());
    expect(m.offersRetry, isTrue);
    expect(m.offersManualIp, isTrue);
    expect(m.offersDetails, isTrue);
  });

  group('the connection log text', () {
    test('says so when nothing was recorded', () {
      expect(
        connectionLogText(const []),
        contains('Nothing has been recorded'),
      );
    });

    test('has one entry per event with the time, the kind and the facts', () {
      final text = connectionLogText([
        ConnectionEvent(
          at: DateTime(2026, 12, 30, 7, 5, 9),
          kind: ConnectionEventKind.streamStale,
          detail:
              'no frame for 3.1 s; open 72.0 s, 410 frames, longest gap 1.0 s.',
        ),
        ConnectionEvent(
          at: DateTime(2026, 12, 30, 7, 6, 1),
          kind: ConnectionEventKind.probeFailed,
          detail: 'no plugin answered /v1/hello within 1.0 s',
          repeats: 3,
        ),
      ]);
      expect(text, contains('07:05:09  Stream silent'));
      expect(text, contains('no frame for 3.1 s'));
      expect(text, contains('07:06:01  Plugin did not answer x3'));
    });
  });

  test('connecting offers only Cancel', () {
    final m = messageFor(const LinkConnecting());
    expect(m.offersCancel, isTrue);
    expect([
      m.offersRetry,
      m.offersManualIp,
      m.offersDetails,
      m.offersReload,
    ], everyElement(isFalse));
  });

  test('connected states do not offer Details', () {
    expect(messageFor(const LinkConnected(_cessna)).offersDetails, isFalse);
    expect(messageFor(const LinkNoChecklist(_bare)).offersDetails, isFalse);
  });

  test('waiting for the aircraft: title, no message, Cancel only', () {
    final m = messageFor(const LinkConnecting());
    expect(m.headline, 'Waiting for aircraft to load');
    expect(m.detail, isEmpty);
    expect(m.spinning, isTrue);
    expect(m.note, isNull);
    expect(m.offersCancel, isTrue);
  });

  test('a long wait adds the red note about the Plugin Admin', () {
    final m = messageFor(const LinkConnecting(hint: true));
    expect(m.headline, 'Waiting for aircraft to load');
    expect(m.note, waitingHint);
    expect(waitingHint, contains('Show Plugin Admin'));
    expect(waitingHint, contains('FlightSim Aide'));
    expect(
      waitingHint.toLowerCase(),
      isNot(anyOf(contains('not installed'), contains('missing'))),
    );
  });

  test('local network denied says Local Network access may be off', () {
    final m = messageFor(const LinkLocalNetworkDenied());
    expect(m.headline, 'Local Network access may be off.');
    expect(m.detail, allOf(contains('Settings'), contains('progress is kept')));
    expect(m.offersRetry, isTrue);
    expect(m.offersManualIp, isTrue);
  });

  test('version message shows found and required', () {
    final m = messageFor(const LinkVersionMismatch(found: 2, required: 1));
    expect(m.headline, contains('Update the plugin'));
    expect(m.detail, allOf(contains('version 2'), contains('version 1')));
  });

  test('connected, no checklist and aircraft changed share one headline', () {
    final states = <ConnectionViewState>[
      const LinkConnected(_cessna),
      const LinkNoChecklist(_bare),
      const LinkAircraftChanged(loaded: _cessna, live: _bare),
    ];
    for (final state in states) {
      final m = messageFor(state);
      expect(m.headline, 'Connected to X-Plane', reason: '$state');
      expect(m.tone, MessageTone.good, reason: '$state');
      expect(m.offersReload, isTrue, reason: '$state');
      expect(m.offersManualIp, isFalse, reason: 'a sim is found');
    }
  });

  group('the aircraft and checklist sections', () {
    test('connected names the aircraft and the checklist file', () {
      const cessna = AircraftIdentity(
        icao: 'C172',
        description: 'Cessna 172',
        aircraftPath: 'a.acf',
        checklistPath: r'C:\Sim\Cessna_172SP_clist.txt',
      );
      final t = ChecklistSectionsText.of(const LinkConnected(cessna));
      expect(t.aircraft, 'Cessna 172 (C172)');
      expect(t.checklist, 'Cessna_172SP_clist.txt');
      expect(t.caution, isFalse);
      expect(t.note, isNull);
    });

    test('no checklist says so, as a caution', () {
      final t = ChecklistSectionsText.of(const LinkNoChecklist(_bare));
      expect(t.aircraft, 'Piper Archer (PA28)');
      expect(t.checklist, ChecklistSectionsText.noChecklistHere);
      expect(t.caution, isTrue);
    });

    test('aircraft changed keeps the open checklist, as a caution', () {
      const open = AircraftIdentity(
        icao: 'C172',
        description: 'Cessna 172',
        aircraftPath: 'a.acf',
        checklistPath: '/x/Cessna_172SP_clist.txt',
      );
      final t = ChecklistSectionsText.of(
        const LinkAircraftChanged(loaded: open, live: _bare),
      );
      expect(t.aircraft, 'Piper Archer (PA28)');
      expect(t.checklist, 'Cessna_172SP_clist.txt');
      expect(t.note, 'Still open from the Cessna 172.');
      expect(t.caution, isTrue);
    });

    test('a file name is the part after the last separator', () {
      expect(fileNameOf(r'C:\a\b_clist.txt'), 'b_clist.txt');
      expect(fileNameOf('/a/b_clist.txt'), 'b_clist.txt');
      expect(fileNameOf('b_clist.txt'), 'b_clist.txt');
    });
  });

  test('connected names the computer', () {
    final m = messageFor(
      const LinkConnected(
        _cessna,
        computer: DiscoveredSim(host: '192.168.1.10', name: 'WIN'),
      ),
    );
    expect(m.headline, 'Connected to X-Plane on WIN');
  });

  test('connected to a typed address names the address', () {
    final m = messageFor(
      const LinkConnected(_cessna, computer: DiscoveredSim(host: '10.0.0.7')),
    );
    expect(m.headline, 'Connected to X-Plane on 10.0.0.7');
  });

  test('Enter IP address is only for when no sim is found', () {
    expect(messageFor(const LinkConnected(_cessna)).offersManualIp, isFalse);
    expect(messageFor(const LinkNoChecklist(_cessna)).offersManualIp, isFalse);
  });

  test('lost-connection messages say progress is kept', () {
    expect(
      messageFor(const LinkSimUnreachable()).detail,
      contains('Your progress is kept'),
    );
  });

  test('connecting has a plain message and no reload or switch', () {
    final m = messageFor(const LinkConnecting());
    expect(m.headline, 'Waiting for aircraft to load');
    expect([m.offersReload], everyElement(isFalse));
  });

  test('failures offer retry', () {
    for (final state in [
      const LinkSimUnreachable(),
      const LinkLocalNetworkDenied(),
      const LinkVersionMismatch(found: 2, required: 1),
    ]) {
      expect(messageFor(state).offersRetry, isTrue, reason: '$state');
    }
  });
}
