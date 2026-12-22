#!/bin/bash
# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Puts the SPDX license line into each source file that git tracks (#295): Swift, shell and the
# JavaScript of relay/. It is the first line, or the second line after a "#!" line or the
# "swift-tools-version" line, which must stay first.
#
# Usage: scripts/spdx-headers.sh [--check]
#   --check  change nothing; list the files with no line, and exit 1 if there is one.
#
# LicenseRef-MITNC-1.0 is not on the SPDX list: its text is LICENSE, which has the same ID.
set -euo pipefail

CHECK=0
case "${1:-}" in
    "") ;;
    --check) CHECK=1 ;;
    *) echo "usage: scripts/spdx-headers.sh [--check]" >&2; exit 64 ;;
esac
cd "$(git rev-parse --show-toplevel)"

TAG="SPDX-License-Identifier: LicenseRef-MITNC-1.0"
missing=0
while IFS= read -r -d '' file; do
    case "$file" in
        *.sh) line="# $TAG" ;;
        *) line="// $TAG" ;;
    esac
    at=1
    first=$(sed -n 1p "$file")
    case "$first" in "#!"* | "// swift-tools-version"*) at=2 ;; esac
    [ "$(sed -n "${at}p" "$file")" != "$line" ] || continue
    missing=$((missing + 1))
    echo "$file"
    [ "$CHECK" = 0 ] || continue
    new=$({ [ "$at" = 1 ] || echo "$first"; echo "$line"; tail -n "+$at" "$file"; echo .; })
    # A new file and a rename: bash reads a script while it runs, and this file is in the list.
    cp -p "$file" "$file.spdx"
    printf '%s' "${new%.}" > "$file.spdx" # the "." keeps the newlines at the end of the file
    mv "$file.spdx" "$file"
done < <(git ls-files -z -- '*.swift' '*.sh' '*.js' '*.mjs')

if [ "$CHECK" = 1 ] && [ "$missing" -gt 0 ]; then
    echo "$missing files have no \"$TAG\" line: run scripts/spdx-headers.sh" >&2
    exit 1
fi
