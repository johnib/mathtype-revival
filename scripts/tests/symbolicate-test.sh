#!/bin/bash
# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Tests scripts/symbolicate.sh against a release-built (-O -g) fixture: its dSYM, a MetricKit
# diagnostic payload, a frame list as mtr.stack.top_frames carries it, and a dSYM of another
# build (UUID mismatch). Builds into a temporary directory; changes nothing in the tree.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
failures=0
expect() { # expect <name> <needle> <text>
    if grep -qF -- "$2" <<< "$3"; then echo "ok   $1"; else echo "FAIL $1: no \"$2\" in:"; echo "$3"; failures=$((failures + 1)); fi
}

# The fixture binary (named as the app), its dSYM, then stripped as bundle.sh ships it.
# Compile and link apart: dsymutil reads the DWARF from the object file.
build() { # build <dir> [swiftc flags]
    local dir=$1
    shift
    mkdir -p "$dir"
    xcrun swiftc -O -g "$@" -module-name crash -c "$ROOT/scripts/tests/fixtures/crash.swift" -o "$dir/crash.o"
    xcrun swiftc "$dir/crash.o" -o "$dir/MathTypeRevival"
    dsymutil "$dir/MathTypeRevival" -o "$dir/MathTypeRevival.dSYM"
}
build "$WORK"
BIN="$WORK/MathTypeRevival"
strip -S "$BIN"
UUID=$(dwarfdump --uuid "$BIN" | awk '{print $2}')

# The frame: a few bytes into deepFrame, as an offset into the __TEXT segment.
SYMBOL=$(nm "$BIN" | awk '/deepFrame/ && $2 ~ /^[Tt]$/ {print $1; exit}')
[ -n "$SYMBOL" ] || { echo "FAIL: no deepFrame symbol in the fixture"; exit 1; }
TEXT=$(otool -l "$BIN" | awk '/segname __TEXT$/ {getline; print $2; exit}')
OFFSET=$(( 0x$SYMBOL - TEXT + 4 ))

cat > "$WORK/metrickit.json" <<JSON
{"callStackTree": {"callStackPerThread": true, "callStacks": [{"threadAttributed": true,
  "callStackRootFrames": [{"binaryUUID": "$UUID", "offsetIntoBinaryTextSegment": $OFFSET,
    "binaryName": "MathTypeRevival", "address": 1234, "sampleCount": 1,
    "subFrames": [{"binaryUUID": "00000000-0000-0000-0000-000000000000",
      "offsetIntoBinaryTextSegment": 100, "binaryName": "libswiftCore.dylib", "address": 99}]}]}]}}
JSON
OUT=$("$ROOT/scripts/symbolicate.sh" "$WORK/metrickit.json" "$WORK/MathTypeRevival.dSYM"); echo "$OUT"
expect "MetricKit payload: function" "deepFrame" "$OUT"
expect "MetricKit payload: file and line" "crash.swift:" "$OUT"
expect "MetricKit payload: other images as they are" "libswiftCore.dylib +100" "$OUT"

# The JSON of a macOS 27 DiagnosticReport, as the app keeps it (#509): other keys, names in a table.
cat > "$WORK/report27.json" <<JSON
{"crashDiagnostic": {"callStackTree": {"callStackPerThread": true,
  "binaryInfo": [{"uuid": "$UUID", "name": "MathTypeRevival"},
                 {"uuid": "00000000-0000-0000-0000-000000000000", "name": "libswiftCore.dylib"}],
  "callStackThreads": [{"threadAttributed": true,
    "rootFrames": [{"binaryUUID": "$UUID", "offsetIntoBinaryTextSegment": $OFFSET, "address": 1234, "sampleCount": 1,
      "subFrames": [{"binaryUUID": "00000000-0000-0000-0000-000000000000",
        "offsetIntoBinaryTextSegment": 100, "address": 99, "subFrames": []}]}]}]}}}
JSON
OUT=$("$ROOT/scripts/symbolicate.sh" "$WORK/report27.json" "$WORK/MathTypeRevival.dSYM" 2>&1 || true)
expect "macOS 27 report: file and line" "crash.swift:" "$OUT"
expect "macOS 27 report: other images as they are" "libswiftCore.dylib +100" "$OUT"

# A Honeycomb event (or a saved payload) with mtr.stack.top_frames: "<image>+0x<offset>".
printf '{"mtr.stack.top_frames": ["MathTypeRevival+0x%x", "libsystem_c.dylib+0x10"]}\n' "$OFFSET" > "$WORK/event.json"
OUT=$("$ROOT/scripts/symbolicate.sh" "$WORK/event.json" "$WORK/MathTypeRevival.dSYM")
expect "event attribute: file and line" "crash.swift:" "$OUT"
expect "event attribute: other images as they are" "libsystem_c.dylib +16" "$OUT"

# As the app sends them (#323): the image is the binary's UUID.
printf '{"mtr.stack.top_frames": ["%s+0x%x"]}\n' "$UUID" "$OFFSET" > "$WORK/event-uuid.json"
OUT=$("$ROOT/scripts/symbolicate.sh" "$WORK/event-uuid.json" "$WORK/MathTypeRevival.dSYM")
expect "event attribute with the image UUID: file and line" "crash.swift:" "$OUT"

# The same frames as plain lines.
printf 'MathTypeRevival+0x%x\n' "$OFFSET" > "$WORK/frames.txt"
OUT=$("$ROOT/scripts/symbolicate.sh" "$WORK/frames.txt" "$WORK/MathTypeRevival.dSYM")
expect "plain frames: file and line" "crash.swift:" "$OUT"

# A dSYM from another build: the UUIDs differ, so the frame is not looked up.
build "$WORK/other" -DOTHER
OUT=$("$ROOT/scripts/symbolicate.sh" "$WORK/metrickit.json" "$WORK/other/MathTypeRevival.dSYM" 2>&1 || true)
expect "UUID mismatch is reported" "UUID mismatch" "$OUT"

[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
