#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source Scripts/environment.sh

case "${1:-tv}" in
  tv)
    # Local verification only. Use the Run button in Xcode to sign and install.
    results=$(mktemp -d "$PWD/.build/test-XXXXXX")
    xcodebuild -project Luma.xcodeproj -target Luma -sdk appletvos -configuration Debug \
      -resultBundlePath "$results/Build.xcresult" SYMROOT="$PWD/.build/Products" \
      OBJROOT="$PWD/.build/Intermediates" SHARED_PRECOMPS_DIR="$PWD/.build/Shared" \
      CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
    app="$PWD/.build/Products/Debug-appletvos/Luma.app"
    python3 -B Tests/Icon.py "$app"
    echo "Unsigned tvOS build: $app"
    exit 0 ;;
  host) bash Scripts/deps.sh macosx ;;
  *) echo "Usage: bash build.sh [tv|host]" >&2; exit 2 ;;
esac

sd=Vendor/AetherEngine/Sources/AetherEngine/Audio/Spatial
files=("$sd"/{ObjectAudioDecoding,AllocentricPanner,SpatialSpeakerLayout,ObjectAudioRenderer,TrueHDObjectAudioDecoder,PeakLimiter,ObjectMetadataHold}.swift)
td=Vendor/LibTrueHD/TrueHD.xcframework
sdk=macosx
target=arm64-apple-macos15.0
lib=.build/macosx
fw=Vendor/Libdovi.xcframework/macos-arm64_x86_64
td=$td/macos-arm64_x86_64
extra=(-DLUMA_FIXTURE)
app=(App/SpatialMix.swift .build/tests/Test.o)
out=.build/tests/mux
sysroot="$(xcrun --sdk "$sdk" --show-sdk-path)"
cc=(xcrun --sdk "$sdk" clang -isysroot "$sysroot" -target "$target" -O2 -Wall -fobjc-arc -ICore -I"$lib/include" -I"Vendor/smb/include" -F"$fw" -c)
"${cc[@]}" Tests/probe.m -o .build/tests/Test.o
"${cc[@]}" "${extra[@]}" Core/Player.m -o ".build/tests/Player-$1.o"
xcrun --sdk "$sdk" swiftc -swift-version 5 -target "$target" -sdk "$sysroot" -O -DTrueHDObjectAudio "${extra[@]}" -I"$td/Headers/TrueHD" -module-cache-path "$SWIFT_MODULECACHE_PATH" -parse-as-library -import-objc-header Core/Player.h "${files[@]}" "${app[@]}" ".build/tests/Player-$1.o" "$td/libtruehd_atmos.a" -L"$lib/lib" -F"$fw" -framework Libdovi -framework Security -framework Foundation -framework Accelerate -framework AudioToolbox -framework Network -lsmb2 -lavformat -lavcodec -lswresample -lavutil -lz -o "$out"
