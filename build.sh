#!/bin/sh
set -eu
cd "$(dirname "$0")"
out="${1:-./build}"
tmp="$out/intermediate"
app="$out/SiriKey.app"
icons="$tmp/AppIcon.iconset"
mkdir -p "$tmp" "$icons" "$app/Contents/MacOS" "$app/Contents/Resources"
cache="${SIRIKEY_CACHE:-$tmp/ModuleCache}"
mkdir -p "$cache"
clang -fobjc-arc -fmodules -fmodules-cache-path="$cache" -c SiriState.m -o "$tmp/SiriState.o"
swiftc -O -module-cache-path "$cache" -import-objc-header SiriState.h "$tmp/SiriState.o" \
    Gesture.swift GestureTests.swift Panel.swift main.swift -o "$app/Contents/MacOS/SiriKey"
swiftc -module-cache-path "$cache" Icon.swift -o "$tmp/MakeIcon"
"$tmp/MakeIcon" "$icons"
iconutil -c icns "$icons" -o "$app/Contents/Resources/AppIcon.icns"
plutil -lint Info.plist
cp Info.plist "$app/Contents/Info.plist"
xattr -d com.apple.FinderInfo "$app" 2>/dev/null || true
codesign --force --sign - "$app"
codesign --verify --strict "$app"
"$app/Contents/MacOS/SiriKey" --test
