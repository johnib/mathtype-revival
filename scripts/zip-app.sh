#!/bin/bash
# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Zips the app for a release (scripts/release.sh): <app>, LICENSE and NOTICE at the top level
# (the cask's `app` stanza needs the app there).
#
# Usage: scripts/zip-app.sh <app> <zip>
#
# --norsrc: no extended attributes, so no __MACOSX/ entries in the zip (#336). macOS puts
# com.apple.provenance on each file of a local build. The signature does not need attributes:
# it is in the Mach-O files and in _CodeSignature. ditto keeps symlinks and file modes.
set -euo pipefail

APP=${1:?usage: zip-app.sh <app> <zip>}
ZIP=${2:?usage: zip-app.sh <app> <zip>}
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
rm -f "$ZIP"
ditto "$APP" "$STAGE/$(basename "$APP")"
cp "$ROOT/LICENSE" "$ROOT/NOTICE" "$STAGE/"
ditto -c -k --norsrc "$STAGE" "$ZIP"
