#!/bin/bash
# Release build -> build/MathTypeRevival.app (menu bar app).
# Signing: the identity "MathType Revival Local Signing" if the keychain has it (see CONTRIBUTING.md),
# else ad-hoc. Accessibility permission follows a stable signature, so with the local identity
# the permission stays across rebuilds; an ad-hoc build must be allowed again each time (#26).
set -euo pipefail

cd "$(dirname "$0")/.."

PRODUCT=MathTypeRevival
BUNDLE_ID=com.example.mathtyperevival
VERSION=0.1.0
# The display name lives in one place: AppInfo.name in Sources/EditorUI/AppInfo.swift.
APP_NAME=$(sed -n 's/.*static let name = "\(.*\)".*/\1/p' Sources/EditorUI/AppInfo.swift)
[ -n "$APP_NAME" ] || { echo "bundle.sh: cannot read AppInfo.name" >&2; exit 1; }
# The copyright line lives in one place: LICENSE.
COPYRIGHT=$(sed -n 's/^\(Copyright (c) .*\)$/\1/p' LICENSE | head -1)
[ -n "$COPYRIGHT" ] || { echo "bundle.sh: cannot read the copyright line from LICENSE" >&2; exit 1; }

swift build -c release --product "$PRODUCT"
BIN="$(swift build -c release --show-bin-path)/$PRODUCT"

APP="build/$PRODUCT.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$PRODUCT"
cp LICENSE NOTICE "$APP/Contents/Resources/"
# The app icon, from the icon the code draws (StatusIcon.appIcon): one source (#279).
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET"
"$BIN" --write-iconset "$ICONSET"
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
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>$COPYRIGHT</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

plutil -lint "$APP/Contents/Info.plist" >/dev/null
SIGN_IDENTITY="MathType Revival Local Signing"
if security find-identity -p codesigning | grep -qF "\"$SIGN_IDENTITY\""; then
    codesign --force --sign "$SIGN_IDENTITY" --timestamp=none "$APP"
    echo "signed with \"$SIGN_IDENTITY\""
else
    codesign --force --sign - --timestamp=none "$APP"
    echo "signed ad-hoc (no \"$SIGN_IDENTITY\" identity; Accessibility must be allowed again after each build)"
fi
codesign --verify --strict "$APP"
echo "built $APP ($APP_NAME $VERSION)"
