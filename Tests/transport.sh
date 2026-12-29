#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p Local
ulimit -c 0
xcrun --sdk macosx swiftc -swift-version 5 -parse-as-library App/{Plex,Library49,Navigation,Discovery,Streaming,Transport,PlaybackControls}.swift Tests/TransportCheck.swift -o Local/transport-tests
Local/transport-tests
