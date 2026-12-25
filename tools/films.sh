#!/bin/zsh
# Writes the tutorial lessons as MP4 in build/films, to look at them without the tablet. Needs ffmpeg.
# tools/films.sh [pictures a second] [lesson numbers...]   Four lessons at a time, so the Mac stays usable.
set -euo pipefail
cd "${0:A:h}/.."
rate=${1:-30}; (( $# )) && shift
swift build -c release --product G12Driver
export bin="$(swift build -c release --show-bin-path)/G12Driver" rate work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p build/films
print -l ${@:-{1..10}} | xargs -P 4 -n 1 zsh -ec '
  "$bin" --films "$work/$1" "$rate" $1
  for d in "$work/$1"/*/; do
    sound=() mix="" n=0
    while read -r at file; do n=$((n + 1)); sound+=(-i "Resources/Voice/$file"); mix+="[${n}:a]adelay=${at}[a${n}];"; done < "$d/voice.txt"
    for i in {1..$n}; do mix+="[a${i}]"; done
    ffmpeg -nostdin -loglevel error -y -threads 2 -framerate "$rate" -i "$d/%05d.png" $sound -filter_complex "${mix}amix=inputs=${n}:normalize=0,apad[m]" -map 0:v -map "[m]" -shortest -c:v libx264 -pix_fmt yuv420p -crf 20 -c:a aac "build/films/${d:t}.mp4"
  done' film
