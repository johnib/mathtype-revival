#!/bin/bash
# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Release build -> build/MathTypeRevival.app (menu bar app), with the mtr CLI in
# Contents/MacOS/mtr and its man page and completions in Contents/Resources (the cask links
# them).
# Signing: DEVELOPER_ID if set (a public release, see scripts/release.sh); else the identity
# "MathType Revival Local Signing" if the keychain has it (see CONTRIBUTING.md); else ad-hoc.
# Accessibility permission follows a stable signature, so with the local identity the
# permission stays across rebuilds; an ad-hoc build must be allowed again each time (#26).
set -euo pipefail

cd "$(dirname "$0")/.."

PRODUCT=MathTypeRevival
BUNDLE_ID=dev.barazany.mathtyperevival
VERSION=$(scripts/version.sh)
# CFBundleVersion: a build number that only goes up (the commit count), unless BUILD_NUMBER is set.
BUILD_NUMBER=${BUILD_NUMBER:-$(git rev-list --count HEAD)}
[[ "$BUILD_NUMBER" =~ ^[0-9]+$ ]] || { echo "bundle.sh: BUILD_NUMBER must be a whole number" >&2; exit 1; }
# The display name lives in one place: AppInfo.name in Sources/EditorUI/AppInfo.swift.
APP_NAME=$(sed -n 's/.*static let name = "\(.*\)".*/\1/p' Sources/EditorUI/AppInfo.swift)
[ -n "$APP_NAME" ] || { echo "bundle.sh: cannot read AppInfo.name" >&2; exit 1; }
# The copyright line lives in one place: LICENSE.
COPYRIGHT=$(sed -n 's/^\(Copyright (c) .*\)$/\1/p' LICENSE | head -1)
[ -n "$COPYRIGHT" ] || { echo "bundle.sh: cannot read the copyright line from LICENSE" >&2; exit 1; }

# Before the build, so a missing Developer ID stops at once.
SIGN_IDENTITY=$(scripts/signing-identity.sh)

# -g: debug info for the dSYMs (#325), so crash frames of this build can be symbolicated.
swift build -c release -Xswiftc -g --product "$PRODUCT"
swift build -c release -Xswiftc -g --product mtr
BIN_DIR="$(swift build -c release -Xswiftc -g --show-bin-path)"

APP="build/$PRODUCT.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$PRODUCT" "$APP/Contents/MacOS/$PRODUCT"
cp "$BIN_DIR/mtr" "$APP/Contents/MacOS/mtr"
# The dSYMs of exactly these binaries (build/dSYM, zipped by release.sh). The shipped copies
# lose their debug map (build paths), which keeps the UUID the dSYM matches.
DSYM_DIR=build/dSYM
rm -rf "$DSYM_DIR"
mkdir -p "$DSYM_DIR"
for bin in "$APP/Contents/MacOS/$PRODUCT" "$APP/Contents/MacOS/mtr"; do
    name=$(basename "$bin")
    dsymutil "$BIN_DIR/$name" -o "$DSYM_DIR/$name.dSYM"
    strip -S "$bin"
    shipped=$(dwarfdump --uuid "$bin" | awk '{print $2}')
    kept=$(dwarfdump --uuid "$DSYM_DIR/$name.dSYM" | awk '{print $2}')
    [ -n "$shipped" ] && [ "$shipped" = "$kept" ] \
        || { echo "bundle.sh: $name UUID $shipped, its dSYM has $kept" >&2; exit 1; }
    echo "$name $shipped" >> "$DSYM_DIR/UUIDS"
done
cp LICENSE NOTICE "$APP/Contents/Resources/"
# The user guide, for Help inside the app (#379).
cp docs/user-guide.md "$APP/Contents/Resources/"
# mtr's man page and shell completions (the cask links them; see share/).
cp share/man/man1/mtr.1 share/completions/_mtr share/completions/mtr.bash "$APP/Contents/Resources/"
# The app icon, from the master design/icon/AppIcon.svg (#374), all sizes from 16 to 1024 px.
# Without it the app writes the icon its code draws (StatusIcon.appIcon, #279).
ICON_MASTER=design/icon/AppIcon.svg
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET"
if [ -f "$ICON_MASTER" ]; then
    "$BIN_DIR/$PRODUCT" --write-iconset "$ICONSET" --icon-source "$ICON_MASTER"
else
    echo "bundle.sh: no $ICON_MASTER, using the code-drawn icon" >&2
    "$BIN_DIR/$PRODUCT" --write-iconset "$ICONSET"
fi
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>$PRODUCT</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>$APP_NAME</string>
    <key>CFBundleDisplayName</key><string>$APP_NAME</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>$COPYRIGHT</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

# The report relay's address (#371, docs/report-relay.md). Without it, Report a Bug keeps the
# reports in its queue.
if [ -n "${MTR_REPORT_ENDPOINT:-}" ]; then
    plutil -insert MTRReportEndpoint -string "$MTR_REPORT_ENDPOINT" "$APP/Contents/Info.plist"
fi
# The build identity (git commit, channel) and, for a release, the telemetry key (#326): only
# when MTR_HONEYCOMB_INGEST_KEY is set; never printed.
scripts/telemetry-plist.sh "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null
# The nested mtr is signed first, then the app around it.
sign() { codesign --force "$@" "$APP/Contents/MacOS/mtr" && codesign --force "$@" "$APP"; }
if [ -n "${DEVELOPER_ID:-}" ]; then
    # A public release (scripts/release.sh): Developer ID, hardened runtime, secure timestamp.
    sign --sign "$SIGN_IDENTITY" --options runtime --timestamp
    echo "signed with \"$SIGN_IDENTITY\" (hardened runtime)"
elif [ "$SIGN_IDENTITY" != "-" ]; then
    sign --sign "$SIGN_IDENTITY" --timestamp=none
    echo "signed with \"$SIGN_IDENTITY\""
else
    sign --sign - --timestamp=none
    echo "signed ad-hoc (no local signing identity; Accessibility must be allowed again after each build)"
fi
codesign --verify --strict --deep "$APP"
echo "built $APP ($APP_NAME $VERSION, build $BUILD_NUMBER)"
