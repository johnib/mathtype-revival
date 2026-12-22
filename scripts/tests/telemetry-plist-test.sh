#!/bin/bash
# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Tests scripts/telemetry-plist.sh on a temporary Info.plist with a made-up key. Never prints
# a key value: it checks that the key exists, and compares it without echoing it.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$ROOT/scripts/telemetry-plist.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
failures=0
check() { # check <name> <expected> <got>
    if [ "$3" = "$2" ]; then echo "ok   $1"; else echo "FAIL $1: got \"$3\", expected \"$2\""; failures=$((failures + 1)); fi
}
fresh() {
    printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict><key>CFBundleShortVersionString</key><string>0.2.0</string></dict></plist>\n' > "$WORK/Info.plist"
}
has_key() { plutil -extract MTRHoneycombIngestKey raw "$WORK/Info.plist" >/dev/null 2>&1 && echo yes || echo no; }
DUMMY="dummy0test0key0for0the0script0only"

# A dev build with no key: identity written, no key.
fresh
env -u MTR_HONEYCOMB_INGEST_KEY -u MTR_CHANNEL "$SCRIPT" "$WORK/Info.plist" >/dev/null
check "dev build: channel" "dev" "$(plutil -extract MTRChannel raw "$WORK/Info.plist")"
check "dev build: commit is written" "yes" "$(plutil -extract MTRGitCommit raw "$WORK/Info.plist" >/dev/null && echo yes)"
check "dev build: no key" "no" "$(has_key)"

# A release with the key: the key is there, the same value, and the output does not show it.
fresh
OUT=$(MTR_CHANNEL=release MTR_HONEYCOMB_INGEST_KEY="$DUMMY" "$SCRIPT" "$WORK/Info.plist")
check "release: channel" "release" "$(plutil -extract MTRChannel raw "$WORK/Info.plist")"
check "release: key exists" "yes" "$(has_key)"
check "release: key is the one given" "same" \
    "$([ "$(plutil -extract MTRHoneycombIngestKey raw "$WORK/Info.plist")" = "$DUMMY" ] && echo same || echo different)"
check "release: the output does not show the key" "0" "$(grep -c "$DUMMY" <<< "$OUT" || true)"
check "release: still a valid plist" "OK" "$(plutil -lint "$WORK/Info.plist" | awk '{print $NF}')"

# A release with no key: by default one warning and telemetry off; with
# MTR_REQUIRE_TELEMETRY_KEY=1 it stops.
fresh
if WARN=$(env -u MTR_HONEYCOMB_INGEST_KEY -u MTR_REQUIRE_TELEMETRY_KEY MTR_CHANNEL=release "$SCRIPT" "$WORK/Info.plist" 2>&1 >/dev/null); then
    check "release without a key goes on by default" "exit 0" "exit 0"
else
    check "release without a key goes on by default" "exit 0" "exit 1"
fi
check "release without a key: one warning line" "1" "$(grep -c '^telemetry-plist.sh: warning: ' <<< "$WARN" || true)"
check "release without a key: no key in the plist" "no" "$(has_key)"
fresh
if env -u MTR_HONEYCOMB_INGEST_KEY MTR_REQUIRE_TELEMETRY_KEY=1 MTR_CHANNEL=release "$SCRIPT" "$WORK/Info.plist" >/dev/null 2>&1; then
    check "release without a key stops with MTR_REQUIRE_TELEMETRY_KEY=1" "exit 1" "exit 0"
else
    check "release without a key stops with MTR_REQUIRE_TELEMETRY_KEY=1" "exit 1" "exit 1"
fi

# A key left from an earlier run is taken out when the next build has none.
fresh
MTR_HONEYCOMB_INGEST_KEY="$DUMMY" "$SCRIPT" "$WORK/Info.plist" >/dev/null
env -u MTR_HONEYCOMB_INGEST_KEY "$SCRIPT" "$WORK/Info.plist" >/dev/null
check "a rebuild without the key removes it" "no" "$(has_key)"

# Unknown channel and odd characters stop.
fresh
if MTR_CHANNEL=beta "$SCRIPT" "$WORK/Info.plist" >/dev/null 2>&1; then check "unknown channel stops" "exit 1" "exit 0"
else check "unknown channel stops" "exit 1" "exit 1"; fi
if MTR_HONEYCOMB_INGEST_KEY='a"b<c' "$SCRIPT" "$WORK/Info.plist" >/dev/null 2>&1; then check "odd key characters stop" "exit 1" "exit 0"
else check "odd key characters stop" "exit 1" "exit 1"; fi

[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
