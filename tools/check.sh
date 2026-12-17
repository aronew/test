#!/bin/bash
# Re-scan the project (refreshes the class cache) and print script errors with their locations.
cd "$(dirname "$0")/.."
timeout 120 godot --headless --path . --import > out/check.log 2>&1
grep -A1 -E "SCRIPT ERROR|Parse Error|Compile Error" out/check.log | grep -vE "^--$" | awk '!seen[$0]++' | head -${N:-40}
echo "check done"
