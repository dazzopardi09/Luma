#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/tests
ulimit -c 0
xcrun --sdk macosx swiftc -swift-version 5 -parse-as-library App/{Plex,Library49,Streaming,Discovery,Navigation}.swift Tests/StreamingCheck.swift -o .build/tests/streaming-check
.build/tests/streaming-check
