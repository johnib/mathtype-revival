#!/bin/bash
# Release package: build/MathTypeRevival.app with mtr inside (scripts/bundle.sh), zipped into
# build/MathTypeRevival-<version>.zip with LICENSE and NOTICE beside the app, the dSYMs in
# build/MathTypeRevival-<version>.dSYM.zip, and build/SHA256SUMS. Installs and uploads nothing.
#
# Usage: scripts/release.sh [tag]
#   tag             v<version>; the script stops when it does not agree with
#                   Sources/MathCore/Version.swift. Default: $GITHUB_REF_NAME when set.
# Environment:
#   DEVELOPER_ID    "Developer ID Application: <name> (<team>)": sign with the hardened runtime,
#                   then notarize and staple. Unset: a local build (local identity or ad-hoc),
#                   not for the public.
#   NOTARY_PROFILE  notarytool keychain profile (xcrun notarytool store-credentials).
#   NOTARY_KEYCHAIN the keychain that holds NOTARY_PROFILE, when it is not the default one
#                   (the release workflow uses a temporary keychain).
#   RELEASE_PUBLIC  1: a public release. Stops unless DEVELOPER_ID and NOTARY_PROFILE are set.
set -euo pipefail

cd "$(dirname "$0")/.."

PRODUCT=MathTypeRevival
VERSION=$(scripts/version.sh)
TAG=${1:-${GITHUB_REF_NAME:-}}
stop() { echo "release.sh: $1" >&2; exit 1; }

if [ -n "$TAG" ] && [ "$TAG" != "v$VERSION" ]; then
    stop "tag $TAG does not agree with version $VERSION in Sources/MathCore/Version.swift"
fi
if [ "${RELEASE_PUBLIC:-0}" = 1 ]; then
    # A public release needs a Developer ID signature and notarization (#272).
    [ -n "${DEVELOPER_ID:-}" ] || stop "RELEASE_PUBLIC=1 needs DEVELOPER_ID (a Developer ID Application identity, #272)"
    [ -n "${NOTARY_PROFILE:-}" ] || stop "RELEASE_PUBLIC=1 needs NOTARY_PROFILE (xcrun notarytool store-credentials, #272)"
fi
if [ -n "${DEVELOPER_ID:-}" ] && [ -z "${NOTARY_PROFILE:-}" ]; then
    stop "DEVELOPER_ID is set but NOTARY_PROFILE is not: a Developer ID build must be notarized"
fi

scripts/bundle.sh

APP="build/$PRODUCT.app"
codesign --verify --strict --deep "$APP"
codesign -dvv "$APP" 2>&1 | grep -E '^(Identifier|Authority|Signature)=' || true
# The bundled mtr reports the same version as the app.
MTR_VERSION=$("$APP/Contents/MacOS/mtr" --version)
[ "$MTR_VERSION" = "mtr $VERSION" ] || stop "mtr says \"$MTR_VERSION\", expected mtr $VERSION"

ZIP="build/$PRODUCT-$VERSION.zip"
# The zip's top level: the app (the cask's `app` stanza needs it there), LICENSE and NOTICE.
# ditto keeps the bundle's symlinks, extended attributes and signature intact.
zip_app() {
    local stage="build/zip-stage"
    rm -rf "$stage" "$ZIP"
    mkdir -p "$stage"
    ditto "$APP" "$stage/$PRODUCT.app"
    cp LICENSE NOTICE "$stage/"
    ditto -c -k --sequesterRsrc "$stage" "$ZIP"
    rm -rf "$stage"
}
zip_app

if [ -n "${DEVELOPER_ID:-}" ]; then
    # Notarize the zip, staple the ticket to the app, and zip the stapled app again.
    notary_keychain=()
    [ -z "${NOTARY_KEYCHAIN:-}" ] || notary_keychain=(--keychain "$NOTARY_KEYCHAIN")
    xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" ${notary_keychain[@]+"${notary_keychain[@]}"} --wait
    xcrun stapler staple "$APP"
    xcrun stapler validate "$APP"
    spctl --assess --type execute -vv "$APP"
    zip_app
else
    echo "release.sh: not notarized (no DEVELOPER_ID): a local build, not for a public release" >&2
fi

# The dSYMs of the shipped binaries (#325), for scripts/symbolicate.sh. Their UUIDs go into
# the release notes.
DSYM_ZIP="build/$PRODUCT-$VERSION.dSYM.zip"
rm -f "$DSYM_ZIP"
ditto -c -k --sequesterRsrc build/dSYM "$DSYM_ZIP"
cp build/dSYM/UUIDS "build/$PRODUCT-$VERSION.dSYM-UUIDS.txt"

(cd build && shasum -a 256 "$(basename "$ZIP")" "$(basename "$DSYM_ZIP")" > SHA256SUMS)
echo "zip: $ZIP"
echo "dSYMs: $DSYM_ZIP"
echo "UUIDs (for the release notes):"
cat build/dSYM/UUIDS
echo "SHA256SUMS: $(cat build/SHA256SUMS)"
