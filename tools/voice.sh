#!/bin/zsh
# Makes the voice of the tutorial: one clip for each sentence in Lessons.swift. Run it after each change of a caption.
# The speech model is Phonon 31M (Apache 2.0), voice Easton. It runs on this Mac. Needs uv and ffmpeg.
set -euo pipefail
cd "${0:A:h}/.."
swift build -c release --product G12Driver
"$(swift build -c release --show-bin-path)/G12Driver" --voice-lines | uv run --quiet --no-project --with ptts python tools/voice.py
