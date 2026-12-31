#!/bin/bash
# Offline checks. Run from any directory on a Mac with Xcode.
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/environment.sh
ulimit -c 0
xcrun --sdk macosx clang -fobjc-arc -std=gnu17 -ICore -framework Foundation Tests/RangeCheck.m -o .build/tests/range-test
.build/tests/range-test
python3 -IB Tests/PlanHelperCheck.py
python3 -IB Tests/UpdateCheck.py
python3 -IB Tests/RenewalCheck.py
xcrun --sdk macosx swiftc -DLOCAL_COMPANION_TEST -swift-version 5 -parse-as-library App/{PlanAccess,PlanAPI,Claude}.swift Tests/PlanCheck.swift -o .build/tests/plan-test
.build/tests/plan-test
for test in focus watch transport streaming trailers handoff next sports repair episodes recordings; do
    echo "== $test =="
    bash "Tests/$test.sh"
done
case "${1:-}" in
    --media)
        for tool in ffmpeg ffprobe; do
            command -v "$tool" >/dev/null || { echo "Install $tool to run the optional media checks."; exit 1; }
        done
        bash build.sh host
        bash Tests/captions54.sh
        for test in seek sync sports-player; do
            echo "== $test =="
            python3 -B "Tests/$test.py"
        done
        ;;
    "") ;;
    *) echo "Usage: bash Tests/run.sh [--media]"; exit 2 ;;
esac
