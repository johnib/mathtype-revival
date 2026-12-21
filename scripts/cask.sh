#!/bin/bash
# Point Casks/mathtype-revival.rb at a GitHub release: sets version, sha256 and asset_id from
# the release's zip asset (needs gh, logged in). Usage: scripts/cask.sh [tag] (default v<VERSION>
# from scripts/bundle.sh). Copy the result into the tap repo (docs/install.md, "Releasing").
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION=$(sed -n 's/^VERSION=\(.*\)$/\1/p' scripts/bundle.sh)
TAG=${1:-v$VERSION}
VERSION=${TAG#v}
ZIP="MathTypeRevival-$VERSION.zip"
CASK=Casks/mathtype-revival.rb

ASSET_ID=$(gh api "repos/{owner}/{repo}/releases/tags/$TAG" --jq ".assets[] | select(.name == \"$ZIP\") | .id")
[ -n "$ASSET_ID" ] || { echo "cask.sh: release $TAG has no asset $ZIP" >&2; exit 1; }
# The SHA-256 of the uploaded zip itself, not of a local rebuild.
SHA=$(gh api "repos/{owner}/{repo}/releases/assets/$ASSET_ID" -H "Accept: application/octet-stream" \
    | shasum -a 256 | cut -d' ' -f1)

sed -i '' -E \
    -e "s/^(  version )\".*\"/\1\"$VERSION\"/" \
    -e "s/^(  sha256 )\".*\"/\1\"$SHA\"/" \
    -e "s/^(  asset_id = )\".*\"/\1\"$ASSET_ID\"/" \
    "$CASK"
grep -E '^  (version|sha256|asset_id)' "$CASK"
