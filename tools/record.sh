#!/bin/zsh
# Guided G12 recording. Speaks each step, then records raw reports to captures/<step>.log.
cd "${0:A:h}/.." || exit 1
mkdir -p build captures
[[ build/capture -nt tools/capture.swift ]] || swiftc -O tools/capture.swift -o build/capture || exit 1
step() { # name, seconds, instruction
  print "\n[$1] $3"; say "$3"; afplay /System/Library/Sounds/Tink.aiff
  build/capture "captures/$1.log" "$2" 8 | tail -1
}
say "Get ready. Open a blank page in OpenBoard."; sleep 6
step edges       10 "Hover the pen. Do not touch. Go slowly around all four edges of the drawing area."
step pressure     8 "Draw one line. Start very light, and slowly press harder."
step taps         6 "Tap the pen five times in the middle."
step pen-button-1 5 "Hover the pen. Press the lower pen button three times."
step pen-button-2 5 "Hover the pen. Press the upper pen button three times."
step keys        15 "Put the pen away. Press each tablet button once, from top to bottom."
step strip       12 "If there are touch icons at the edge, tap each one with the pen, from left to right."
say "Finished. Thank you."
wc -l captures/*.log
