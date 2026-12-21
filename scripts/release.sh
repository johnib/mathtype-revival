#!/bin/bash
# Release package: build/MathTypeRevival.app (scripts/bundle.sh: release build, signed with
# "MathType Revival Local Signing" if the keychain has it, else ad-hoc), zipped into
# build/MathTypeRevival-<version>.zip with LICENSE and NOTICE beside the app. Prints the SHA-256
# and writes it next to the zip.
# Installs nothing: everything stays in build/.
set -euo pipefail

cd "$(dirname "$0")/.."

PRODUCT=MathTypeRevival
VERSION=$(sed -n 's/^VERSION=\(.*\)$/\1/p' scripts/bundle.sh)
[ -n "$VERSION" ] || { echo "release.sh: cannot read VERSION from scripts/bundle.sh" >&2; exit 1; }

scripts/bundle.sh

APP="build/$PRODUCT.app"
codesign --verify --strict --deep "$APP"
codesign -dvv "$APP" 2>&1 | grep -E '^(Identifier|Authority|Signature)=' || true

ZIP="build/$PRODUCT-$VERSION.zip"
rm -f "$ZIP" "$ZIP.sha256"
# The zip's top level: the app (the cask's `app` stanza needs it there), LICENSE and NOTICE.
STAGE="build/zip-stage"
rm -rf "$STAGE"
mkdir -p "$STAGE"
# ditto keeps the bundle's symlinks, extended attributes and signature intact.
ditto "$APP" "$STAGE/$PRODUCT.app"
cp LICENSE NOTICE "$STAGE/"
ditto -c -k --sequesterRsrc "$STAGE" "$ZIP"
rm -rf "$STAGE"
(cd build && shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")
echo "zip: $ZIP"
echo "sha256: $(cut -d' ' -f1 "$ZIP.sha256")"
