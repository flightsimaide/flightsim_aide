# FlightSim Aide

Checklists and live aircraft data for flight simulators.

> **For flight simulation only.** These checklists are not approved for real aviation. Never use them for a real aircraft or for real-world navigation. It is not affiliated with any simulator or aircraft maker.

**Status: early release.** The app keeps checklists on the device and shows them with or without a simulator. With a simulator running, it finds it on the local network through a companion and can check items from live values. It works with X-Plane 12 (a plugin) and Microsoft Flight Simulator 2020 and 2024 (a companion program, tested so far only on 2024 with the Steam version). Windows is the main development platform, Android is set up, the iOS app is compiled in CI but has not been tried on a device, and the macOS build is still to be done on a Mac.

## Getting checklists

Nothing is installed until you ask for it. Use **Add checklist** on the home page:

| Source | What it does |
|---|---|
| **Get checklists** | Opens the XChecklist downloads of x-plane.org in the app (Android and iOS). You log in there yourself, and the download is taken straight into the app |
| **Install from simulator** | Lists the aircraft in X-Plane that have a checklist, to tick the ones you want. In Microsoft Flight Simulator it installs the one for the loaded aircraft |
| **Import file** | A `.txt` checklist, or a `.zip` of them, from the device |

When you connect with an aircraft whose checklist is not installed, the app asks whether to install it. It files each checklist by category, manufacturer and name, filling in what the file says and leaving the rest to you.

## Using them

- The home page shows the **selected checklist** with a Continue button, and below it the **Hangar**: your checklists by favorites, name, category or manufacturer, with a search.
- **Edit** in the Hangar shows them as folders. Press and hold to move a checklist or a manufacturer, tap a checklist to rename it, and use the bin to remove it. The contents of a checklist are not edited in the app.
- Without a simulator you tick by hand. Live values, automatic checking and the first officer need a connection.

## Microsoft Flight Simulator

The companion is a small Windows program that the simulator starts with itself. The app finds it on the network by itself, as it finds X-Plane.

1. Run `FlightSimAide-MSFS-Setup.exe`, tick your simulator and press Install. It copies the companion into the simulator's `Community` folder and adds one marked block to the simulator's `EXE.xml` (a backup of the original is kept). Remove undoes both.
2. Start the simulator. The companion starts with it, about a minute and a half after the main menu appears. If Windows Firewall asks, allow it on **private networks**.
3. Open the app on a device on the same network.

Notes:
- **Windows SmartScreen** may warn that the setup program is from an unknown publisher, because it is not signed. Choose More info, then Run anyway. The source is in this repository (`tools/platform/win/msfs_setup/` and `plugin/src/msfs/`) and you can build it yourself.
- Checklists go in the package's `checklists` folder, one file per aircraft, named `<aircraft>_clist.txt` (the PC-12 is `PC12_clist.txt`). Variable names are written as the simulator writes them, in quotes (`"L:NAME"`, `"A:NAME, bool"`); see [GRAMMAR.md](Documentation/Reference/GRAMMAR.md).
- Known limits: the main menu is not told apart from a pause (the app keeps showing the last aircraft); the Microsoft Store versions and MSFS 2020 are not tested yet.
- The companion contains Microsoft's SimConnect library. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## What is in this repository

| Folder | Contents |
|---|---|
| `lib/` | The Flutter app (layer-first: `domain/`, `data/`, `ui/`, `config/`) |
| `plugin/` | The companion X-Plane plugin and the Microsoft Flight Simulator companion (C++, CivetWeb) and the wire protocol, [PROTOCOL.md](plugin/PROTOCOL.md) |
| `Documentation/` | Architecture, plan, decisions, the checklist file grammar, test records and publishing notes |
| `test/`, `testing/` | Tests, and the shared fakes and fixtures |
| `tools/` | Scripts: the `verify.sh` gate, checks and helpers |
| `external/` | Downloads that must not be redistributed (the X-Plane SDK); see [BUILDING.md](BUILDING.md) |

Start with [Documentation/Architecture/ARCHITECTURE.md](Documentation/Architecture/ARCHITECTURE.md). To contribute, read [CONTRIBUTING.md](CONTRIBUTING.md); to report a security problem, [SECURITY.md](SECURITY.md).

## Identity

| | |
|---|---|
| Display name | FlightSim Aide |
| Dart package | `flightsim_aide` |
| Android application ID, iOS and macOS bundle ID | `com.flightsimaide.app` (permanent once published) |
| Version | `0.1.0+1` (`pubspec.yaml`) |
| Domain | `flightsimaide.com` |
| GitHub organisation | [github.com/flightsimaide](https://github.com/flightsimaide) |

## Build

```
flutter pub get
flutter analyze
flutter test
flutter run -d <device>
```

Full build instructions, including the files that go in `external/` (the X-Plane SDK) and the plugin: [BUILDING.md](BUILDING.md).

Release builds and what each store needs: [Documentation/PUBLISHING.md](Documentation/PUBLISHING.md). How the project got its name and what has been done towards the first release: [Documentation/RELEASE_HISTORY.md](Documentation/RELEASE_HISTORY.md).

## Icon

The icon is the "Flight Director" mark (navy `#0E2338`, magenta `#E845B8`, white `#F4F8FB`). Sources are in `assets/branding/svg/`; the PNGs next to them are rendered from those SVGs. To change the icon, replace `assets/branding/icon.png` (1024 x 1024, no transparency) and `assets/branding/icon_foreground.png` (1024 x 1024, transparent, mark inside the central 60 percent), then run:

```
dart run flutter_launcher_icons
```

## Licence

MIT, copyright (c) 2026 Ed Swafford, for the code and for the documentation and checklists too: see [LICENSE](LICENSE). Third-party notices, including the acknowledgement of XChecklist (whose checklist format this app reads), are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
