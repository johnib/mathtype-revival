#!/bin/bash
# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Counts installs from GitHub release downloads (#330): one OTLP/HTTP JSON log record
# `mtr.release.downloads` for each asset of each release. No consent question and no call from
# the app; mtr has no telemetry, and it ships inside the app zip, so the app_zip count covers it.
#
# Usage: scripts/release-stats.sh [--input <releases.json>] [--send]
#   --input  the JSON of `gh api repos/<owner>/<repo>/releases` (default: read it with gh).
#   --send   POST the records to $OTEL_EXPORTER_OTLP_ENDPOINT/v1/logs (default
#            https://api.honeycomb.io) with the header x-honeycomb-team from
#            HONEYCOMB_INGEST_KEY. Needs MTR_TELEMETRY_DATASET (the service.name, so the
#            Honeycomb dataset: mathtype-revival, #307).
# Without --send it prints the OTLP JSON and sends nothing.
#
# Attributes: event.name, mtr.release.tag, mtr.release.asset_name, mtr.release.asset_kind
# (app_zip, dsym, checksums, other) and mtr.release.download_count
# (docs/telemetry/semantic-layer/release-stats.json).
set -euo pipefail

INPUT=""
SEND=0
while [ $# -gt 0 ]; do
    case "$1" in
        --input) INPUT=${2:?--input needs a file}; shift 2 ;;
        --send) SEND=1; shift ;;
        *) sed -n '3,17p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 64 ;;
    esac
done
stop() { echo "release-stats.sh: $1" >&2; exit 1; }
command -v jq >/dev/null || stop "needs jq"

if [ "$SEND" = 1 ]; then
    [ -n "${HONEYCOMB_INGEST_KEY:-}" ] || stop "--send needs HONEYCOMB_INGEST_KEY"
    [ -n "${MTR_TELEMETRY_DATASET:-}" ] || stop "--send needs MTR_TELEMETRY_DATASET (the dataset, #307)"
fi

if [ -n "$INPUT" ]; then
    RELEASES=$(cat "$INPUT")
else
    RELEASES=$(gh api --paginate 'repos/{owner}/{repo}/releases' | jq -s 'add')
fi

NOW="$(date +%s)000000000"
PAYLOAD=$(jq -c --arg now "$NOW" --arg service "${MTR_TELEMETRY_DATASET:-release-stats}" '
  def kind: if test("\\.dSYM\\.zip$") then "dsym"
            elif test("(^SHA256SUMS$|\\.sha256$)") then "checksums"
            elif test("\\.zip$") then "app_zip"
            else "other" end;
  def str($k; $v): {key: $k, value: {stringValue: $v}};
  {resourceLogs: [{
    resource: {attributes: [str("service.name"; $service)]},
    scopeLogs: [{
      scope: {name: "scripts/release-stats.sh"},
      logRecords: [.[] | .tag_name as $tag | .assets[] | {
        timeUnixNano: $now, observedTimeUnixNano: $now,
        severityNumber: 9, severityText: "INFO",
        body: {stringValue: "mtr.release.downloads"},
        attributes: [
          str("event.name"; "mtr.release.downloads"),
          str("mtr.release.tag"; $tag),
          str("mtr.release.asset_name"; .name),
          str("mtr.release.asset_kind"; (.name | kind)),
          {key: "mtr.release.download_count", value: {intValue: (.download_count | tostring)}}
        ]}]
    }]
  }]}' <<< "$RELEASES")

COUNT=$(jq '.resourceLogs[0].scopeLogs[0].logRecords | length' <<< "$PAYLOAD")
if [ "$SEND" = 0 ]; then
    echo "$PAYLOAD"
    echo "release-stats.sh: $COUNT records, not sent (no --send)" >&2
    exit 0
fi

ENDPOINT=${OTEL_EXPORTER_OTLP_ENDPOINT:-https://api.honeycomb.io}
# The key goes to curl in a header file, not on the command line, where ps would show it.
HEADERS=$(mktemp)
trap 'rm -f "$HEADERS"' EXIT
{
    echo "x-honeycomb-team: ${HONEYCOMB_INGEST_KEY}"
    echo "Content-Type: application/json"
} > "$HEADERS"
curl --fail-with-body --silent --show-error -X POST -H @"$HEADERS" --data-binary @- \
    "${ENDPOINT%/}/v1/logs" <<< "$PAYLOAD" >/dev/null
echo "release-stats.sh: sent $COUNT records to ${ENDPOINT%/}/v1/logs" >&2
