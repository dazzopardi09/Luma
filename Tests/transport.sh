#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/tests
ulimit -c 0
xcrun --sdk macosx swiftc -swift-version 5 -parse-as-library App/{Plex,Library49,Navigation,Discovery,Streaming,Transport,PlaybackClock,PlaybackControls}.swift Tests/TransportCheck.swift -o .build/tests/transport-tests
.build/tests/transport-tests
