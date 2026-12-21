#!/bin/bash
# Writes the build identity and, for a release, the telemetry key into an Info.plist (#326).
#
# Usage: scripts/telemetry-plist.sh <Info.plist>
# Environment:
#   MTR_CHANNEL               release or dev (default dev). The release workflow sets release.
#   MTR_HONEYCOMB_INGEST_KEY  the ingest key, from the protected `release` environment's secret
#                             (or the owner's .env for a dev build). Unset: no key in the plist,
#                             and the app can send nothing (forks, swift build, CI, Homebrew from
#                             source).
#   MTR_REQUIRE_TELEMETRY_KEY 1: a release channel with no key stops the build. Default off (until
#                             the Honeycomb key exists, #307): such a release prints one warning
#                             and ships with telemetry off. The release workflow sets it to 1
#                             once #307 is done.
# The key is never printed, never on a command line (ps would show it): it reaches PlistBuddy
# through a temporary file.
set -euo pipefail
{ set +x; } 2>/dev/null

PLIST=${1:?usage: telemetry-plist.sh <Info.plist>}
[ -f "$PLIST" ] || { echo "telemetry-plist.sh: no $PLIST" >&2; exit 1; }
CHANNEL=${MTR_CHANNEL:-dev}
case "$CHANNEL" in
    release | dev) ;;
    *) echo "telemetry-plist.sh: MTR_CHANNEL must be release or dev" >&2; exit 1 ;;
esac

COMMIT=$(git -C "$(dirname "$0")/.." rev-parse --short HEAD 2>/dev/null || echo unknown)
plutil -replace MTRGitCommit -string "$COMMIT" "$PLIST"
plutil -replace MTRChannel -string "$CHANNEL" "$PLIST"
plutil -remove MTRHoneycombIngestKey "$PLIST" >/dev/null 2>&1 || true

if [ -z "${MTR_HONEYCOMB_INGEST_KEY:-}" ]; then
    if [ "$CHANNEL" = release ] && [ "${MTR_REQUIRE_TELEMETRY_KEY:-0}" = 1 ]; then
        echo "telemetry-plist.sh: a release build needs MTR_HONEYCOMB_INGEST_KEY (MTR_REQUIRE_TELEMETRY_KEY=1)" >&2
        exit 1
    fi
    if [ "$CHANNEL" = release ]; then
        echo "telemetry-plist.sh: warning: release build with no telemetry key: it ships with telemetry off" >&2
    else
        echo "telemetry-plist.sh: no telemetry key (channel $CHANNEL): this build sends nothing"
    fi
    exit 0
fi
case "$MTR_HONEYCOMB_INGEST_KEY" in
    *[!A-Za-z0-9_-]*) echo "telemetry-plist.sh: MTR_HONEYCOMB_INGEST_KEY has unexpected characters" >&2; exit 1 ;;
esac

KEYFILE=$(mktemp)
trap 'rm -f "$KEYFILE"' EXIT
chmod 600 "$KEYFILE"
# printf is a shell builtin: the key is not on any command line.
printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict><key>MTRHoneycombIngestKey</key><string>%s</string></dict></plist>\n' \
    "$MTR_HONEYCOMB_INGEST_KEY" > "$KEYFILE"
/usr/libexec/PlistBuddy -c "Merge $KEYFILE" "$PLIST" >/dev/null
echo "telemetry-plist.sh: telemetry key written (channel $CHANNEL; value not shown)"
