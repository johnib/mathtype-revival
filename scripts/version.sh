#!/bin/bash
# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Prints the release version: ReleaseVersion.version in Sources/MathCore/Version.swift, the one
# place it is set (the app's Info.plist, mtr --version, the zip name and the cask all use it).
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION=$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' Sources/MathCore/Version.swift)
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "version.sh: no x.y.z version in Sources/MathCore/Version.swift" >&2; exit 1; }
echo "$VERSION"
