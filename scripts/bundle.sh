#!/bin/bash
# Release build -> build/MathTypeRevival.app (menu bar app), with the mtr CLI in
# Contents/MacOS/mtr and its man page and completions in Contents/Resources (the cask links
# them).
# Signing: DEVELOPER_ID if set (a public release, see scripts/release.sh); else the identity
# "MathType Revival Local Signing" if the keychain has it (see README); else ad-hoc.
# Accessibility permission follows a stable signature, so with the local identity the
# permission stays across rebuilds; an ad-hoc build must be allowed again each time (#26).
set -euo pipefail

cd "$(dirname "$0")/.."

PRODUCT=MathTypeRevival
BUNDLE_ID=com.example.mathtyperevival
VERSION=$(scripts/version.sh)
# CFBundleVersion: a build number that only goes up (the commit count), unless BUILD_NUMBER is set.
BUILD_NUMBER=${BUILD_NUMBER:-$(git rev-list --count HEAD)}
[[ "$BUILD_NUMBER" =~ ^[0-9]+$ ]] || { echo "bundle.sh: BUILD_NUMBER must be a whole number" >&2; exit 1; }
# The display name lives in one place: AppInfo.name in Sources/EditorUI/AppInfo.swift.
APP_NAME=$(sed -n 's/.*static let name = "\(.*\)".*/\1/p' Sources/EditorUI/AppInfo.swift)
[ -n "$APP_NAME" ] || { echo "bundle.sh: cannot read AppInfo.name" >&2; exit 1; }

# Not a pipe into grep -q: with pipefail, grep's early exit can fail `security` (SIGPIPE).
if [ -n "${DEVELOPER_ID:-}" ]; then
    grep -qF "\"$DEVELOPER_ID\"" <<< "$(security find-identity -v -p codesigning)" \
        || { echo "bundle.sh: DEVELOPER_ID \"$DEVELOPER_ID\" is not a valid signing identity in the keychain" >&2; exit 1; }
fi

swift build -c release --product "$PRODUCT"
swift build -c release --product mtr
BIN_DIR="$(swift build -c release --show-bin-path)"

APP="build/$PRODUCT.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$PRODUCT" "$APP/Contents/MacOS/$PRODUCT"
cp "$BIN_DIR/mtr" "$APP/Contents/MacOS/mtr"
# mtr's man page and shell completions (the cask links them; see share/).
cp share/man/man1/mtr.1 share/completions/_mtr share/completions/mtr.bash "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>$PRODUCT</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>$APP_NAME</string>
    <key>CFBundleDisplayName</key><string>$APP_NAME</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

plutil -lint "$APP/Contents/Info.plist" >/dev/null
# The nested mtr is signed first, then the app around it.
sign() { codesign --force "$@" "$APP/Contents/MacOS/mtr" && codesign --force "$@" "$APP"; }
LOCAL_IDENTITY="MathType Revival Local Signing"
if [ -n "${DEVELOPER_ID:-}" ]; then
    # A public release (scripts/release.sh): Developer ID, hardened runtime, secure timestamp.
    sign --sign "$DEVELOPER_ID" --options runtime --timestamp
    echo "signed with \"$DEVELOPER_ID\" (hardened runtime)"
elif grep -qF "\"$LOCAL_IDENTITY\"" <<< "$(security find-identity -p codesigning)"; then
    sign --sign "$LOCAL_IDENTITY" --timestamp=none
    echo "signed with \"$LOCAL_IDENTITY\""
else
    sign --sign - --timestamp=none
    echo "signed ad-hoc (no \"$LOCAL_IDENTITY\" identity; Accessibility must be allowed again after each build)"
fi
codesign --verify --strict --deep "$APP"
echo "built $APP ($APP_NAME $VERSION, build $BUILD_NUMBER)"
