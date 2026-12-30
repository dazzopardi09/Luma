#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/tests
tmp=$(mktemp -d "$PWD/.build/tests/captions-XXXXXX")
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/original" "$tmp/dub"
printf '1\n00:00:01,000 --> 00:00:02,500\nTest caption\n\n' >"$tmp/track.srt"
ffmpeg -loglevel error -f lavfi -i color=blue:s=320x180:d=5 -f lavfi -i anullsrc=r=48000:cl=stereo:d=5 -i "$tmp/track.srt" \
    -map 0:v -map 1:a -map 1:a -map 2:s -c:v libx264 -pix_fmt yuv420p -g 25 -c:a aac -c:s srt \
    -metadata:s:a:0 language=eng -disposition:a:0 default -metadata:s:a:1 language=por -metadata:s:a:1 'title=Brazilian Portuguese [Original]' \
    -disposition:a:1 0 -metadata:s:s:0 language=eng "$tmp/input.mkv"
LUMA_CAPTION_TEST=1 .build/tests/mux "$tmp/input.mkv" "$tmp/original" 0 0 >"$tmp/a" 2>&1
LUMA_CAPTION_TEST=1 LUMA_INDEX=1 .build/tests/mux "$tmp/input.mkv" "$tmp/dub" 0 0 >"$tmp/b" 2>&1
grep -F "audio=2 por" "$tmp/a"
grep -F "selected=1 cues=1" "$tmp/a"
grep -F "audio=1 eng" "$tmp/b"
grep -F "selected=-1 cues=0" "$tmp/b"
echo "PASS player selected tagged Portuguese over default English, emitted English caption, suppressed caption on English"
