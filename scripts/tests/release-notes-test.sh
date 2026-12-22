#!/bin/bash
# Tests scripts/release-notes.sh, and that the README and the cask have the same trademark
# notice (#274). Exit 0 when every case passes.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
failures=0
has() { # has <name> <text> <part>
    if grep -qF -- "$3" <<< "$2"; then echo "ok   $1"; else echo "FAIL $1: no \"$3\""; failures=$((failures + 1)); fi
}
hasnt() { # hasnt <name> <text> <part>
    if grep -qF -- "$3" <<< "$2"; then echo "FAIL $1: \"$3\" is there"; failures=$((failures + 1)); else echo "ok   $1"; fi
}
one_line() { tr -s '[:space:]' ' ' < "$1"; }

printf '\n### Fixed\n\n- A made-up fix.\n' > "$WORK/changes.md"
echo "MathTypeRevival 00000000-0000-0000-0000-000000000000" > "$WORK/uuids"
TRADEMARK="MathType is a trademark of WIRIS. This project is not connected with, or endorsed by, WIRIS or Design Science."

NOTES=$("$ROOT/scripts/release-notes.sh" local "$WORK/changes.md" "$WORK/uuids")
has "the changes" "$NOTES" "- A made-up fix."
has "the trademark notice" "$NOTES" "$TRADEMARK"
has "the dSYM UUIDs" "$NOTES" "00000000-0000-0000-0000-000000000000"
hasnt "no warning for a signed build" "$NOTES" "ad-hoc"
hasnt "only the paragraph on MathType" "$NOTES" "Apple Inc."
has "a warning for an ad-hoc build" "$("$ROOT/scripts/release-notes.sh" ad-hoc "$WORK/changes.md" "$WORK/uuids")" "ad-hoc signature"
has "README.md has the notice" "$(one_line "$ROOT/README.md")" "$TRADEMARK"
has "the cask has the notice" "$(one_line "$ROOT/Casks/mathtype-revival.rb")" "$TRADEMARK"
has "the release workflow uses the script" "$(cat "$ROOT/.github/workflows/release.yml")" "scripts/release-notes.sh "

[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
