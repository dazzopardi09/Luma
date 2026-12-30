#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
ulimit -c 0
mkdir -p .build/tests
xcrun --sdk macosx swiftc -DLOCAL_COMPANION_TEST -swift-version 5 -parse-as-library App/{Plex,Library49,Navigation,Discovery,Shelves,Streaming,TitleActions,WatchState,WatchChoices,ShieldWire,ShieldRemote,HandoffPolicy,HandoffFlow,HandoffNetwork,DirectCompanion,Transport}.swift Tests/NextCheck.swift -o .build/tests/next-check
.build/tests/next-check
