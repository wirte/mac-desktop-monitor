#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
target="$HOME/Applications/桌面监控.app"
bundle_id="local.hunter.DesktopMonitor"
[[ "$(plutil -extract CFBundleIdentifier raw -o - "$target/Contents/Info.plist")" = "$bundle_id" ]] || exit 1
codesign --verify --strict "build/桌面监控.app"
swift -e 'import AppKit
for app in NSRunningApplication.runningApplications(withBundleIdentifier: "local.hunter.DesktopMonitor") {
    if !app.terminate() { exit(1) }
    let limit = Date(timeIntervalSinceNow: 4)
    while !app.isTerminated && Date() < limit { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1)) }
    if !app.isTerminated { exit(2) }
}'
ditto "build/桌面监控.app" "$target"
codesign --verify --strict "$target"
open "$target"
sleep 2
defaults read local.hunter.DesktopMonitor
pid="$(pgrep -x DesktopMonitor | head -1)"
ps -p "$pid" -o pid,command
swift Tools/window.swift "$pid"
