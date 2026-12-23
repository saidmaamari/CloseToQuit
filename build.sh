#!/bin/zsh
# Builds CloseToQuit.app into ~/Applications. No admin rights, no network.
# Needs the Xcode Command Line Tools (xcode-select --install).
set -euo pipefail
cd "${0:A:h}"
APP="${APP:-$HOME/Applications/CloseToQuit.app}"
mkdir -p "${APP:h}"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
swiftc -O -swift-version 5 main.swift -o "$APP/Contents/MacOS/CloseToQuit"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.closetoquit</string>
  <key>CFBundleName</key><string>CloseToQuit</string>
  <key>CFBundleExecutable</key><string>CloseToQuit</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
xattr -cr "$APP"; codesign --force --sign - --identifier local.closetoquit "$APP"
echo "built $APP"
