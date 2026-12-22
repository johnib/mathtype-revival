# Telemetry: engineering guide

How the app records and (until the user turns it off) sends telemetry, and how to add an event. What users are
told: [PRIVACY.md](../PRIVACY.md#telemetry). Every name and value:
[telemetry/semantic-layer.md](telemetry/semantic-layer.md). The plan: issue #332.

## Architecture

```
 AppDelegate / EditorUI / PagesBridge
   | Diag.log     Flow.begin / step / child / end     Telemetry.record
   v
 Diagnostics (no network)
   os_log + signposts + ~/Library/Logs/<app>/diagnostics.jsonl
   | TelemetrySink (NoopSink unless the gate is open)
   v
 Telemetry (the app only)
   SendGate: destination? turned off by the user? off switches?
   CrashReporter (MetricKit) -> mtr.crash / mtr.hang / mtr.daily_metrics
   StallWatchdog (Diagnostics) -> mtr.stall
   OTLPExporter -> queue (memory, disk) -> POST /v1/traces, /v1/logs
```

- **`Diagnostics`** (`Sources/Diagnostics`): the typed logger (`Diag`), error codes
  (`DiagCode`), flow traces (`Flow`, `Span`), the local diagnostics file, the event catalogue
  (`TelemetryEvent`, `TelemetryAttribute`, `TelemetryValue`), and the stall watchdog. It has no
  network code. `EditorUI`, `PagesBridge` and the app use it.
- **`Telemetry`** (`Sources/Telemetry`): the send gate, the IDs and build identity
  (`TelemetrySetup.swift`), MetricKit crash and hang reports (`CrashReports.swift`), and the
  OTLP/HTTP JSON exporter (`Export/`). Only the app links it; `mtr` and the libraries do not (a
  test parses `Package.swift`).
- **Network code** (`URLSession` and the like) is only in `Sources/Telemetry/Export/` and in the
  user-started bug report relay (`Sources/EditorUI/ReportRelay.swift`). A test fails anywhere
  else.

## Recording

- **Events:** `Telemetry.record(.event, [.attribute: value])`. A value is `.int`, `.double`,
  `.bool`, `.token(<one of our enums>)`, `.version(AppVersion)` or `.frames([FrameRef])`. There is
  no case for a `String`, so free text does not compile into an event. Recording does no I/O;
  with `NoopSink` (the default) it returns at once.
- **Spans: explicit only.** A flow is `Flow.begin(.name)`, its steps `flow.step(.step)`, child
  spans `Flow.child(.name) { ... }`, attributes `flow.set(.attribute, value)`, and the end
  `flow.end(...)`. Nothing is traced automatically (no URLSession or UI instrumentation).
- **Counts** that count user actions go through `Telemetry.count(_:)` (capped at 50); durations
  as `DurationBucket` where the exact value is not needed.

## Configuration

| Setting | Where | Effect |
|---|---|---|
| `MTRHoneycombIngestKey` | `Info.plist`, written by `scripts/telemetry-plist.sh` from `MTR_HONEYCOMB_INGEST_KEY` (#326) | The built-in destination. No key: nothing can be sent (forks, `swift build`, CI, Homebrew from source). |
| `MTRChannel` | `Info.plist`, from `MTR_CHANNEL` (`release` or `dev`, default `dev`) | Which environment the build reports to (`deployment.environment.name`). The version text also shows the commit for `dev` (#481). |
| `MTRGitCommit` | `Info.plist`, from `git rev-parse --short HEAD` | The build's commit (`mtr.commit`). |
| `OTEL_EXPORTER_OTLP_ENDPOINT` | environment | Send to this OTLP/HTTP endpoint instead. The built-in key is then not sent. |
| `OTEL_EXPORTER_OTLP_HEADERS` | environment | `k1=v1,k2=v2` (percent-encoded values): the headers for that endpoint. |
| `OTEL_SDK_DISABLED=true` | environment | Off (only the value `true`, any case). |
| `DO_NOT_TRACK=1` | environment | Off. |
| `MTRTelemetryDisabled` | user defaults (or an MDM profile) | Off. |
| `MTRTelemetryConsent` | user defaults: `{version, allowed, date}`, from the notice or Preferences > Privacy… (#316) | On until the user turns it off. The notice shows once, at a calm moment, only when no other switch is off. It shows again to those who share when `TelemetryConsent.currentVersion` goes up (a new kind of data). A no stays a no in every version. Turning it off clears the queue at once and makes a new install ID on the next yes. |

The gate (`SendGate.offReasons`) is open only when nothing says off; it is decided at
launch and at each change of the choice, and the reasons are logged as a count and the first reason. Tests always run with the
gate closed (`SendGate.isUnderTest`).

**Sensitive headers:** `x-honeycomb-team`. The exporter shows it as `<redacted>` in every log
line (`OTLPExporter.sensitiveHeaders`); add any new secret header there. No key may be committed:
a test scans the tracked files for `hcaik_…` and `x-honeycomb-team=<value>`.

**The exporter:** at most 500 items in memory (the oldest are dropped and counted as
`mtr.telemetry.dropped`); a disk queue of 1 MB at most; each item is deleted after 7 days (an item with a time in the
future, because the clock went back, is as old as now); a send every 300 s,
at 100 items, after a wake and at quit (2 s at most); retries after a transport error, 429 or 5xx
from 60 s, doubling up to 6 h, with jitter (`Retry-After` wins; a new time of the clock does not
change the wait); 401 or 403 stops sending and clears the queue until the app version
changes (deleting the key is the remote off switch).

**One ID, one time (#508):** the queue file has the install ID in its name, and an exporter deletes the
queues of other IDs. Reset ID and Turn Off close the exporter: what waits is deleted, and what comes from
a flow that began before is dropped. Items leave the queue (on disk too) before their request and come
back only when that request failed. The spans and the events are two requests, and each has its own
answer. So a quit during a request can lose its items, but does not send them again. One case is left: when
the connection breaks after the server took the request, the items go out again, as OTLP allows.

## The key at build time (#326)

`scripts/bundle.sh` calls `scripts/telemetry-plist.sh`, which writes `MTRGitCommit`,
`MTRChannel` and, only when `MTR_HONEYCOMB_INGEST_KEY` is set, `MTRHoneycombIngestKey`. The key
goes to `PlistBuddy` through a temporary file (mode 600), never on a command line, and is never
printed. A `release` channel with no key prints one warning and ships with telemetry off;
with `MTR_REQUIRE_TELEMETRY_KEY=1` it stops instead. The release workflow sets the flag,
so no release can go out without the key. `scripts/tests/telemetry-plist-test.sh` checks this with a made-up key.

- **Release builds:** the release workflow (#275) passes `secrets.MTR_HONEYCOMB_INGEST_KEY` from the
  protected GitHub environment `release` as `MTR_HONEYCOMB_INGEST_KEY`, and sets
  `MTR_CHANNEL=release` and `MTR_REQUIRE_TELEMETRY_KEY=1`. The release job runs only when `github.repository` is the owner's
  repository, so forks never get the secret. GitHub masks the secret in the log. Check that a
  release has the key without printing it: `plutil -extract MTRHoneycombIngestKey raw <app>/Contents/Info.plist >/dev/null && echo present`.
- **The owner's dev builds:** load the dev environment's key from `.env` (ignored by git), for
  example `set -a; . ./.env; set +a; scripts/bundle.sh`. They report to `mathtype-revival-dev`.
- **Everyone else:** no key, so the app sends nothing. `swift test` sees no key and gets
  `NoopSink` (`TelemetrySetupTests`).

**Rotating the key** (each release, or when a key leaks):

1. Make a new ingest key in Honeycomb, in the same environment, without the permission to create
   datasets.
2. Put it in the `MTR_HONEYCOMB_INGEST_KEY` secret of the `release` environment.
3. Make a release: new versions send with the new key.
4. Delete the old key when the versions that carry it may stop sending. A deleted key gets 401
   or 403, and the app then stops sending until its next version.

## Environments and volume

- There are two Honeycomb environments (#307): `mathtype-revival` for release builds and
  `mathtype-revival-dev` for the owner's dev builds. Each has the dataset `mathtype-revival`.
  An ingest key is scoped to one environment and has no permission to create datasets.
- The Free plan allows 20 million events a month for the whole team and keeps events 60 days.
  Every span counts as one event: a commit is one root span, its steps (up to 7) and its
  children, so about 10 events. Keep new spans to flows a user starts; do not span per keystroke
  or per poll.
- If the key in the app is abused, a Cloudflare Worker proxy can hold the key instead. The plan,
  and the signals that start it: [telemetry/proxy-plan.md](telemetry/proxy-plan.md) (#331).

## Adding an event or an attribute

1. **The layer first.** Add the name to `docs/telemetry/semantic-layer/*.json`: type, allowed
   values (for a token, exactly its enum's raw values), unit, the spans or events it goes on,
   when it is absent, the source file, the privacy class and the status.
2. **The code.** Add the case to `TelemetryEvent` or `TelemetryAttribute`. A token attribute
   uses an enum of its own with `String` raw values that conforms to `TelemetryToken`. Never put
   user content in a value: no text, names, paths or identifiers of other apps.
3. **Render:** `MTR_RENDER_SEMANTIC_LAYER=1 swift test --filter SemanticLayer`.
4. **Test:** `swift test`. `SemanticLayerTests` checks that the code and the layer list the
   same names and values, that an encoded sample of each event holds only layer names and
   allowed values, and that `PRIVACY.md` names each event; `LogPrivacyTests` checks the log and
   record calls. Add the event to the table in `PRIVACY.md` (a test fails until you do).
