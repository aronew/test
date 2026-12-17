#!/usr/bin/env python3
"""Copies the jump tables printed by `tools/t.sh envelope --measure` (out/envelope.log) into src/gen/reach.gd."""
import re, sys, pathlib
root = pathlib.Path(__file__).resolve().parent.parent
log = (root / "out/envelope.log").read_text()
src_path = root / "src/gen/reach.gd"
src = src_path.read_text()
for name in ("JUMP_PLATFORM", "JUMP_LEDGE", "JUMP_WALL"):
    m = re.search(r"const %s := \[\n(?:\t.*\n)+\]" % name, log)
    if not m:
        sys.exit("no %s table in out/envelope.log" % name)
    src, n = re.subn(r"const %s := \[\n(?:\t.*\n)+\]" % name, lambda _: m.group(0), src)
    if n != 1:
        sys.exit("no %s table in reach.gd" % name)
src_path.write_text(src)
print("tables updated")
