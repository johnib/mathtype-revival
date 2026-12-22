#!/bin/bash
# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Points Casks/mathtype-revival.rb at a GitHub release: writes version and sha256.
#
# Usage: scripts/cask.sh v<version> [zip]
#   zip   the release zip on disk (the release workflow gives build/MathTypeRevival-<version>.zip).
#         Not given: the script downloads the release asset from the public release URL.
# The release workflow runs this script and pushes the result to johnib/homebrew-tap
# (docs/releasing.md).
set -euo pipefail

cd "$(dirname "$0")/.."

stop() { echo "cask.sh: $1" >&2; exit 1; }

TAG=${1:?usage: scripts/cask.sh v<version> [zip]}
[[ "$TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || stop "tag $TAG is not v<x.y.z>"
VERSION=${TAG#v}
ZIP_NAME="MathTypeRevival-$VERSION.zip"
CASK=Casks/mathtype-revival.rb

if [ $# -ge 2 ]; then
    ZIP=$2
    [ -f "$ZIP" ] || stop "no zip at $ZIP"
    [ "$(basename "$ZIP")" = "$ZIP_NAME" ] || stop "zip $ZIP is not $ZIP_NAME"
    SHA=$(shasum -a 256 "$ZIP" | cut -d' ' -f1)
else
    # The SHA-256 of the published asset itself, at the URL the cask uses.
    URL="https://github.com/johnib/mathtype-revival/releases/download/$TAG/$ZIP_NAME"
    TMP=$(mktemp -d)
    trap 'rm -rf "$TMP"' EXIT
    curl -fsSL --retry 3 -o "$TMP/$ZIP_NAME" "$URL" || stop "cannot download $URL"
    SHA=$(shasum -a 256 "$TMP/$ZIP_NAME" | cut -d' ' -f1)
fi
[[ "$SHA" =~ ^[0-9a-f]{64}$ ]] || stop "no sha256"

sed -i '' -E \
    -e "s/^(  version )\".*\"/\1\"$VERSION\"/" \
    -e "s/^(  sha256 )\".*\"/\1\"$SHA\"/" \
    "$CASK"
grep -qF "  version \"$VERSION\"" "$CASK" || stop "cannot write version into $CASK"
grep -qF "  sha256 \"$SHA\"" "$CASK" || stop "cannot write sha256 into $CASK"
grep -E '^  (version|sha256) ' "$CASK"
