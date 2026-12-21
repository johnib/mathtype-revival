# Plan: a Cloudflare Worker proxy in front of Honeycomb (#331)

**Status: a plan only. Nothing is built or deployed.** Build it only after one of the signals
below shows up. Until then the release app sends to Honeycomb directly, with the ingest key in its
`Info.plist` (#326). See [the engineering guide](../telemetry.md).

## Why a proxy might be needed

Anyone can read the ingest key from the shipped app. These mitigations come first:

- the key belongs to one dedicated environment (`<slug>`), so it can write nowhere else;
- the key cannot create datasets, so it can only write to the existing dataset;
- a volume chart and the signals below, on the "Health" board (#329);
- key rotation at each release ([docs/telemetry.md](../telemetry.md), "The key at build time").

If these are not enough, a proxy that the owner controls holds the key, and the app no longer has
it.

## Signals that start this work

Any one of these starts the work. Each one is a chart on the "Health" board (#329).

| Signal | How to see it in Honeycomb (dataset `<slug>`) |
|---|---|
| Events from an unknown `service.version` | `COUNT` grouped by `service.version` over 7 days: a value that is not a released version |
| Attribute names that are not in the semantic layer | A column that is not in [semantic-layer.md](semantic-layer.md), in the dataset's schema page |
| More than 3 times the normal volume in one day | `COUNT` per day, compared with the 7-day median |
| A Honeycomb throttle or rate-limit warning | The team's usage page and Honeycomb's notices |

## The Worker

The Worker runs at `https://telemetry.barazany.dev`. It is built like the report relay
([relay/](../../relay/), [docs/report-relay.md](../report-relay.md)): a small Worker, configured in
`wrangler.toml`, with its tests in the repository.

- **The key is a Worker secret.** It is set with `wrangler secret put HONEYCOMB_INGEST_KEY`, never
  written in a file, and sent only on the request to Honeycomb as `x-honeycomb-team`.
- **Only two routes:** `POST /v1/traces` and `POST /v1/logs`, `Content-Type: application/json`
  (the app sends OTLP/HTTP JSON). Anything else gets 404 or 415. There is no CORS, and there is a
  body size limit (for example 1 MiB; the app's disk queue is 1 MB at most).
- **Validation against the semantic layer.** The Worker bundles
  `docs/telemetry/semantic-layer/*.json` at deploy time. For each log record and span it checks:
  - the event or span name is in the layer;
  - each attribute key is in the layer;
  - each string value is an allowed token, an `x.y.z` version, a `<UUID>+0x<hex>` frame, a 16-hex
    hash or a flow phase. These are the same rules as `SemanticLayerTests`.

  A record that fails is dropped and counted. A body with nothing valid in it gets 400.
- **A rate limit per install.** It reads `mtr.install.id` from the resource attributes and limits
  each install with a Workers rate-limit binding, for example 60 requests a minute. The relay
  already does the same per install with `[[ratelimits]]`. A global limit protects the monthly
  budget. Over a limit it answers 429, and the app's exporter retries later (60 s, then doubling).
- **No client IP.** The Worker never reads `CF-Connecting-IP`, `X-Forwarded-For` or `X-Real-IP`
  and never forwards them. Its request to Honeycomb has only `Content-Type` and
  `x-honeycomb-team`, so Honeycomb sees Cloudflare's address, not the user's. Invocation logs and
  observability are off (`[observability] enabled = false`), as in the relay.
- **Forwarding:** it sends the validated body to `https://api.honeycomb.io/v1/traces` or
  `/v1/logs` and passes back Honeycomb's status. A 401 or 403 (the key was revoked) passes
  through, so the app stops sending, as it does today.

## The client change

- At release time, `scripts/telemetry-plist.sh` writes a new key, `MTRTelemetryEndpoint`
  (`https://telemetry.barazany.dev`), and no `MTRHoneycombIngestKey`.
- `TelemetryConfig` uses that endpoint as the destination, with no key header. The user's own
  `OTEL_EXPORTER_OTLP_ENDPOINT` still takes precedence.
- Every event then goes through the Worker: crash and hang reports (#323), the daily metrics,
  the other events and the spans.
- PRIVACY.md changes in the same release, to say that data goes through the developer's Cloudflare
  Worker to Honeycomb and that the Worker keeps no logs.
- The tests change in the same PR. The key scan (#317) still passes, and a test checks that a
  release plist has the endpoint and no key.

## Migration

1. Deploy the Worker with a **new** Honeycomb key, in the same environment, without the permission
   to create datasets.
2. Release the new app version, with the endpoint and no key.
3. Watch the "Health" board until few events come from old versions. They keep sending with the
   old key until then.
4. Delete the old key. Old versions then get 401 or 403 and stop sending until they update.

## Not decided yet

- The exact limits (per install and global). Set them once there is a baseline of normal volume.
- Whether the Worker also drops records from a `service.version` that was never released. That
  needs a list of released versions in a Worker variable, updated at each release.
