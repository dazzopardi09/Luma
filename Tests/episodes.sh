#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/tests
ulimit -c 0
# Redirect Plex reads to the isolated session and Discover to a fixture. Keep real
# remote event dispatch, history, playback decisions and navigation intact.
grep -Fq 'api=PlexAPI(s);' App/Catalog.swift
sed 's/api=PlexAPI(s);/api=PlexAPI(s,mock:EpisodeServer.session());/' App/Catalog.swift > .build/tests/EpisodeCatalog.swift
grep -Fq 'let cloud=Discover(api:api)' App/StreamingFlow.swift
sed 's/Discover(api:api)/FixtureDiscover()/g' App/StreamingFlow.swift > .build/tests/TestStreamingFlow.swift
xcrun --sdk macosx swiftc -DLOCAL_COMPANION_TEST -swift-version 5 -parse-as-library App/{SoftwareUpdate,Plex,ListSync,Recommendations,AskLuma,PlanAccess,PlanAPI,Claude,Trakt,Library49,Navigation,Discovery,Shelves,Streaming,StreamingTabs,TitleActions,WatchState,LibraryActions,WatchChoices,ShieldWire,ShieldRemote,HandoffPolicy,HandoffFlow,HandoffNetwork,DirectCompanion,Transport,LibraryRepair,NavigationSound,Trailers,Sports,PlexSportStream,SportRecorder}.swift .build/tests/EpisodeCatalog.swift .build/tests/TestStreamingFlow.swift Tests/EpisodeCheck.swift Tests/LibraryActionsCheck.swift Tests/ListChecks.swift Tests/StreamingNavigation.swift Tests/AskCheck.swift Tests/PicksCheck.swift Tests/TraktCheck.swift -o .build/tests/episode-check
.build/tests/episode-check
