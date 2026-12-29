#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
ulimit -c 0
mkdir -p Local
xcrun --sdk macosx swiftc -DLOCAL_COMPANION_TEST -swift-version 5 -parse-as-library App/{Plex,Library49,Navigation,Discovery,Shelves,Streaming,TitleActions,WatchState,WatchChoices,ShieldWire,ShieldRemote,HandoffPolicy,HandoffFlow,HandoffNetwork,DirectCompanion,Transport,LibraryRepair}.swift Tests/RepairCheck.swift -o Local/repair-check
Local/repair-check
