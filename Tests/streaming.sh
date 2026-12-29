#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p Local
ulimit -c 0
xcrun --sdk macosx swiftc -swift-version 5 -parse-as-library App/{Plex,Library49,Streaming,Discovery,Navigation}.swift Tests/StreamingCheck.swift -o Local/streaming-check
Local/streaming-check
