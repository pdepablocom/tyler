#!/bin/sh
# Builds build/Tiler.app with the command line tools alone (no Xcode needed).
# SIGN_ID names a code signing identity; without one the local certificate is used if it
# exists, and otherwise the app is signed ad hoc.
set -eu
cd "$(dirname "$0")"

APP="build/Tiler.app"
BIN="$APP/Contents/MacOS/Tiler"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Apple silicon only, optimised as one module, with unused code and local symbols removed.
swiftc -O -wmo -swift-version 5 -target arm64-apple-macos13.0 \
  -Xlinker -dead_strip -o "$BIN" Sources/*.swift
strip -x "$BIN"
cp Info.plist "$APP/Contents/Info.plist"

# The app draws its own icon, so the menu bar and the Finder show the same mark.
rm -rf build/AppIcon.iconset
"$BIN" --make-icon build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

# The local certificate keeps the same signature across builds, so macOS keeps the
# Accessibility permission. Without it the app is signed ad hoc and loses it every time.
LOCAL_ID="P de Pablo Local Signing"
if [ -z "${SIGN_ID:-}" ] && security find-identity -p codesigning | grep -q "$LOCAL_ID"; then
  SIGN_ID="$LOCAL_ID"
fi
codesign --force --sign "${SIGN_ID:--}" --identifier com.pdepablo.tiler "$APP"

"$BIN" --selftest
echo "Built $APP"
