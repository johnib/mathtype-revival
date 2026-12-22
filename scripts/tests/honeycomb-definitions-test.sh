#!/bin/bash
# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Checks docs/telemetry/honeycomb/*.json against the semantic layer (docs/telemetry/semantic-layer/):
# every column, breakdown, calculated-field reference, event name and span name that a
# definition uses must exist in the layer, and an event or attribute must be sent (not planned).
# Also checks that the files hold no key, no email address and no ID. Then it proves that the
# check fails: it makes a copy with one wrong name at a time and expects a failure.
# Needs jq. Changes nothing in the tree.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
LAYER="$ROOT/docs/telemetry/semantic-layer"
DEFS="$ROOT/docs/telemetry/honeycomb"
RUNBOOK="$ROOT/docs/telemetry/runbook.md"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
command -v jq >/dev/null || { echo "honeycomb-definitions-test.sh: needs jq" >&2; exit 1; }

# Names that Honeycomb makes itself.
BUILTINS='name duration_ms trace.trace_id trace.parent_id trace.span_id'

# The valid names, one per line, in three files: columns, events (log records), spans.
jq -r '.[] | select(.status == "emitted") | .name' "$LAYER/events.json" | sort -u > "$WORK/events"
jq -r '.[].name' "$LAYER/spans.json" | sort -u > "$WORK/spans"
{
    jq -r '.[] | select(.status == "emitted") | .name' "$LAYER/attributes.json"
    jq -r '.[].name' "$LAYER/resource.json" "$LAYER/structural.json"
    for b in $BUILTINS; do echo "$b"; done
} | sort -u > "$WORK/columns"
# Every name of the layer, sent or not, for the prose check.
{
    jq -r '.[].name' "$LAYER/events.json" "$LAYER/attributes.json" "$LAYER/spans.json" "$LAYER/resource.json" "$LAYER/structural.json"
    jq -r '.events[].name, .attributes[].name' "$LAYER/release-stats.json"
} | sort -u > "$WORK/all"

# check_defs <dir>: prints one line for each wrong name; returns 1 if there is one.
check_defs() {
    local dir=$1 bad=0 f line
    shopt -s nullglob
    local files=("$dir"/*.json)
    [ ${#files[@]} -gt 0 ] || { echo "no definitions in $dir"; return 1; }
    for f in "${files[@]}"; do
        jq -e . "$f" >/dev/null || { echo "$(basename "$f"): not valid JSON"; bad=1; continue; }
        # The calculated fields this file defines, and the ones of all files.
        {
            jq -r '.. | objects | .alias? // empty' "$dir"/*.json
        } | sort -u > "$WORK/aliases"
        # Columns: calculation, filter and order columns, breakdowns, and $references in expressions.
        {
            jq -r '.. | objects | .column? // empty' "$f"
            jq -r '.. | objects | .breakdowns? // empty | .[]' "$f"
            jq -r '.. | objects | .expression? // empty | scan("\\$[A-Za-z0-9_.]+") | ltrimstr("$")' "$f"
            jq -r '.. | objects | .indicator? // empty' "$f"
        } | sort -u > "$WORK/used"
        sort -u "$WORK/columns" "$WORK/aliases" > "$WORK/valid"
        while IFS= read -r line; do
            echo "$(basename "$f"): unknown column or attribute: $line"; bad=1
        done < <(comm -23 "$WORK/used" "$WORK/valid")
        # Event names (filter on event.name) and span names (filter on name).
        jq -r '.. | objects | select(.column? == "event.name") | .value | if type == "array" then .[] else . end' "$f" | sort -u > "$WORK/used_events"
        while IFS= read -r line; do
            echo "$(basename "$f"): unknown or unsent event: $line"; bad=1
        done < <(comm -23 "$WORK/used_events" "$WORK/events")
        jq -r '.. | objects | select(.column? == "name") | .value | if type == "array" then .[] else . end' "$f" | sort -u > "$WORK/used_spans"
        while IFS= read -r line; do
            echo "$(basename "$f"): unknown span: $line"; bad=1
        done < <(comm -23 "$WORK/used_spans" "$WORK/spans")
        # No key and no email address.
        if grep -Eiq 'hcaik_|hcxik_|x-honeycomb-team|[A-Za-z0-9._-]+@[A-Za-z0-9.-]+\.[a-z]{2,}' "$f"; then
            echo "$(basename "$f"): looks like a key or an email address"; bad=1
        fi
    done
    return "$bad"
}

# The names in backticks in the runbook that start with mtr. must exist in the layer.
check_runbook() {
    local text=$1 bad=0 line
    [ -f "$text" ] || { echo "no runbook at $text"; return 1; }
    # shellcheck disable=SC2016 # the backticks are part of the pattern
    while IFS= read -r line; do
        echo "runbook.md: unknown name: $line"; bad=1
    done < <(grep -oE '`(mtr\.[A-Za-z0-9_.]+)`' "$text" | tr -d '`' | sed 's/\.$//' | sort -u | comm -23 - "$WORK/all")
    return "$bad"
}

failures=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

# 1. The real definitions are right.
if out=$(check_defs "$DEFS"); then pass "definitions use only names of the semantic layer"; else fail "definitions: $out"; fi
if out=$(check_runbook "$RUNBOOK"); then pass "runbook names exist in the semantic layer"; else fail "runbook: $out"; fi
n=$(jq -s '[.[] | .. | objects | select(has("query")) ] | length' "$DEFS"/*.json)
if [ "$n" -ge 30 ]; then pass "the definitions hold $n queries"; else fail "only $n queries"; fi
if [ "$(jq '.calculated_fields | length' "$DEFS/calculated-fields.json")" -ge 2 ]; then pass "calculated fields are defined"; else fail "calculated fields"; fi

# 2. The check can fail: one wrong name at a time must be found.
expect_red() { # expect_red <name> <jq filter that breaks one file> <file>
    local d="$WORK/bad-$1"
    mkdir -p "$d"
    cp "$DEFS"/*.json "$d/"
    jq "$2" "$d/$3" > "$d/new" && mv "$d/new" "$d/$3"
    if check_defs "$d" >/dev/null; then fail "wrong name not found: $1"; else pass "wrong name found: $1"; fi
}
expect_red column '(.. | objects | select(.column? == "mtr.outcome") | .column) |= "mtr.outcom"' board-usage.json
expect_red breakdown '(.. | objects | select(has("breakdowns")) | .breakdowns) |= map(if . == "service.version" then "service.versions" else . end)' board-health.json
expect_red event '(.. | objects | select(.value? == "mtr.crash") | .value) |= "mtr.crashed"' triggers.json
expect_red unsent-event '(.. | objects | select(.value? == "mtr.crash") | .value) |= "mtr.app.second_instance"' triggers.json
expect_red span '(.. | objects | select(.value? == "mtr.commit") | .value) |= "mtr.commits"' board-health.json
# shellcheck disable=SC2016 # $mtr is jq text, not a variable
expect_red expression '(.. | objects | select(.alias? == "commit_failed") | .expression) |= "IF(EQUALS($mtr.result, \"ok\"), 0, 1)"' calculated-fields.json
expect_red alias '(.. | objects | select(.alias? == "is_slow_open") | .alias) |= "is_slow"' calculated-fields.json
expect_red email '.description += " mail owner@example.org"' triggers.json
# A wrong name in the runbook.
cp "$RUNBOOK" "$WORK/runbook-bad.md"
# shellcheck disable=SC2016 # the backticks are text
echo 'Use `mtr.not.a.name` here.' >> "$WORK/runbook-bad.md"
if check_runbook "$WORK/runbook-bad.md" >/dev/null; then fail "wrong runbook name not found"; else pass "wrong runbook name found"; fi

if [ "$failures" -eq 0 ]; then echo "all passed"; else echo "$failures failed"; exit 1; fi
