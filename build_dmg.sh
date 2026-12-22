#!/bin/bash
# Builds MacBoard.app and MacBoard.dmg from MacBoard.swift.
# Usage: keep both files in one folder, then run:  bash build_dmg.sh
set -euo pipefail
cd "$(dirname "$0")"

VERSION="0.1.0"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
APP="$WORK/dmg/MacBoard.app"
mkdir -p "$APP/Contents/MacOS"

echo "Compiling for Apple silicon and Intel..."
for ARCH in arm64 x86_64; do
  swiftc -O -target "$ARCH-apple-macos11.0" MacBoard.swift -o "$WORK/bin-$ARCH"
done
lipo -create "$WORK/bin-arm64" "$WORK/bin-x86_64" -output "$APP/Contents/MacOS/MacBoard"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>MacBoard</string>
  <key>CFBundleIdentifier</key><string>com.praveenramr.macboard</string>
  <key>CFBundleName</key><string>MacBoard</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>11.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

# Ad-hoc signature: enough for your own Mac, not for trouble-free sharing.
codesign --force --sign - "$APP"

ln -s /Applications "$WORK/dmg/Applications"
hdiutil create -volname MacBoard -srcfolder "$WORK/dmg" -ov -format UDZO MacBoard.dmg
echo "Done: $(pwd)/MacBoard.dmg"
