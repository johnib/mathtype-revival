#!/bin/bash
# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Tests scripts/release-stats.sh with a releases fixture and a stubbed `curl` on the PATH
# (nothing goes on the network). Exit 0 when every case passes.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
STATS="$ROOT/scripts/release-stats.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
failures=0
check() { # check <name> <expected> <got>
    if [ "$3" = "$2" ]; then echo "ok   $1"; else echo "FAIL $1: got \"$3\", expected \"$2\""; failures=$((failures + 1)); fi
}

cat > "$WORK/releases.json" <<'JSON'
[
  {"tag_name": "v0.2.0", "assets": [
    {"name": "MathTypeRevival-0.2.0.zip", "download_count": 40},
    {"name": "MathTypeRevival-0.2.0.dSYM.zip", "download_count": 1},
    {"name": "SHA256SUMS", "download_count": 5}]},
  {"tag_name": "v0.1.0", "assets": [
    {"name": "MathTypeRevival-0.1.0.zip", "download_count": 8},
    {"name": "MathTypeRevival-0.1.0.zip.sha256", "download_count": 2},
    {"name": "notes.txt", "download_count": 0}]}
]
JSON

OUT=$("$STATS" --input "$WORK/releases.json" 2>/dev/null)
RECORDS='.resourceLogs[0].scopeLogs[0].logRecords'
attr() { jq -r "${RECORDS}[$1].attributes[] | select(.key == \"$2\") | .value | (.stringValue // .intValue)" <<< "$OUT"; }
check "one record for each asset" 6 "$(jq "$RECORDS | length" <<< "$OUT")"
check "event name" "mtr.release.downloads" "$(attr 0 event.name)"
check "tag" "v0.2.0" "$(attr 0 mtr.release.tag)"
check "app zip kind" "app_zip" "$(attr 0 mtr.release.asset_kind)"
check "download count (OTLP int64 as a string)" "40" "$(attr 0 mtr.release.download_count)"
check "dSYM kind" "dsym" "$(attr 1 mtr.release.asset_kind)"
check "SHA256SUMS kind" "checksums" "$(attr 2 mtr.release.asset_kind)"
check ".sha256 kind" "checksums" "$(attr 4 mtr.release.asset_kind)"
check "other kind" "other" "$(attr 5 mtr.release.asset_kind)"
check "older release tag" "v0.1.0" "$(attr 3 mtr.release.tag)"

# The names and the kinds are the ones of the semantic layer.
LAYER="$ROOT/docs/telemetry/semantic-layer/release-stats.json"
check "the layer has the event" "$(attr 0 event.name)" "$(jq -r '.events[].name' "$LAYER")"
check "the layer has the attributes" \
    "$(jq -c "[${RECORDS}[].attributes[].key | select(. != \"event.name\")] | unique" <<< "$OUT")" \
    "$(jq -c '[.attributes[].name] | unique' "$LAYER")"
check "the layer has the asset kinds" \
    "$(jq -c "[${RECORDS}[].attributes[] | select(.key == \"mtr.release.asset_kind\") | .value.stringValue] | unique" <<< "$OUT")" \
    "$(jq -c '[.attributes[] | select(.name == "mtr.release.asset_kind") | .values[]] | unique' "$LAYER")"

# --send stops without the key or the dataset, before any network call.
if env -u HONEYCOMB_INGEST_KEY MTR_TELEMETRY_DATASET=x "$STATS" --input "$WORK/releases.json" --send 2>/dev/null; then
    check "--send without a key stops" "exit 1" "exit 0"
else
    check "--send without a key stops" "exit 1" "exit 1"
fi
if env -u MTR_TELEMETRY_DATASET HONEYCOMB_INGEST_KEY=dummy-test-key "$STATS" --input "$WORK/releases.json" --send 2>/dev/null; then
    check "--send without a dataset stops" "exit 1" "exit 0"
else
    check "--send without a dataset stops" "exit 1" "exit 1"
fi

# --send with a stubbed curl: the endpoint, the header file and the body it gets.
mkdir -p "$WORK/bin"
cat > "$WORK/bin/curl" <<'STUB'
#!/bin/bash
while [ $# -gt 0 ]; do
    case "$1" in
        -H) [ "${2#@}" != "$2" ] && cp "${2#@}" "$CAPTURE/headers"; shift 2 ;;
        -X) shift 2 ;;
        --data-binary) cat > "$CAPTURE/body"; shift 2 ;;
        http*) echo "$1" > "$CAPTURE/url"; shift ;;
        *) shift ;;
    esac
done
STUB
chmod +x "$WORK/bin/curl"
export CAPTURE="$WORK"
PATH="$WORK/bin:$PATH" HONEYCOMB_INGEST_KEY=dummy-test-key MTR_TELEMETRY_DATASET=example-dataset \
    OTEL_EXPORTER_OTLP_ENDPOINT=https://collector.example/ "$STATS" --input "$WORK/releases.json" --send 2>/dev/null
check "endpoint" "https://collector.example/v1/logs" "$(cat "$WORK/url")"
check "team header" "1" "$(grep -c '^x-honeycomb-team: dummy-test-key$' "$WORK/headers")"
check "body records" 6 "$(jq "$RECORDS | length" "$WORK/body")"
check "service.name is the dataset" "example-dataset" \
    "$(jq -r '.resourceLogs[0].resource.attributes[] | select(.key == "service.name") | .value.stringValue' "$WORK/body")"

[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
