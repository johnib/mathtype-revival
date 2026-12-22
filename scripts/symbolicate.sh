#!/bin/bash
# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Symbolicates stack frames of a release build with its dSYM (atos): function, file and line.
#
# Usage: scripts/symbolicate.sh <frames> <dsym>
#   frames  a MetricKit diagnostic payload or report (JSON with callStackTree, anywhere in it), a
#           Honeycomb event or saved payload (JSON with an mtr.stack.top_frames attribute: an
#           array, or a string with one frame per line), or a text file with one frame per line.
#           A frame is "<image>+0x<offset>" (offset into the image's __TEXT segment); the
#           image is a binary name or its UUID (the app sends the UUID, #323).
#   dsym    a .dSYM, a .dSYM.zip (as release.sh writes it), a directory with .dSYM bundles,
#           or a release tag (v0.2.0: downloads <App>-<version>.dSYM.zip with gh).
# Prints one line per frame. Frames of other images (system libraries) are printed as they are.
# A MetricKit frame whose binaryUUID differs from the dSYM's is not looked up: "UUID mismatch".
set -euo pipefail

[ $# -eq 2 ] || { sed -n '3,14p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 64; }
FRAMES=$1
DSYM_ARG=$2
[ -f "$FRAMES" ] || { echo "symbolicate.sh: cannot read $FRAMES" >&2; exit 1; }
for tool in jq atos dwarfdump otool; do
    command -v "$tool" >/dev/null || { echo "symbolicate.sh: needs $tool" >&2; exit 1; }
done

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# The dSYM bundles to search.
case "$DSYM_ARG" in
    v[0-9]*)
        gh release download "$DSYM_ARG" --pattern '*.dSYM.zip' --dir "$WORK/download"
        for z in "$WORK"/download/*.dSYM.zip; do ditto -x -k "$z" "$WORK/dsyms"; done ;;
    *.zip) ditto -x -k "$DSYM_ARG" "$WORK/dsyms" ;;
    *.dSYM) mkdir -p "$WORK/dsyms" && ln -s "$(cd "$DSYM_ARG" && pwd)" "$WORK/dsyms/" ;;
    *) [ -d "$DSYM_ARG" ] || { echo "symbolicate.sh: no dSYM at $DSYM_ARG" >&2; exit 1; }
       mkdir -p "$WORK/dsyms" && find "$DSYM_ARG" -maxdepth 2 -name '*.dSYM' -exec ln -s {} "$WORK/dsyms/" \; ;;
esac

# One line per DWARF file: image name, UUID, __TEXT vmaddr, path.
: > "$WORK/images"
for dwarf in "$WORK"/dsyms/*.dSYM/Contents/Resources/DWARF/*; do
    [ -f "$dwarf" ] || continue
    uuid=$(dwarfdump --uuid "$dwarf" | awk '/arm64/ {print $2; exit}')
    text=$(otool -l "$dwarf" | awk '/segname __TEXT$/ {getline; print $2; exit}')
    printf '%s\t%s\t%s\t%s\n' "$(basename "$dwarf")" "$uuid" "$text" "$dwarf" >> "$WORK/images"
done
[ -s "$WORK/images" ] || { echo "symbolicate.sh: no DWARF in $DSYM_ARG" >&2; exit 1; }

# Frames as "image<TAB>uuid<TAB>offset" (uuid "-" when the source has none).
frame_lines() {
    sed -nE 's/^[[:space:]]*"?([^"+[:space:]]+)[[:space:]]*\+[[:space:]]*(0x[0-9a-fA-F]+|[0-9]+)"?,?[[:space:]]*$/\1 \2/p' \
        | while read -r image offset; do printf '%s\t-\t%s\n' "$image" "$offset"; done
}
if jq -e . "$FRAMES" >/dev/null 2>&1; then
    if jq -e '[.. | objects | select(has("callStackTree"))] | length > 0' "$FRAMES" >/dev/null; then
        # macOS 27 (DiagnosticReport): callStackThreads and rootFrames, and the names are in binaryInfo.
        jq -r '.. | objects | select(has("callStackTree")) | .callStackTree
               | (reduce .binaryInfo[]? as $b ({}; .[$b.uuid] = $b.name)) as $names
               | (.callStacks // .callStackThreads)[] | (.callStackRootFrames // .rootFrames)[] | recurse(.subFrames[]?)
               | [(.binaryName // $names[.binaryUUID // ""] // "?"), (.binaryUUID // "-"),
                  (.offsetIntoBinaryTextSegment | tostring)] | @tsv' "$FRAMES"
    else
        jq -r '.. | objects | select(has("mtr.stack.top_frames")) | .["mtr.stack.top_frames"]
               | if type == "array" then .[] else split("\n")[] end' "$FRAMES" | frame_lines
    fi
else
    frame_lines < "$FRAMES"
fi > "$WORK/frames"
[ -s "$WORK/frames" ] || { echo "symbolicate.sh: no frames in $FRAMES" >&2; exit 1; }

mismatch=0
while IFS=$'\t' read -r image uuid offset; do
    offset=$((offset))
    # The image is a binary name, or its UUID (mtr.stack.top_frames as the app sends it, #323).
    match=$(awk -F'\t' -v n="$image" '$1 == n || $2 == toupper(n)' "$WORK/images" | head -1)
    if [ -z "$match" ]; then
        echo "$image +$offset"
        continue
    fi
    IFS=$'\t' read -r _ dsym_uuid text dwarf <<< "$match"
    if [ "$uuid" != "-" ] && [ "$(tr '[:lower:]' '[:upper:]' <<< "$uuid")" != "$dsym_uuid" ]; then
        echo "$image +$offset  (UUID mismatch: frame $uuid, dSYM $dsym_uuid)"
        mismatch=1
        continue
    fi
    printf '%s\n' "$(atos -arch arm64 -o "$dwarf" -l "$text" "$(printf '0x%x' $((text + offset)))")"
done < "$WORK/frames"
exit "$mismatch"
