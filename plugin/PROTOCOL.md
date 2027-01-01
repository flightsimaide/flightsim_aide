# Companion plugin protocol, version 1

This is the wire contract between the FlightSim Aide app and a simulator companion (the X-Plane plugin in this folder, or any other implementation). The Dart fake (`testing/fakes/plugin/`), the plugin core and the real plugin must all answer the shared cases in `testing/fixtures/protocol/` identically (`tools/protocol_contract.dart`). If this file and the plan disagree, this file is corrected from the fixtures and the plan follows (`Documentation/Plan/PLAN.md` section 5).

Everything is plain `http://` and `ws://` on one TCP port, on a trusted LAN. The simulator is read-only unless the user lets a device modify it in X-Plane (section 12, plugin 0.20.0). The plugin's own small file of picks is a separate write (`POST /v1/checklist-choice`, section 11): the Microsoft Flight Simulator companion's lookup file and, for X-Plane, the file that remembers which checklist file an aircraft uses. There is no TLS. From plugin 0.20.0 every device must be approved by the user in X-Plane first (section 14); the Microsoft Flight Simulator companion has no authentication.

## 1. Compatibility

- `protocolVersion` is the integer `1`. The app requires **equality**: any other value means "update the plugin" (or the app) and the app makes no further request.
- Unknown JSON fields are ignored by every reader. Required fields that are missing are a protocol error.
- Adding an optional field or a new `op` the peer may ignore does not change the version. Changing the meaning of anything below does.

## 2. Handshake: `GET /v1/hello`

The app learns the sim's IP from X-Plane's multicast beacon (or a manual entry), then probes this endpoint to find the plugin.

- **Port.** The plugin prefers `18086` and walks `18087` to `18093`. There is no OS-assigned fallback. If no port binds the plugin serves nothing and logs why. The app probes all eight ports in parallel (about 1 s timeout), takes the first valid answer from a FlightSim Aide companion (see `product`) and remembers the port. Other plugins may use the same ports, so any other answer is ignored.
- **Response** `200`, `Content-Type: application/json; charset=utf-8`, `Cache-Control: no-store`:

```json
{"protocolVersion":1,"product":"flightsim_aide","sim":{"kind":"xplane","version":"12.1.4"},"os":"windows","pluginVersion":"0.1.0","runId":"a1b2c3d4e5f60718","port":18086,"streamPath":"/v1/stream","maxSubscriptions":512}
```

| Field | Type | Required | Meaning |
|---|---|---|---|
| `protocolVersion` | integer | yes | See section 1 |
| `product` | string | no | `flightsim_aide`. Added in plugin 0.21.0. The app ignores a hello that names another product. A hello with none counts only when it carries `maxSubscriptions` (plugins 0.12.0 to 0.20.1) |
| `sim.kind` | string | no | `xplane` for the X-Plane plugin, `msfs` for the Microsoft Flight Simulator companion (section 11) |
| `sim.version` | string | no | The simulator's version, informational |
| `os` | string | no | The OS of the computer the sim runs on: `windows`, `macos` or `linux`. Added after the first release; the app shows it in the computer list and works without it |
| `pluginVersion` | string | no | The companion's own version, informational |
| `runId` | string | yes | Random text the plugin picks when X-Plane loads it (16 hex characters). It is the same for the whole X-Plane run and changes when X-Plane is restarted, so the app can tell a restart from a dropped link. A hello without it is a protocol error |
| `port` | integer | yes | The port that answered (equals the port in the request URL) |
| `streamPath` | string | yes | Path of the WebSocket stream, `/v1/stream` |
| `writes` | boolean | no | Whether this caller may `set` and `command` right now (section 12): `true` when its token has `write` access, `false` for a read-only or unpaired caller. Left out by a companion that cannot write (Microsoft Flight Simulator) and by a plugin older than 0.15.0. Before 0.20.0 it was one switch for every client |
| `installId` | string | no | 16 hex characters that name this plugin install and never change (they are kept in the plugin's pairing file). The app files its pairing token under it. Left out by a companion that does not pair (Microsoft Flight Simulator) and by a plugin older than 0.19.0 |
| `pairing` | object | no | Present with `installId`: `paired` (the request carried a token the user approved) and, when it did, `access` (`read` or `write`). Section 14. A plugin from 0.19.0 sent `required` and `open` instead; 0.20.0 always requires approval |
| `maxSubscriptions` | integer | no | How many subscriptions one stream connection may hold (section 9, "Limits"). Added in plugin 0.12.0. The app uses it to decide how many names of a checklist it can watch; a hello without it, or with a value that is not a whole number above 0, means 128 |

- **Not detected rule.** No valid answer from any port within about 2 s of the sim IP being known is "plugin not detected" (never "not installed": X-Plane still loading looks the same). The app keeps probing.

## 3. HTTP rules (all endpoints)

- Served paths: `/v1/hello`, `/v1/aircraft`, `/v1/checklist` and the WebSocket `/v1/stream`; the Microsoft Flight Simulator companion also serves `/v1/checklists` and `/v1/checklist-choice` (section 11), and the X-Plane plugin `/v1/installed` and `/v1/installed-checklist` (section 15). Query strings are ignored. No request value is a path or selects an arbitrary file; the only files the plugin opens for a client are checklists it chose itself: the current aircraft's, and those of the aircraft it listed (section 15). The one request that names a checklist (section 11) must name one the plugin listed.
- A served path accepts `GET` and `HEAD`; any other method on it gives `405` with `Allow: GET, HEAD` (`/v1/checklist-choice` accepts `POST` only and gives `405` with `Allow: POST`). Any other path gives `404`, whatever the method (this includes `//v1/aircraft`, `/v1/checklist/..%2f..` and `/`).
- `HEAD` returns the headers of the matching `GET` (including `Content-Length`) and no body.
- Errors are small JSON bodies `{"error":"<code>","message":"<text>"}` with the right status. Codes used: `not_found` (404), `method_not_allowed` (405), `upgrade_required` (400, plain `GET` on the stream path), `no_checklist` (404 on `/v1/checklist`), `too_large` (413), `limit` (503, see section 7).
- The LAN-only rule: the plugin admits only private-range and loopback source addresses (10/8, 172.16/12, 192.168/16, 169.254/16, 127/8). Others are refused at the connection.

## 4. `GET /v1/aircraft`

`200`, `application/json; charset=utf-8`, `Cache-Control: no-store`. Field order is fixed and the output is compact (no spaces), so implementations can be compared byte for byte:

```json
{"protocolVersion":1,"generation":12,"icao":"C172","description":"Cessna Skyhawk 172SP","aircraftPath":"Aircraft/Laminar Research/Cessna 172SP/Cessna_172SP.acf","checklistPath":"Aircraft/Laminar Research/Cessna 172SP/clist.txt","checklistModified":1761206400123,"checklistSize":267}
```

(267 is the byte length of `checklist_sample.txt`; it is the value in the golden file `aircraft_with_checklist.json`.)

| Field | Type | Required | Meaning |
|---|---|---|---|
| `protocolVersion` | integer | yes | Equal to the handshake's |
| `generation` | integer | yes | Incremented on every aircraft load, not on file edits; wraps at 2^31. The app compares for inequality |
| `icao` | string | no | Aircraft ICAO, may be empty |
| `description` | string | no | Human-readable aircraft name |
| `aircraftPath` | string | yes | Path of the `.acf` as the sim reports it (POSIX separators). Opaque to the app, which only hashes it |
| `checklistPath` | string | when a checklist exists | Path of the file the plugin used (`<acf name>_clist.txt` first, then `clist.txt`, next to the `.acf`) |
| `checklistModified` | integer | when a checklist exists | Last-write time, epoch **milliseconds** UTC |
| `checklistSize` | integer | when a checklist exists | Size in bytes |
| `choiceNeeded` | boolean | no | Microsoft Flight Simulator only (section 11): `true` when no checklist matched the loaded aircraft and the person can pick one. Left out otherwise |
| `name` | string | no | X-Plane only (plugin 0.23.0): the aircraft's name from its `.acf` (`acf/_name`). Left out when the file has none |
| `manufacturer` | string | no | X-Plane only (plugin 0.23.0): `acf/_manufacturer`. Left out when the file has none |
| `developer` | string | no | X-Plane only (plugin 0.24.0): who made this model of it, from `acf/_studio`, or `acf/_author` when there is no studio. Left out when the file has neither |
| `categories` | array of strings | no | X-Plane only (plugin 0.23.0): the `.acf` category flags that are set, from `airliner`, `general_aviation`, `military`, `experimental`, `ultralight`, `helicopter`, `glider`. A client ignores a value it does not know. Left out when none is set |

An aircraft without a checklist file omits `checklistPath`, `checklistModified` and `checklistSize` (golden: `aircraft_no_checklist.json`).

## 5. `GET /v1/checklist`

- `200`: body is the **raw bytes** of the file (no re-encoding, CRLF, CR-only and Latin-1 files arrive unchanged; the app decodes). Headers: `Content-Type: text/plain` (no charset), `ETag: "<mtime>-<size>"` (quotes included), `Last-Modified` (HTTP date, informational), `X-Aircraft-Generation: <n>`, `Content-Length`.
- `304` (with the `ETag`, no body) when `If-None-Match` matches the current ETag. The header may hold a comma-separated list, weak `W/"..."` values, or `*`; matching is exact string equality of the quoted value.
- `404` `no_checklist` when the aircraft has no checklist file.
- `413` `too_large` when the file is larger than 2 MB (2 097 152 bytes). Real files are tens of KB.

**Fresh file facts.** Before it answers `/v1/aircraft`, the plugin asks the sim thread to look at the checklist file now (a stat, and a re-read if the time or size changed) and waits up to 500 ms for that. So a Reload right after saving an edit sees the new `checklistModified` and `checklistSize`. If the sim thread does not get to it in time (the sim is paused or loading), the answer carries the values from the last look; the sim thread also looks every 3 s by itself, so they catch up. `/v1/hello`, `/v1/checklist` and the stream never wait for this. A plugin build with no sim thread (`core_test_server`) answers at once.

**Timestamp rule (one definition, tested on both sides).** The modification time is the file's last-write time as integer epoch milliseconds UTC, from a platform API with millisecond resolution. The ETag is `"` + mtime + `-` + size + `"`, the same two numbers as in `/v1/aircraft`. The app compares by exact equality, never ordering: an older file means a restored backup and must also refetch.

**Race rule (client side).** After a fetch, the app checks that the response's ETag equals the aircraft JSON's `checklistModified`-`checklistSize` and that `X-Aircraft-Generation` equals the JSON's `generation`. If either differs, the aircraft or file changed between the two requests: re-fetch `/v1/aircraft` and start over, at most 3 times, then report a protocol error.

## 6. Signals

A signal is a named number. Names are opaque strings. For the X-Plane plugin a name is an X-Plane dataref name (for example `sim/flightmodel/failures/onground_any`, 1 on the ground and 0 airborne). One name is reserved:

- `flightsim_aide/aircraft_generation` (integer): the same counter as `generation` in `/v1/aircraft`.

For the Microsoft Flight Simulator companion a name is one of four forms, written as the sim writes them (a checklist quotes them, `GRAMMAR.md` N6): `A:NAME[:index][, unit]` a simulation variable (unit default `number`), `L:NAME[, unit]` a local variable of the aircraft, `B:NAME` an input event, `Z:NAME[, unit]` a variable private to the aircraft's model (read like an `L:`; it holds, for example, the state of a door handle). L- and Z-variable names are case-insensitive. See section 11 for what the companion answers.

A name the companion does not know is `unknown_name`; one it knows but cannot read as a single number (a whole array, a string) is `unsupported`. An array **element** is named `name[n]` (section 9). Both are deterministic: the same name always gets the same answer.

## 7. Stream: `GET /v1/stream` (WebSocket)

A request with the WebSocket upgrade headers is upgraded; a plain `GET` gets `400` `upgrade_required`. At most **4** stream clients at once: a fifth upgrade gets `503` with `{"error":"limit",...}`. Every frame is a JSON text frame, at most 4 096 bytes, with an `op` field. Subscriptions belong to the connection; when it closes (either side) they end. Nothing survives a disconnect.

### Client to server

| Frame | Meaning |
|---|---|
| `{"op":"subscribe","id":1,"name":"sim/flightmodel/failures/onground_any","hz":2}` | `id`: integer, 0 or more, chosen by the client. `name`: 1 to 200 characters, no control characters. `hz`: integer 1 to 60. A repeated `id` replaces the old subscription. At most **512** subscriptions per connection (`maxSubscriptions` in the hello; 32 in the first version and 128 before plugin 0.14.0, see section 9) |
| `{"op":"unsubscribe","id":1}` | Ends it. An unknown `id` is ignored |
| `{"op":"ping"}` | Optional liveness probe |
| `{"op":"set","id":1,"name":"...","value":0}` | Sets a dataref. Refused unless the user switched writes on; see section 12 (plugin 0.15.0). A companion that cannot write answers `unsupported` |
| `{"op":"command","id":2,"name":"...","phase":"once"}` | Runs a simulator command (`once`, `begin` or `end`). Section 12 |

### Server to client

| Frame | Meaning |
|---|---|
| `{"op":"subscribed","id":1}` | The name resolved. Sent after the plugin's next flight-loop tick (at most about 1 s), because server threads never call the simulator |
| `{"op":"error","id":1,"code":"unknown_name"}` | `id` is present when the offending frame had a readable `id`. Codes: `unknown_name`, `unsupported`, `bad_request` (malformed frame, unknown `op`, invalid field), `limit` (the 513th subscription). An optional `message` string may be present |
| `{"op":"values","t":1761206400123,"v":{"1":1}}` | At most one frame per tick per connection, or several when the values do not fit 4 096 bytes (section 9, "Large `values` frames"), with the latest value of every subscription that is due (latest wins; a late sender sends one frame, never a burst). `t` is the sample time, epoch ms. `v` maps the subscription id (as a string) to a JSON number; integers print as integers; a non-finite value is `null`. A value is sent when it **differs from the one last sent** on this subscription, and always at the first period after `subscribed` (section 9, "Changed values only"); a period in which nothing changed sends nothing, and `hb` keeps the link alive |
| `{"op":"hb"}` | Sent about once a second when no `values` frame was sent |
| `{"op":"pong"}` | Answer to `ping` |

- **Rate.** A subscription never produces frames faster than `hz`. The first `values` frame for a subscription follows its `subscribed` frame at once.
- **Generation.** `flightsim_aide/aircraft_generation` is delivered at subscribe time and again immediately at every change, in addition to its periodic frames.
- **Staleness.** The client treats 3 s without any frame (values, `hb`, `pong`) as stale and reconnects with back-off 1 s, 2 s, 5 s (then every 5 s), re-probing the port range and re-subscribing everything. Staleness is judged by frame arrival, never by value change (a paused sim keeps sending frozen values).
- **Dead peers.** The server closes a connection that sent nothing and did not answer its ping for 15 s.

## 8. Shared test cases

`testing/fixtures/protocol/` holds the golden files and the case lists. A server under test is started in a **scenario** that fixes its state:

| Scenario | State |
|---|---|
| `default` | Aircraft `C172`, generation 12, checklist `checklist_sample.txt`, mtime 1761206400123, signals from `stream_values.json` |
| `no_checklist` | The same aircraft without a checklist file (golden `aircraft_no_checklist.json`) |
| `oversize` | A checklist of 3 MB |

- `cases.json`: HTTP cases `{name, scenario?, pluginOnly?, method, path, headers?, expect:{status, headers?, bodyFile?, jsonSubset?, jsonIgnore?}}`. `bodyFile` is compared byte for byte; `jsonIgnore` names fields that must be present but are not compared (`port`, `sim`, `pluginVersion`, `runId` in the hello); `jsonSubset` must be contained in the JSON body. `pluginOnly` cases are skipped with `--no-plugin-only` (the Dart fake has its own test for them).
- `stream_cases.json`: stream scripts `{name, scenario?, steps:[...]}` with the steps `send`, `sendRaw`, `expect` (the next frame containing the given fields, within `withinMs`), `expectNone` (no matching frame for `forMs`), `collect` (count matching frames over `forMs`, between `min` and `max`), `wait`, `subscribeMany`, `openExtraClients` and `expectUpgradeStatus`.
- `stream_values.json`: the signals the test servers serve, and the names that are `unsupported`.
- `tools/protocol_contract.dart <baseUrl> [--scenario name] [--no-plugin-only]` plays them.

## 9. Extensions

Five extensions were added to the stream after the first version. `protocolVersion` **stays 1**: each is an optional extension of a field that an earlier client already sends or reads, so an earlier client keeps working against a newer plugin (and the other way round, except that an older plugin answers `unknown_name` to an array element and `limit` past 32).

| Change | Before | Now |
|---|---|---|
| Array element name | not available | `name[n]` in the subscribe `name` |
| Subscriptions per connection | 32 | **128** (512 from plugin 0.14.0, D-106; 1024 from plugin 0.16.0, D-109) |
| Numeric kinds | int, float, double | int, float, double, and one element of an int array or a float array |

**Changed values only (plugin 0.11.0, D-103).** After `subscribed` the plugin sends the current value once. From then on a subscription is in a `values` frame only when its value differs from the one last sent on it (the same number, or both `null`, is the same; a range `name[a..b]` is sent whole when any element differs). `hz` stays the fastest a change goes out: a change waits at most one period, and a value that changes and returns inside one period sends nothing. Replacing a subscription (the same `id` again) sends its value at once. `hb` is unchanged, so a quiet panel costs the link one tiny frame a second and the client's 3 s staleness rule still holds. The exception is `flightsim_aide/aircraft_generation`, which keeps coming at its period: the app retries a failed `GET /v1/aircraft` on its next value. An older client keeps working (it judges staleness by frame arrival and keeps the last value it got), and an older plugin simply keeps repeating values.

**Large `values` frames (plugin 0.13.0, D-105).** A frame is at most 4 096 bytes in both directions. When the values due at one tick would pass that (the first values of a large checklist, or many range subscriptions), the plugin sends them as several `values` frames: the same `t`, the ids in ascending order, and no id in two of them. A single entry larger than the limit (not possible within 128 elements) would go alone. A client treats each frame on its own, as it always did, so it needs no change; the frames of one tick arrive together.

**Array element names.** `base[n]` is a base dataref name followed by a bracketed zero-based index of decimal digits only (no sign, no spaces, at most 6 digits). The plugin resolves the base name once and reads that element on each tick. Example: `{"op":"subscribe","id":4,"name":"sim/cockpit2/engine/actuators/throttle_ratio[1]","hz":5}`, answered `{"op":"subscribed","id":4}` and then `{"op":"values","t":1761206400123,"v":{"4":0.5}}`.

- A malformed bracket form (`x[`, `x[]`, `x[a]`, `x[-1]`, `x[1]y`, `x[1][2]`) is `bad_request`.
- A well-formed index on a name that is not an array, or a base name the sim does not have, is `unknown_name`.
- An index at or past the end of the array is **accepted** (`subscribed`) and every `values` frame carries `null` for it, because the size of an array can change with the aircraft. The app treats `null` as a missing value (the whole condition is `unknown`).
- The whole array without an index (`.../throttle_ratio`) stays `unsupported`. A whole string or byte dataref stays `unsupported`; one byte, a range of bytes or one bit of a byte can be read (plugin 0.18.0, below).

**Limits.**

| Limit | Value |
|---|---|
| Stream clients at once | 4 |
| Subscriptions per connection | 1024 (512 before plugin 0.16.0, 128 before plugin 0.14.0), advertised as `maxSubscriptions` in `GET /v1/hello` (the next one past it is `limit`; a repeated `id` replaces and never counts) |
| Client frame size | 4 096 bytes |
| `hz` | 1 to 60 |
| Name length | 1 to 200 characters |

**Example frames** (the golden cases are in `testing/fixtures/protocol/stream_cases.json`):

| Frame | Meaning |
|---|---|
| `{"op":"subscribe","id":4,"name":"x/y[1]","hz":5}` | element 1 of the float array `x/y` |
| `{"op":"error","id":5,"code":"bad_request"}` | for `x/y[`, `x/y[a]` |
| `{"op":"error","id":6,"code":"unknown_name"}` | for `no/such[0]` or `sim/flightmodel/failures/onground_any[0]` |
| `{"op":"values","t":1761206400123,"v":{"7":null}}` | subscription 7 is `x/y[99]`, past the end |
| `{"op":"error","id":1025,"code":"limit"}` | the 1025th distinct id on one connection |

## 10. Range subscriptions

`protocolVersion` **stays 1**: a range is an optional extension of the subscribe `name`. A plugin that does not support ranges answers it `bad_request` (a malformed index), and a client then subscribes the elements one by one.

**Byte datarefs (plugin 0.18.0, D-114).** A byte (`data`) dataref is read byte by byte, so that bytes a simulator or an aircraft keeps in a buffer can be watched without sending the whole buffer. Three forms, all optional extensions of the names above (`protocolVersion` stays 1; an earlier plugin answers `unknown_name` or `bad_request`):
- `base[n]` is byte `n` as a number 0 to 255. Example: `abus/CL650/ARINC429/L-DCU-2/words/EICAS/1/MSGSET2[3]` gives `2`.
- `base[a..b]` is a range of bytes, as for the array types (at most 128 bytes): `[4,2,160,2]`.
- `base[n].b` is bit `b` of byte `n`: `b` is one digit 0 to 7, 0 being the lowest bit (value 1), and the value is `0` or `1`. It is only valid after a single index, never after a range or on its own. Example: `…/MSGSET2[3].1` gives `1` when the byte is `2`. A bit of a name that is not a byte dataref is `unknown_name`; a malformed bit (`[3].8`, `[3].`, `[1..2].1`) is `bad_request`.

A byte past the end of the buffer is accepted and reads `null`, as for an array. Bytes are never written: `set` of one is `unsupported`, and `set` of a bit is `bad_request`.

**Range names.** `base[a..b]` is a base dataref name followed by a bracketed range of zero-based indexes, `a` and `b` each 1 to 6 decimal digits (no sign, no spaces), `a <= b`, at most 128 elements. The dataref must be an int array or a float array. One range is **one** subscription and counts once against the 128. Example: `{"op":"subscribe","id":4,"name":"sim/flightmodel2/gear/on_ground[0..3]","hz":5}`, answered `{"op":"subscribed","id":4}` and then `{"op":"values","t":1761206400123,"v":{"4":[1,1,1,0]}}`.

- The value of a range subscription is a **list of numbers** (`null` for a non-finite number), one per element that exists, in index order. The plugin reads the slice in one SDK call (`XPLMGetDatavf` or `XPLMGetDatavi` with an offset and a count).
- If the array ends inside the range the list is **shorter** than `b - a + 1`; if it ends before `a` the list is `[]`. The size of an array can change with the aircraft, so this is not an error. A client that needs every element treats a missing one as no value.
- A malformed range (`x[2..1]`, `x[0..128]`, `x[0..]`, `x[..2]`, `x[a..2]`) is `bad_request`. A range on a name that is not an array, or a base name the sim does not have, is `unknown_name`. A whole array without brackets stays `unsupported`.
- A single element `name[n]` is unchanged and still answers one number.

Golden cases: `testing/fixtures/protocol/stream_cases.json` (the `array range` and `range` cases).

## 11. Microsoft Flight Simulator companion

`protocolVersion` **stays 1**: nothing above changes meaning (the two new requests and `choiceNeeded` are additions). The companion (`plugin/src/msfs/`, built by `plugin\build_msfs.ps1`, D-87, D-88) serves the same endpoints, with these differences.

**Hello.** `sim.kind` is `msfs`. `sim.version` is the simulator's version when it was known at start, else empty. `port` is one of 18086 to 18093 as before; on a PC that also runs X-Plane the two take different ports and the app finds both.

**Aircraft.** `description` is `TITLE` (the livery). `icao` is empty: there is no aircraft key any more (D-90). The loaded aircraft's checklist is found by its title, below. `aircraftPath` is `msfs/<checklist name>` once a checklist matched, so every livery that uses one checklist shares it, and `msfs/unmatched` before that. Before any flight is loaded the aircraft is `No aircraft loaded` with the path `msfs/none` and no checklist. `generation` rises once per load, after the new aircraft's values can be trusted (below), and again after a pick (`POST /v1/checklist-choice`).

**Which checklist (D-90).** A checklist is the file `<name>_clist.txt` in the `checklists` folder next to the companion's own folder (`<package>\checklists`), where `<name>` is the name of the package folder it is for, in Community or Official (`a2a-aircraft-legacy_clist.txt` for `Community\a2a-aircraft-legacy`). The companion keeps `aircraft_titles.txt` in the same folder: for each checklist, the titles of the aircraft that use it. It is local to that PC and sim install, can be deleted (the companion writes it again; only the user lines are lost), and is written whole.

```
[a2a-aircraft-legacy]
system: Legacy 2024 White
user: Legacy Custom Paint
```

A `system:` line is a title the companion found in the package folder (every `Title=` of a `[FLTSIM.n]` section in each `aircraft.cfg` under `Community\<name>\SimObjects\Airplanes`, at any depth: MSFS 2024 packages keep them in `common\config`, `presets\<vendor>\<name>\config` and `liveries\<name>`). A `user:` line is a title the person picked in the app. Lines starting with `#`, blank lines and anything else are ignored; titles compare without case and without surrounding blanks. For the loaded `TITLE` the companion looks, in order:

1. the lookup file (a user title beats a system title; the checklist file must exist);
2. after a miss, a scan of the Community folder for every existing checklist: titles found are added as system titles, system titles no longer in their package are removed, user titles are never removed, and the entry of a checklist whose file is gone is dropped; then the lookup file again;
3. no match: `/v1/aircraft` has no checklist fields and `"choiceNeeded":true` when at least one checklist exists. The app lists them (`GET /v1/checklists`); the person picks one or none; a pick is sent with `POST /v1/checklist-choice` and stored as a user title.

An Official package is packed (`minimal.fsarchive` and `simobjects/*.fsarchive`): there is no readable `aircraft.cfg`, so its checklist has no system titles and is matched only through a pick. There is no `ATC MODEL` file name and no generic `clist.txt` for Microsoft Flight Simulator.

**`GET /v1/checklists`** (Microsoft Flight Simulator, and X-Plane since 0.6.0, see below; a plugin without it answers 404). `200`, `application/json; charset=utf-8`, `Cache-Control: no-store`:

```json
{"checklists":["a2a-aircraft-legacy","sws-aircraft-pc12"],"title":"Legacy 2024 White","folder":"<Community>\flightsimaide-checklists\checklists"}
```

`checklists` are the names above, sorted without case; `title` is the loaded aircraft's `TITLE`, empty when none is loaded. `current` (optional, since 0.7.0) is the listed name of the checklist in use now, empty or left out when none; the app does not offer it. `system` (optional, since 0.8.0) is the listed name the sim's own rules give for the loaded aircraft (system titles on Microsoft Flight Simulator, the default file order on X-Plane), whatever the person picked; picking it needs no question. `folder` (optional, since 0.5.0) is the folder the checklist files are in on the sim's PC; the app shows it and never opens it. `HEAD` works as for any `GET`.

**`POST /v1/checklist-choice`** (same; a plugin without it answers 404; any other method is `405` with `Allow: POST`). The body is a JSON object of at most 1024 bytes (`413 too_large` above that) with one field:

| `checklist` | Meaning |
|---|---|
| a text | One of the names `GET /v1/checklists` returned. The loaded title becomes a user title of that checklist (and leaves any other checklist's user titles) |
| `null` | Takes the person's pick for the loaded title back; the title is then matched by the scan again |

A second optional field, `remember` (boolean, default `true`; any other type is `400 bad_request`; since 0.7.0), only matters with a name. With `false` the checklist is used for the loaded aircraft until it is loaded again (a new `AircraftLoaded` on Microsoft Flight Simulator; a new load or livery in X-Plane) or the plugin stops, and nothing is written (D-93). The app leaves it out (the pick is kept).

Answers: `200` `{"ok":true}`, after which `generation` has risen and `/v1/aircraft` shows the new checklist; `400 bad_request` (not an object, no `checklist`, or a value that is neither text nor `null`); `404 unknown_checklist` (a name that was not listed: the request never selects a path); `409 no_aircraft` (nothing is loaded). The companion's only write is `aircraft_titles.txt`; the simulator stays read-only.

**Names.** `A:`, `L:`, `Z:` and `B:` (section 6). Answers to a subscribe:
- an A-variable the sim refuses, or a wrong unit, is `unknown_name` (SimConnect exception `NAME_UNRECOGNIZED`); the answer waits up to 0.4 s for the sim;
- a `B:` name that is not in the sim's list of input events for the loaded aircraft is `unknown_name`; one that is not a number is `unsupported`;
- an L-variable that does not exist reads `0` and cannot be told from one that does, so it is **always accepted** (an exception to the rule that an unknown name is `unknown_name`, D-86);
- a Z-variable behaves like an L-variable: SimConnect reads `0` for one that does not exist (measured on the PC-12), so it is **always accepted**;
- any other form, and any `[n]` or `[a..b]` index, is `unknown_name`.

**Values.** A value is `null` while the aircraft is loading and for a variable the sim cannot read now. The measured load (D-88) is `SimStop`, `FlightLoaded`, `SimStart`, then `AircraftLoaded` 2 to 3 s later; values read in that window are wrong (altitude 53819.6, parking brake 0). So after a load starts the companion reports `null` until the sim runs again, `AircraftLoaded` was seen, the aircraft was read again and 2 s passed, and only then publishes the new aircraft and raises `generation`. A change of `TITLE` (a livery) with no load event is treated as a load. Pausing the sim changes nothing: values keep arriving. A `B:` value is read at 4 Hz from the sim and so can lag a switch by up to 0.25 s.

**Loading behaviour (measured 2026-11-24, MSFS 2024 on Steam, companion 0.5.0).** What the companion sees, from its log; `t` is seconds from the first event of a load.

| Step | Event | `t` | What the companion does |
|---|---|---|---|
| 1 | `SimStop` | 0 | Reports `null` values; the aircraft is not trusted |
| 2 | `SimStart` | 0 to 1 | Still `null` |
| 3 | `AircraftLoaded` | 2 to 6 | Carries the path of the `aircraft.cfg`, even for a packed Official package; the companion reads `TITLE` again and starts the 2 s settle |
| 4 | publish | 4 to 8 | New aircraft and checklist are served and `generation` rises by one |

A whole load takes 4 to 8 s; the two measured at a flight start took 6 s (same aircraft) and 8 s (start-up).

- **Start-up.** Before any flight is chosen, MSFS loads an aircraft by itself, the one used last (the Legacy in these runs), and the companion publishes it as generation 1. The aircraft the app shows on the main menu is that one, not the flight's.
- **Menus send nothing.** Main menu, Free Flight, destination and aircraft screens, and the Ready to Fly button each produced no event. A flight that has not been started keeps its last values.
- **Choosing an aircraft loads it.** Selecting an aircraft on the aircraft screen runs a full load in the background (three loads in 35 s as the Legacy, the Icon A5 and the DC-3 were selected), so `generation` rises for each aircraft looked at, not only the one flown.
- **Fly reloads, even the same aircraft.** Pressing Fly runs a load again and raises `generation` by one. The app treats it as the same aircraft because `aircraftPath` is unchanged, so it shows no "Aircraft changed" question.
- **Leaving a flight sends nothing** (D-89 (7)): the app keeps showing the last aircraft with frozen values until the next load.
- **Titles seen.** A2A Legacy: `ATC MODEL` `$$:Legacy`, `TITLE` "A2A Lancair Legacy". Icon A5: `ATCCOM.AC_MODEL A5.0.text`, "Icon A5". DC-3: `Douglas DC3`, "Douglas DC-3 WORLD TRAVEL". Only `TITLE` is used to find the checklist (D-90).
- **Not measured.** MSFS 2020 and the Microsoft Store versions; a livery change inside a flight with companion 0.5.0; how long values stay wrong after `AircraftLoaded` (the 2 s settle is kept).

**Beacon.** The sim has no beacon of its own, so the companion sends one: a UDP datagram to the multicast group `239.255.18.86`, port `18094`, once a second from every IPv4 adapter that is up (TTL 1). The text is one compact JSON object, the golden file `testing/fixtures/protocol/companion_beacon_msfs.json`:

```json
{"fsaide":1,"sim":"msfs","name":"FLIGHT-PC","port":18086}
```

| Field | Meaning |
|---|---|
| `fsaide` | Beacon version, `1`. A reader ignores a datagram without it |
| `sim` | The `sim.kind` of the companion that sent it |
| `name` | The computer's name |
| `port` | The TCP port the companion listens on |

The address is the datagram's source address. The app joins the group on each adapter, takes the host and name, then probes the ports as for X-Plane. It does not trust `port`: the hello answers decide.

### X-Plane checklist files (D-91, plugin 0.6.0)

The X-Plane plugin answers the same two requests for the files in the loaded aircraft's folder:

- `GET /v1/checklists`: `checklists` are the file names that end in `_clist.txt` (not `_clist.txt` alone) and `clist.txt`, in the aircraft's folder, sorted without case; `title` is the aircraft's description; `folder` is the aircraft's folder (native separators). With no aircraft loaded the list is empty.
- `POST /v1/checklist-choice` with `{"checklist":"<a listed file name>"}` makes that file the aircraft's checklist; `null` takes the pick back. `404 unknown_checklist` for a name that is not listed, `409 no_aircraft` with no aircraft. The pick is kept per `.acf` path in `flightsim_aide_checklists.txt` next to X-Plane's preferences; a pick whose file is gone falls back to the default (`<acf name>_clist.txt`, then `clist.txt`).
- `aircraftPath` does not change with a pick (it stays the `.acf` path). `generation` rises, and `checklistPath`, `checklistModified` and `checklistSize` describe the picked file.
- `choiceNeeded` is never sent by X-Plane.

## 12. Writes: `set` and `command` (X-Plane, plugin 0.15.0, D-107; per device from 0.20.0, D-118)

Until 0.15.0 nothing a client sent changed the simulator. Now a client on the LAN can set a dataref and run a command, but only a device the user has given **Read and modify** access (section 14). `protocolVersion` stays 1 (`set` was reserved in section 7 from the start).

**Who may.** Each device the user approved has `read` or `write` access, which the user sets in X-Plane (section 14) and can change at any time. Only `write` may `set` and `command`. The hello reports the caller's own as `writes` (section 2). There is no switch for everyone any more: plugin 0.19.0 and older had **Allow writes** (D-107), which is gone. The Microsoft Flight Simulator companion cannot write and answers `unsupported`.

**Frames (client to server).** Both need an `id` (an integer, 0 or more); the app uses ids from 1 000 000 up so an error for a write is never taken for a subscription's.

| Frame | Meaning |
|---|---|
| `{"op":"set","id":7,"name":"CL650/overhead/ext_lts/wing_insp_value","value":1}` | Sets one dataref, or one element of an array (`name[n]`), to a finite number. A range `name[a..b]`, a missing or non-numeric `value`, or a malformed name is `bad_request` (with the `id`). An int dataref takes the value cut to an integer |
| `{"op":"command","id":8,"name":"CL650/ACP/1/adf1_tog","phase":"once"}` | Runs a command. `phase` is `once` (the default), `begin` or `end`; any other is `bad_request`. `begin` holds the command like a pressed button until the same name is sent with `end` |

**Answers (server to client).** `{"op":"done","id":7}` after the plugin ran it on the sim thread (the next flight-loop tick), or `{"op":"error","id":7,"code":...}`:

| Code | When |
|---|---|
| `forbidden` | This device may only read, or the name is in a denied area (below). Answered at once, without a tick, and nothing reaches the simulator |
| `unknown_name` | The simulator has no such dataref or command, or `name[n]` names something that is not an array |
| `unsupported` | The dataref cannot be written (read only), or is a whole array or bytes. A companion that cannot write answers every write this way |
| `bad_request` | A malformed frame |
| `limit` | More than 20 writes from one client within a second (also when 2 048 commands are waiting) |

**Denied areas.** Even with write access, any name that starts with `sim/operation/`, `sim/system/`, `sim/replay/` or `sim/network/` is `forbidden`. Also denied: any name that starts with `CL650/` and ends in `_value` (the Hot Start CL650 keeps each switch's raw state there, and writing it crashes the aircraft's plugin and X-Plane; change a switch with its command). Names are case sensitive, as in X-Plane. Everything else the simulator lets be written is allowed, including `sim/flight_controls/` and the aircraft's own names.

**Order and timing.** Writes run in the order they arrived, before the subscriptions of the same tick are read. A write is checked again when it runs: one that waited while the user took the device's write access away is `forbidden`.

**Held commands.** The plugin ends every command a client began and did not end: when its connection closes, and 10 seconds after the `begin`. This also happens when the device's write access has been taken away in the meantime.

**Safety.** Only approved devices reach the plugin at all (section 14), and only the ones the user marked `write` can change the simulator. The token is plain text on the LAN, so this is access control, not encryption.

## 13. Network diagnostics: `GET /v1/diag` (X-Plane, plugin 0.17.0, D-110)

What the plugin saw on the network, so a lost connection can be told apart: no request at all (the network or the
other device), a refused address (section 3), or a server that is not listening. It never changes the simulator.
`GET` and `HEAD` only; the path exists when the companion records (the X-Plane plugin does, the Microsoft Flight Simulator
one does not and answers 404). `protocolVersion` does not change.

The answer is one JSON object, `Cache-Control: no-store`:

| Field | Type | Meaning |
|---|---|---|
| `listening` | boolean | The server holds its port |
| `address`, `port`, `upSeconds` | string, integer, integer | Only when listening |
| `bindFailures` | integer | Ports that could not be bound at the last start |
| `requests` | integer | Plain HTTP requests answered since the plugin started or the counters were reset (this call is counted after it answers) |
| `byStatus` | object | The same, by status: `{"200":12,"404":1}` |
| `lastRequest` | object | `secondsAgo`, `peer`, `method`, `path` (no query), `status`; left out before the first request |
| `refused` | integer | Connections the address filter turned away before any request |
| `lastRefusedSecondsAgo` | integer | Only when `refused` is above 0 |
| `serverMessages` | integer | Other messages the web server logged (a socket error) |
| `stream` | object | `open`, `opened`, `closed`, `turnedAway` (the fifth client) |
| `clients` | array | The last 32 addresses seen: `peer`, `requests`, `secondsAgo` |
| `verbose` | boolean | Whether every request is written to `Log.txt` |

**Without a network.** The same facts are written as plain text to `flightsim_aide_status.txt` next to
X-Plane's preferences, only when something happened (a request, a refusal, a stream client, a change of network
adapter) and at most every 2 seconds, with an "as of" time; an idle plugin writes nothing. They are also written by **Plugins > FlightSim Aide > Show status in Log.txt**. The text also lists every network
adapter with its IPv4 address and warns when none is up with a LAN address (10.x, 172.16 to 172.31, 192.168), which is
the usual reason no device can reach the plugin. The menu also has **Verbose connection log** (kept in
`flightsim_aide_diag.txt`), **Restart the server** (rebinds the port range) and **Reset counters**.

## 14. Pairing and device access: `POST /v1/pair` (X-Plane, plugin 0.20.0, D-118)

The plugin answers only devices the user has approved in X-Plane, and each has an access level. `protocolVersion` stays 1. (Plugin 0.19.0 had an optional pairing window; 0.20.0 replaces it. D-117.)

**Asking.** `POST /v1/pair` with `{"name":"Samsung SM-T380","details":"Android 11"}`. `name` is what the user knows the device by (the app sends the model, such as "Samsung SM-T380" or "iPhone 16"), `details` its system (at most 40 and 60 characters are kept; `|` and control characters are dropped). The plugin adds the address the request came from. The answer:

| Answer | When |
|---|---|
| `202 {"status":"pending","requestId":"<16 hex>"}` | The request waits. A window opens in X-Plane with the name, the details, the address and whether it is on the local network. The same name from the same address gets the same `requestId` |
| `403 {"error":"denied"}` | The user said no to this device; it cannot ask again for 5 minutes |
| `429 {"error":"too_many"}` | Four other devices are waiting |
| `400 bad_request` | A body that is not a JSON object, or a field that is not text |
| `413 too_large`, `405` | As for `/v1/checklist-choice` (body over 1 KB; only `POST`) |

**Polling.** `POST /v1/pair` with `{"requestId":"..."}` (about every 2 seconds):

| Answer | When |
|---|---|
| `202 pending` | The user has not answered. A request nobody answers lapses after 2 minutes |
| `200 {"status":"approved","token":"<32 hex>","id":"<6 hex>","name":"...","access":"read"|"write"}` | The user approved. The token is the secret; it is handed over once and the device keeps it |
| `403 denied` | The user denied it |
| `410 {"error":"expired"}` | Nobody answered in time, the token was already collected, or the plugin restarted. Ask again |

**Using the token.** Every request, and the stream's upgrade request, carries `Authorization: Bearer <token>`. Anything without a valid token is refused with `401 {"error":"unauthorized"}` (the stream upgrade gets the same answer instead of the handshake). `GET /v1/hello` and `POST /v1/pair` never need a token. The hello answers `pairing.paired` and `pairing.access` for the token it was sent.

**The user's side.** The window shows each request with **Read only**, **Read and modify** and **Deny**. **Plugins > FlightSim Aide > Devices...** shows the same window with every approved device, its address and access, and lets the user change a device between the two or forget it. Access applies at once, also to a stream already open. Forgetting a device (or dropping the oldest of a full list) also closes its open streams (plugin 0.22.0): nothing more is sent on them. The list (at most 16 devices; the oldest goes when another is approved) is kept in `flightsim_aide_pairs.txt` next to X-Plane's preferences.

**Safety.** The LAN-only rule of section 3 still applies, and the token travels as plain text on the LAN (no TLS), so someone who can watch the traffic could copy it. Approval keeps other devices and other software on the network out; it does not hide the traffic.

## 15. Installed aircraft: `GET /v1/installed` and `POST /v1/installed-checklist` (X-Plane, plugin 0.25.0)

So that the app can install the checklist of an aircraft that is not loaded. A plugin without them answers 404. Both need a token like every other request (section 14).

**`GET /v1/installed`** (and `HEAD`): `200`, `application/json; charset=utf-8`, `Cache-Control: no-store`. Every `.acf` under `<X-Plane>/Aircraft` (at most 5 folders down) that has a checklist file, sorted by path:

```json
{"aircraft":[{"aircraftPath":"<X-Plane>/Aircraft/Maker/Jet/Jet.acf","checklistModified":1761206400123,"checklistSize":267,"icao":"JET1","description":"A jet","name":"Jet","manufacturer":"Maker","developer":"Studio","categories":["airliner"]}]}
```

`aircraftPath`, `checklistModified` and `checklistSize` are always there; the other fields are as in section 4 and left out when empty. `aircraftPath` is spelled exactly as section 4 spells it for that aircraft once loaded. The checklist is the one the aircraft would get when loaded (the picked file of section 11, else the default order).

**`POST /v1/installed-checklist`** with `{"aircraftPath":"..."}` (at most 1 KB): `200` with the raw bytes of that aircraft's checklist, `Content-Type: text/plain`, `ETag: "<mtime>-<size>"`. `400 bad_request`, `404 unknown_aircraft` (the text is not a path the list names: it is compared, never opened), `413 too_large`, `500 unreadable`; any other method is `405` with `Allow: POST`. Nothing is written and the loaded aircraft is not touched.
