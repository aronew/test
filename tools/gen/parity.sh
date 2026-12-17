#!/usr/bin/env bash
# One command: reference dump (Node, the kit's own scripts) -> GDScript dump (headless Godot) -> compare.
#
#   KIT_DIR=/path/to/roguevania-level-kit tools/gen/parity.sh [scratch dir] [seeds per recipe]
#
# The kit is not part of this project; KIT_DIR must point at the unpacked folder (the one holding scripts/ and sample/).
# Scratch output (a few tens of MB) goes to the first argument, default $TMPDIR/gen-parity.
# Exit status 0 = every level and every unit vector identical, and the thread check passed.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT="$(cd "$HERE/../.." && pwd)"
: "${KIT_DIR:?set KIT_DIR to the unpacked roguevania-level-kit folder}"
OUT="${1:-${TMPDIR:-/tmp}/gen-parity}"
SEEDS="${2:-12}"
GODOT="${GODOT:-godot}"
mkdir -p "$OUT"
echo "== 1/4 reference (node)"
node "$HERE/dump_ref.js" --kit "$KIT_DIR" --out "$OUT" --seeds "$SEEDS" --project "$PROJECT"
echo "== 2/4 GDScript (headless Godot)"
"$GODOT" --headless --path "$PROJECT" -s res://tests/gen/parity_dump.gd -- --dir "$OUT" 2>&1 | grep -v "^Godot Engine" | tee "$OUT/gd.log"
if grep -qE "SCRIPT ERROR|ERROR:" "$OUT/gd.log"; then echo "FAILED: Godot reported errors (see $OUT/gd.log)"; exit 1; fi
echo "== 3/4 compare"
node "$HERE/compare.js" --dir "$OUT"
echo "== 4/4 threads"
"$GODOT" --headless --path "$PROJECT" -s res://tests/gen/thread_check.gd 2>&1 | grep -v "^Godot Engine"
