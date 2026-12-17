#!/bin/bash
# Run a dev test. Usage: tools/t.sh <test> [--gfx] [extra user args...]
# Headless by default (logic only); --gfx runs under a virtual display so screenshots work.
cd "$(dirname "$0")/.."
name="$1"; shift
gfx=0; if [ "$1" = "--gfx" ]; then gfx=1; shift; fi
log="out/$name.log"; mkdir -p out; touch out/.gdignore   # keeps Godot from importing screenshots
if [ $gfx = 1 ]; then
  timeout ${T:-120} xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-driver opengl3 --fixed-fps 60 -- --test="$name" "$@" > "$log" 2>&1
else
  timeout ${T:-60} godot --headless --path . --fixed-fps 60 -- --test="$name" "$@" > "$log" 2>&1
fi
code=$?
grep -vE "ALSA|audio_driver|All audio drivers|^$|Godot Engine v|OpenGL API|at: init_output_device" "$log" | awk '!seen[$0]++' | tail -${N:-60}
echo "exit=$code"
