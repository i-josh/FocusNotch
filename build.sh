#!/bin/zsh
# Builds FocusNotch.app next to this script. Needs Xcode.
set -e
cd "${0:A:h}"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
SDK="$DEVELOPER_DIR/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
APP=FocusNotch.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
ditto Resources "$APP/Contents/Resources"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.focusnotch</string>
<key>CFBundleName</key><string>FocusNotch</string>
<key>CFBundleExecutable</key><string>FocusNotch</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSAppleEventsUsageDescription</key><string>FocusNotch shows what's playing and controls Spotify and Apple Music.</string>
</dict></plist>
P
xcrun swiftc -O -swift-version 5 -sdk "$SDK" -target "$(uname -m)-apple-macosx14.0" Sources/*.swift -o "$APP/Contents/MacOS/FocusNotch"
codesign --force --sign - "$APP"
echo "Built $APP"
