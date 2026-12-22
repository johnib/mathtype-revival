#!/bin/bash
# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Prints the notes of a GitHub release (the release workflow): the changelog section, the
# license (#270), the trademark notice (#274) and the dSYM UUIDs.
#
# Usage: scripts/release-notes.sh <level> <changelog-section> <dsym-uuids>
#   level              the signing level of release.yml; "ad-hoc" adds a warning.
#   changelog-section  a file with the CHANGELOG.md lines of the version.
#   dsym-uuids         build/MathTypeRevival-<version>.dSYM-UUIDS.txt
set -euo pipefail

usage="usage: release-notes.sh <level> <changelog-section> <dsym-uuids>"
LEVEL=${1:?$usage}
CHANGES=${2:?$usage}
UUIDS=${3:?$usage}
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# The first paragraph under "Trademarks" in NOTICE, as one line.
TRADEMARK=$(awk '
    $0 == "Trademarks" { found = 1; next }
    !found || /^-+$/ { next }
    /^$/ { if (text != "") exit; next }
    { text = text (text == "" ? "" : " ") $0 }
    END { print text }
' "$ROOT/NOTICE")
[ -n "$TRADEMARK" ] || { echo "release-notes.sh: NOTICE has no text under Trademarks" >&2; exit 1; }

if [ "$LEVEL" = ad-hoc ]; then
    echo "> **Warning:** this build has an ad-hoc signature. After this update, allow the app again"
    echo "> in System Settings > Privacy & Security (Open Anyway) and in Accessibility."
    echo
fi
cat "$CHANGES"
echo
echo "The code is source-available under the MITNC-1.0 license (\`LICENSE\` in the zip)."
echo
echo "$TRADEMARK"
echo
echo "dSYM UUIDs (for scripts/symbolicate.sh):"
echo
echo '```'
cat "$UUIDS"
echo '```'
