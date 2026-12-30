#!/bin/bash
set -euo pipefail

if [ $# -ne 5 ]; then
  echo "Usage: make-app-preview.sh <recordings folder> <output.mp4> <sales start> <budget start> <document start>"
  exit 1
fi

raw=$1
format="fps=30,scale=886:-2,crop=886:1920:0:0,setsar=1,format=yuv420p,settb=1/30"
hold="tpad=stop_mode=clone:stop_duration=6"
start="setpts=PTS-STARTPTS"

ffmpeg -v error -y \
  -ss "$3" -t 6.6 -i "$raw/sales.mp4" \
  -ss "$4" -t 5.0 -i "$raw/budget.mp4" \
  -ss "$5" -t 10.2 -i "$raw/doc.mp4" \
  -sseof -3.2 -i "$raw/files.mp4" \
  -sseof -3.2 -i "$raw/week.mp4" \
  -sseof -3.2 -i "$raw/keyboard.mp4" \
  -f lavfi -i anullsrc=r=44100:cl=stereo \
  -filter_complex "
    [0:v]${start},${format},${hold},trim=duration=6.6[a];
    [1:v]setpts=(PTS-STARTPTS)/1.2,${format},${hold},trim=duration=4.2[b];
    [2:v]setpts=(PTS-STARTPTS)/1.4,${format},${hold},trim=duration=7.2[c];
    [3:v]${start},${format},${hold},trim=duration=2.8[d];
    [4:v]${start},${format},${hold},trim=duration=2.8[e];
    [5:v]${start},${format},${hold},trim=duration=2.8[f];
    [a][b]xfade=duration=0.4:offset=6.2[p];
    [p][c]xfade=duration=0.4:offset=10[q];
    [q][d]xfade=duration=0.4:offset=16.8[r];
    [r][e]xfade=duration=0.4:offset=19.2[s];
    [s][f]xfade=duration=0.4:offset=21.6,format=yuv420p[v]" \
  -map "[v]" -map 6:a -t 24.4 -r 30 \
  -c:v libx264 -profile:v high -level 4.0 -b:v 10M -maxrate 12M -bufsize 20M \
  -c:a aac -b:a 256k -movflags +faststart "$2" < /dev/null
