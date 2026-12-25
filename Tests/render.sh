#!/bin/zsh
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
clang -O2 -c Sources/Readings.c -o build/Readings.o
swiftc -swift-version 5 -import-objc-header Sources/Readings.h -framework IOKit -framework SystemConfiguration Sources/{Sampler,Battery,Dashboard,PanelSurface,ActivityAccents}.swift Tests/Render.swift build/Readings.o -o build/render
build/render
