#!/bin/bash
# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Prints the identity scripts/bundle.sh signs with: DEVELOPER_ID if set (it must be a valid
# identity in the keychain, else exit 1); else "MathType Revival Local Signing" if the
# keychain has it; else "-" (ad-hoc).
set -euo pipefail

LOCAL_IDENTITY="MathType Revival Local Signing"
# Not a pipe into grep -q: with pipefail, grep's early exit can fail `security` with SIGPIPE,
# and the check would say "not found" for an identity that is there (#343).
if [ -n "${DEVELOPER_ID:-}" ]; then
    grep -qF "\"$DEVELOPER_ID\"" <<< "$(security find-identity -v -p codesigning)" \
        || { echo "signing-identity.sh: DEVELOPER_ID \"$DEVELOPER_ID\" is not a valid signing identity in the keychain" >&2; exit 1; }
    echo "$DEVELOPER_ID"
elif grep -qF "\"$LOCAL_IDENTITY\"" <<< "$(security find-identity -p codesigning)"; then
    echo "$LOCAL_IDENTITY"
else
    echo "-"
fi
