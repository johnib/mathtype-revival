#!/bin/bash
# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Tests scripts/spdx-headers.sh in a small git repository, and checks that each source file of
# this repository has the SPDX line (#295). Exit 0 when every case passes.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SPDX="$ROOT/scripts/spdx-headers.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
failures=0
check() { # check <name> <expected> <got>
    if [ "$3" = "$2" ]; then echo "ok   $1"; else echo "FAIL $1: got \"$3\", expected \"$2\""; failures=$((failures + 1)); fi
}
status() { local s=0; "$@" >/dev/null 2>&1 || s=$?; echo "$s"; }
TAG="SPDX-License-Identifier: LicenseRef-MITNC-1.0"

cd "$WORK"
git init -q
printf 'import Foundation\n' > a.swift
printf '// swift-tools-version: 6.0\nimport PackageDescription\n' > Package.swift
printf '#!/bin/bash\necho hi\n\n' > run.sh
printf 'export {}' > x.mjs
printf 'text\n' > notes.md
chmod +x run.sh
git add a.swift Package.swift run.sh x.mjs notes.md
check "--check with no lines" 1 "$(status "$SPDX" --check)"
check "--check changes nothing" "import Foundation" "$(cat a.swift)"
"$SPDX" > /dev/null
check "Swift: the first line" "// $TAG|import Foundation|" "$(tr '\n' '|' < a.swift)"
check "Package.swift: after the tools version" "// swift-tools-version: 6.0|// $TAG|import PackageDescription|" "$(tr '\n' '|' < Package.swift)"
check "shell: after the shebang, the end is the same" "#!/bin/bash|# $TAG|echo hi||" "$(tr '\n' '|' < run.sh)"
check "no newline at the end stays so" "// $TAG|export {}" "$(tr '\n' '|' < x.mjs)"
check "the executable bit stays" yes "$([ -x run.sh ] && echo yes || echo no)"
check "other files stay" "text" "$(cat notes.md)"
check "--check with all lines" 0 "$(status "$SPDX" --check)"
check "a second run changes nothing" "" "$("$SPDX")"

cd "$ROOT"
check "each source file of this repository has the line" "" "$("$SPDX" --check 2>/dev/null || true)"
check "LICENSE has the same ID" 1 "$(grep -cx "$TAG" LICENSE)"

[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
