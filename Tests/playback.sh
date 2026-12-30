#!/bin/bash
# Optional regression checks on Apple silicon. Use only generated pictures and silence.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
source Scripts/environment.sh
ulimit -c 0
for tool in ffmpeg ffprobe; do
    command -v "$tool" >/dev/null || { echo "Install $tool for the playback checks."; exit 1; }
done
encoders=$(ffmpeg -hide_banner -encoders 2>/dev/null)
for encoder in libx264 libx265; do
    grep -qw "$encoder" <<<"$encoders" || { echo "FFmpeg needs $encoder for these checks."; exit 1; }
done
dir=$(mktemp -d "$PWD/.build/clock-test.XXXXXXXX")
trap 'rm -rf -- "$dir"' EXIT
mkdir "$dir/hevc" "$dir/window"
bash build.sh host
python3 -IB Tests/PacketGap.py
ffmpeg -nostdin -v error -f lavfi -i testsrc2=size=480x270:rate=24000/1001 -f lavfi -i anullsrc=r=48000:cl=5.1 -t 48 -c:v libx265 -threads 2 -pix_fmt yuv420p10le -x265-params 'keyint=72:min-keyint=72:scenecut=0:log-level=error:pools=2' -preset ultrafast -c:a eac3 -b:a 448k "$dir/av-test.mkv"
.build/tests/mux "$dir/av-test.mkv" "$dir/hevc" 0 0
ffmpeg -v error -nostdin -f lavfi -i testsrc2=size=320x180:rate=24 -f lavfi -i anullsrc=r=48000:cl=stereo -t 90 -c:v libx264 -threads 2 -preset ultrafast -pix_fmt yuv420p -g 72 -keyint_min 72 -sc_threshold 0 -c:a aac -f hls -hls_segment_type fmp4 -hls_time 3 -hls_list_size 0 -hls_flags independent_segments -hls_segment_filename "$dir/window/play%d.m4s" "$dir/window/all.m3u8"
for test in MediaClockCheck StallCheck WindowCheck;do
    xcrun --sdk macosx swiftc -parse-as-library -swift-version 5 App/{Signal,Rendition,Loopback,PlaybackClock}.swift "Tests/$test.swift" -o "$dir/$test"
    if [ "$test" = WindowCheck ];then "$dir/$test" "$dir/window";else "$dir/$test" "$dir/hevc";fi
done
