#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p Local
ulimit -c 0
xcrun --sdk macosx swiftc -swift-version 5 -parse-as-library App/NavigationSound.swift Tests/FocusCheck.swift -o Local/focus-tests
Local/focus-tests
