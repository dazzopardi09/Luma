#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/environment.sh
sdk=${1:-appletvos}
case "$sdk" in
  appletvos) triple=arm64-apple-tvos18.0 ;;
  macosx) triple=arm64-apple-macosx15.0 ;;
  *) echo "error: Select a physical Apple TV as the run destination." >&2; exit 2 ;;
esac
# Xcode sets these for target compilation. Configure also compiles host tools.
unset SDKROOT CC CXX LD CFLAGS CXXFLAGS LDFLAGS ARCHS MACOSX_DEPLOYMENT_TARGET TVOS_DEPLOYMENT_TARGET
export PATH="$DEVELOPER_DIR/Toolchains/XcodeDefault.xctoolchain/usr/bin:/usr/bin:/bin:/usr/sbin:/sbin"
python3 -B fetch.py
# Xcode creates output directories before running this script, and may remove
# outputs when cleaning. Declare only generated copies, never upstream sources.
if [[ "$sdk" == appletvos ]]; then
    mkdir -p .build/Renderer
    source_dir=Vendor/AetherEngine/Sources/AetherEngine/Audio/Spatial
    for unit in ObjectAudioDecoding AllocentricPanner SpatialSpeakerLayout ObjectAudioRenderer TrueHDObjectAudioDecoder PeakLimiter ObjectMetadataHold; do
        original="$source_dir/$unit.swift"
        generated=".build/Renderer/$unit.swift"
        cmp -s "$original" "$generated" || cp "$original" "$generated"
    done
fi
output="$PWD/.build/$sdk"
sysroot="$(xcrun --sdk "$sdk" --show-sdk-path)"
revision="$(shasum -a 256 Scripts/deps.sh fetch.py; xcodebuild -version; xcrun --sdk "$sdk" --show-sdk-version)"
if [[ -f "$output/.revision" && "$(cat "$output/.revision")" == "$revision" &&
      -s "$output/lib/libavformat.a" && -s "$output/lib/libavcodec.a" &&
      -s "$output/lib/libswresample.a" && -s "$output/lib/libavutil.a" &&
      -s "$output/lib/libsmb2.a" && -s "$output/include/libavformat/avformat.h" ]]; then
    echo "Luma libraries are ready for $sdk."
    exit 0
fi
echo "Compiling Luma media libraries for $sdk. The first build may take several minutes."
scratch=$(mktemp -d "$PWD/.build/compile-XXXXXX")
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$output" "$scratch/objects"
cp -R Vendor/ffmpeg "$scratch/work"
ln -s "$sysroot" "$scratch/sdk"
base="$PWD/Vendor/smb"
(
    cd "$scratch/objects"
    xcrun --sdk "$sdk" clang -target "$triple" -isysroot "$sysroot" -O2 -DHAVE_CONFIG_H=1 '-D_U_=__attribute__((unused))' -I"$base/include/apple" -I"$base/include" -I"$base/include/smb2" -I"$base/lib" -c "$base"/lib/*.c
    xcrun --sdk "$sdk" libtool -static -o "$scratch/libsmb2.a" *.o
)
(
    cd "$scratch/work"
    mkdir tmp
    export TMPDIR="./tmp/"
    sysroot="../sdk"
    FLAGS="-target $triple -isysroot $sysroot -O3"
    ./configure --prefix=/usr/local --cc=clang --arch=aarch64 --target-os=darwin --enable-cross-compile --sysroot="$sysroot" \
     --extra-cflags="$FLAGS" --extra-ldflags="$FLAGS" --disable-everything --disable-autodetect --disable-programs --disable-doc --disable-debug --disable-network --disable-avfilter --disable-avdevice --disable-swscale --disable-shared --enable-static --enable-pic --enable-zlib --enable-pthreads \
     --enable-protocol=file --enable-demuxer=matroska,mov,mpegts --enable-muxer=mov,mp4,hls,spdif --enable-parser=hevc,h264,ac3,aac,truehd,mlp,dca --enable-decoder=h264,hevc,ac3,eac3,aac,truehd,dca,flac,opus,pgssub,dvdsub --enable-encoder=pcm_s24le --enable-bsf=aac_adtstoasc,extract_extradata || { tail -30 ffbuild/config.log; exit 1; }
    make -j6 > make.log
    make DESTDIR="../dist" install > install.log
)
cp -R "$scratch/dist/usr/local/lib" "$scratch/dist/usr/local/include" "$output/"
cp "$scratch/libsmb2.a" "$output/lib/"
printf '%s\n' "$revision" > "$output/.revision"
echo "Luma media libraries built for $sdk."
