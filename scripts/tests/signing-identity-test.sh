#!/bin/bash
# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Tests scripts/signing-identity.sh with a stubbed `security` on the PATH. Run it from
# anywhere: scripts/tests/signing-identity-test.sh. Exit 0 when every case passes.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
STUB="$(mktemp -d)"
trap 'rm -rf "$STUB"' EXIT
failures=0

# A `security` that prints $IDENTITIES, then (with $MORE) many more lines, as a big keychain.
cat > "$STUB/security" <<'STUB'
#!/bin/bash
printf '%s\n' "${IDENTITIES:-}"
[ -z "${MORE:-}" ] || seq 1 200000
STUB
chmod +x "$STUB/security"

check() { # check <name> <expected output or "fail"> [VAR=value ...]
    local name=$1 expected=$2 got
    shift 2
    if got=$(env PATH="$STUB:$PATH" "$@" "$ROOT/scripts/signing-identity.sh" 2>/dev/null); then :; else got=fail; fi
    if [ "$got" = "$expected" ]; then echo "ok   $name"; else echo "FAIL $name: got \"$got\", expected \"$expected\""; failures=$((failures + 1)); fi
}

LOCAL='  1) ABC123 "MathType Revival Local Signing" (CSSMERR_TP_NOT_TRUSTED)'
DEVID='  1) DEF456 "Developer ID Application: Someone (TEAM123456)"'

check "no identity: ad-hoc" "-" IDENTITIES=""
check "local identity" "MathType Revival Local Signing" IDENTITIES="$LOCAL"
# #343: grep -q stopped reading early; with pipefail the pipe failed and it signed ad-hoc.
check "local identity, long security output" "MathType Revival Local Signing" IDENTITIES="$LOCAL" MORE=1
check "Developer ID in the keychain" "Developer ID Application: Someone (TEAM123456)" \
    IDENTITIES="$DEVID" DEVELOPER_ID="Developer ID Application: Someone (TEAM123456)"
check "Developer ID, long security output" "Developer ID Application: Someone (TEAM123456)" \
    IDENTITIES="$DEVID" MORE=1 DEVELOPER_ID="Developer ID Application: Someone (TEAM123456)"
check "Developer ID not in the keychain: stop" "fail" \
    IDENTITIES="$LOCAL" DEVELOPER_ID="Developer ID Application: Someone (TEAM123456)"

[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
