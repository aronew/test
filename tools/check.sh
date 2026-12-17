#!/bin/bash
# Re-scan the project (refreshes the class cache) and print script errors with their locations.
cd "$(dirname "$0")/.."
timeout 120 godot --headless --path . --import > out/check.log 2>&1
grep -A1 -E "SCRIPT ERROR|Parse Error|Compile Error" out/check.log | grep -vE "^--$" | awk '!seen[$0]++' | head -${N:-40}
for f in src/dev/dev.gd ${EXTRA:-}; do
  timeout 60 godot --headless --path . --check-only --script res://$f 2>&1 | grep -A1 -E "SCRIPT ERROR|Parse Error" | grep -vE "^--$" | grep -v -A1 "Identifier not found: \(Inp\|G\|Sfx\)" | head -6
done
echo "check done"
