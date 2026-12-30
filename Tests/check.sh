#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
source Scripts/environment.sh
: "${MOVIE:?Set MOVIE to a suitable test fixture}" "${STICK:?Set STICK to a suitable test fixture}"
test -r "$MOVIE" && test -r "$STICK"
unset LUMA_ABRUPT LUMA_RENDER
xcrun --sdk macosx swiftc -parse-as-library -module-cache-path "$SWIFT_MODULECACHE_PATH" Tests/ReadLayout.swift -o .build/tests/read 2>.build/tests/read.log || { head -15 .build/tests/read.log; exit 1; }
python3 -B Tests/mux.py render:0 render:3160 render:603 native:880 base:600 compat:600
