#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p Local
ulimit -c 0
xcrun --sdk macosx swiftc -swift-version 5 -parse-as-library App/{Plex,Library49,Navigation,Discovery,Streaming,WatchChoices,Trailers}.swift Tests/TrailerCheck.swift -o Local/trailer-check
Local/trailer-check
