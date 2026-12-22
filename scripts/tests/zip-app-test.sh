#!/bin/bash
# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Tests scripts/zip-app.sh with a small signed app that has extended attributes (#336).
# Exit 0 when every case passes.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
failures=0
check() { # check <name> <expected> <got>
    if [ "$3" = "$2" ]; then echo "ok   $1"; else echo "FAIL $1: got \"$3\", expected \"$2\""; failures=$((failures + 1)); fi
}

APP="$WORK/Example.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp /usr/bin/true "$APP/Contents/MacOS/Example"
echo text > "$APP/Contents/Resources/file.txt"
ln -s file.txt "$APP/Contents/Resources/link.txt"
plutil -create xml1 "$APP/Contents/Info.plist"
plutil -insert CFBundleExecutable -string Example "$APP/Contents/Info.plist"
plutil -insert CFBundleIdentifier -string com.example.zip-app-test "$APP/Contents/Info.plist"
codesign --force --sign - "$APP" 2>/dev/null
xattr -w com.example.test value "$APP/Contents/Resources/file.txt"
xattr -w com.example.test value "$APP/Contents/MacOS/Example"

"$ROOT/scripts/zip-app.sh" "$APP" "$WORK/out.zip"

NAMES=$(unzip -Z1 "$WORK/out.zip")
check "no __MACOSX or ._ entries" 0 "$(grep -cE '(^|/)(__MACOSX|\._)' <<< "$NAMES" || true)"
check "the top level" "Example.app LICENSE NOTICE" "$(cut -d/ -f1 <<< "$NAMES" | sort -u | xargs)"

# ditto and unzip must both give an app with a valid signature.
mkdir "$WORK/ditto" "$WORK/unzip"
ditto -x -k "$WORK/out.zip" "$WORK/ditto"
unzip -q "$WORK/out.zip" -d "$WORK/unzip"
for tool in ditto unzip; do
    OUT="$WORK/$tool/Example.app"
    if codesign --verify --strict --deep "$OUT" 2>/dev/null; then got=valid; else got=invalid; fi
    check "$tool: the signature" valid "$got"
    check "$tool: the symlink" file.txt "$(readlink "$OUT/Contents/Resources/link.txt" || true)"
    if [ -x "$OUT/Contents/MacOS/Example" ]; then got=yes; else got=no; fi
    check "$tool: the executable bit" yes "$got"
done

[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
