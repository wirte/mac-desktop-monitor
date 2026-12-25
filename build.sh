#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=13.0
app="$PWD/build/桌面监控.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/Monitor.iconset
plutil -lint Info.plist
cp Info.plist "$app/Contents/Info.plist"
swift Tools/Icon.swift
iconutil -c icns build/Monitor.iconset -o "$app/Contents/Resources/Monitor.icns"
clang -O2 -Wall -Wextra -Werror -c Sources/Readings.c -o build/Readings.o
swiftc -swift-version 5 -O -whole-module-optimization -import-objc-header Sources/Readings.h \
    -framework AppKit -framework ServiceManagement -framework SystemConfiguration -framework IOKit \
    Sources/*.swift build/Readings.o -o "$app/Contents/MacOS/DesktopMonitor"
codesign --force --sign - --identifier local.hunter.DesktopMonitor "$app"
codesign --verify --strict --verbose=2 "$app"
echo "Built $app"
