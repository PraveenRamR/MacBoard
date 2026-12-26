#!/bin/bash
# Builds MacBoard.app and MacBoard.dmg from MacBoard.swift.
# Usage: keep both files in one folder, then run:  bash build_dmg.sh
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${VERSION:-0.3.0}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
APP="$WORK/dmg/MacBoard.app"
mkdir -p "$APP/Contents/MacOS"

compile() {
  swiftc -O -target "$1-apple-macos11.0" MacBoard.swift -o "$WORK/bin-$1"
}

NATIVE="$(uname -m)"                      # arm64 (Apple silicon) or x86_64 (Intel)
if [ "$NATIVE" = "arm64" ]; then OTHER="x86_64"; else OTHER="arm64"; fi

echo "Compiling for this Mac ($NATIVE)..."
compile "$NATIVE"
BINARIES=("$WORK/bin-$NATIVE")

# The other architecture is optional: Command Line Tools alone may not be able to build it.
echo "Compiling for $OTHER..."
if compile "$OTHER" 2> "$WORK/other.log"; then
  BINARIES+=("$WORK/bin-$OTHER")
  BUILT="$NATIVE and $OTHER"
else
  echo "Skipped $OTHER: these developer tools cannot build it."
  BUILT="$NATIVE only"
fi
lipo -create "${BINARIES[@]}" -output "$APP/Contents/MacOS/MacBoard"

# Turn images/icon.png into the app icon.
mkdir -p "$APP/Contents/Resources" "$WORK/icon.iconset"
for SIZE in 16 32 128 256 512; do
  sips -z $SIZE $SIZE images/icon.png --out "$WORK/icon.iconset/icon_${SIZE}x${SIZE}.png" >/dev/null
  DOUBLE=$((SIZE * 2))
  sips -z $DOUBLE $DOUBLE images/icon.png --out "$WORK/icon.iconset/icon_${SIZE}x${SIZE}@2x.png" >/dev/null
done
iconutil -c icns "$WORK/icon.iconset" -o "$APP/Contents/Resources/MacBoard.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>MacBoard</string>
  <key>CFBundleIdentifier</key><string>com.praveenramr.macboard</string>
  <key>CFBundleName</key><string>MacBoard</string>
  <key>CFBundleIconFile</key><string>MacBoard</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>11.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

# Sign with the same certificate every time, so macOS keeps the Accessibility permission
# across updates. Without that certificate, fall back to an ad-hoc signature.
IDENTITY="MacBoard Signing"
if security find-certificate -c "$IDENTITY" >/dev/null 2>&1; then
  echo "Signing with \"$IDENTITY\"..."
  codesign --force --sign "$IDENTITY" "$APP"
else
  echo "No \"$IDENTITY\" certificate found: using an ad-hoc signature."
  codesign --force --sign - "$APP"
fi

ln -s /Applications "$WORK/dmg/Applications"
hdiutil create -volname MacBoard -srcfolder "$WORK/dmg" -ov -format UDZO MacBoard.dmg
echo "Done: $(pwd)/MacBoard.dmg (built for $BUILT)"
