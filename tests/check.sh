#!/bin/bash
# Quick checks: tests/check.sh. With "install", "update", "arm64" or "redstone" it runs the real thing in the folder VICEMAC_WINMAC names.
set -euo pipefail
cd "$(dirname "$0")/.."
pinned=/Applications/Xcode-26.1.1.app/Contents/Developer
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d "$pinned" ]; then export DEVELOPER_DIR=$pinned; fi
bin=$(mktemp -d); trap 'rm -rf "$bin"' EXIT
swiftc -swift-version 5 -parse-as-library -target arm64-apple-macosx15.0 Sources/Model.swift Sources/Folders.swift Sources/Extras.swift Sources/Menu.swift Sources/Neighbours.swift Sources/Screen.swift Sources/Installer.swift Sources/Knobs.swift Sources/Keys.swift Sources/Mods.swift Sources/World.swift Sources/SwitchPad.swift Sources/PadPlugin.swift Sources/SaveImport.swift Sources/Profiles.swift Sources/Crash.swift Sources/Storage.swift Sources/Florida.swift Sources/Benchmark.swift Sources/Sessions.swift tests/check.swift -o "$bin/check"
"$bin/check" "$@"
