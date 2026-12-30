#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/tests
ulimit -c 0
xcrun --sdk macosx swiftc -swift-version 5 -parse-as-library App/NavigationSound.swift Tests/FocusCheck.swift -o .build/tests/focus-tests
.build/tests/focus-tests
