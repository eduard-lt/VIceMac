#!/bin/bash
# Builds VIceMac.app into /Applications. Needs only Apple's command line tools.
set -euo pipefail
cd "$(dirname "$0")"
app="${1:-/Applications/VIceMac.app}"
# On a Mac with several Xcodes this project uses 26.1.1. Elsewhere the selected tools are taken.
pinned=/Applications/Xcode-26.1.1.app/Contents/Developer
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d "$pinned" ]; then export DEVELOPER_DIR=$pinned; fi
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
# The command line tools' macOS 27 SDK lacks SwiftUI's macro plugin (only the full Xcode has it), so use the 26 one there.
sdk=()
for s in "$(xcode-select -p)"/SDKs/MacOSX26*.sdk; do [ -d "$s" ] && sdk=(-sdk "$s"); done
swiftc ${sdk[@]+"${sdk[@]}"} -swift-version 5 -parse-as-library -O -target arm64-apple-macosx15.0 Sources/*.swift -o "$work/VIceMac"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swift icon.swift "$work/icon.iconset"
iconutil -c icns "$work/icon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
cp Info.plist "$app/Contents/Info.plist"
cp LICENSE-THIRD-PARTY "$app/Contents/Resources/"
mv -f "$work/VIceMac" "$app/Contents/MacOS/VIceMac"
# An icon chosen in the app can't be signed. The app puts it back when it opens.
rm -f "$app/Icon"$'\r'; xattr -d com.apple.FinderInfo "$app" 2>/dev/null || true
codesign --force --sign - "$app"
echo "Built $app"
