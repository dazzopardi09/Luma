#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/tests
ulimit -c 0
xcrun --sdk macosx swiftc -DLOCAL_COMPANION_TEST -swift-version 5 -parse-as-library App/{Plex,Library49,Navigation,Discovery,Streaming,TitleActions,FocusLabels,WatchState,LibraryActions}.swift Tests/WatchCheck.swift -o .build/tests/watch-check
.build/tests/watch-check
