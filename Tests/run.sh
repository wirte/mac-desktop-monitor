#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
clang -O2 -Wall -Wextra -c Sources/Readings.c -o build/Readings.o
clang -O2 -Wall -Wextra Tests/sensors.c build/Readings.o -framework IOKit -framework CoreFoundation \
    -framework SystemConfiguration -o build/sensors
build/sensors
swiftc -swift-version 5 -import-objc-header Sources/Readings.h -framework IOKit -framework SystemConfiguration \
    Sources/Sampler.swift Sources/Battery.swift Tests/ModelTests.swift build/Readings.o -o build/modeltests
build/modeltests
