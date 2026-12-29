#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
ulimit -c 0
mkdir -p Local
xcrun --sdk macosx swiftc -DLOCAL_COMPANION_TEST -swift-version 5 -parse-as-library App/{Plex,Library49,Navigation,Discovery,Shelves,Streaming,TitleActions,WatchState,WatchChoices,ShieldWire,ShieldRemote,HandoffPolicy,HandoffFlow,HandoffNetwork,DirectCompanion,Transport,Sports,PlexSportStream,SportPlayback}.swift Tests/SportsCheck.swift -o Local/sports-check
Local/sports-check
