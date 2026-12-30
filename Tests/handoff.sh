#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/tests
xcrun --sdk macosx swiftc -swift-version 5 -DLOCAL_COMPANION_TEST -target arm64-apple-macos15.0 -parse-as-library App/{ShieldWire,ShieldRemote,Plex,Library49,Navigation,HandoffPolicy,HandoffFlow,HandoffNetwork,DirectCompanion}.swift Tests/Handoff.swift Tests/Direct.swift Tests/Pairing.swift -o .build/tests/handoff-tests
.build/tests/handoff-tests
python3 -B Tests/pairing.py
