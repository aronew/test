#!/usr/bin/env python3
"""Tiles crops around the hero from a test log's SNAP lines into one contact sheet: tools/sheet.py <test> [size] [zoom]"""
import sys, re
from PIL import Image
name = sys.argv[1]
size = int(sys.argv[2]) if len(sys.argv) > 2 else 150
zoom = int(sys.argv[3]) if len(sys.argv) > 3 else 2
snaps = re.findall(r"SNAP (\S+) (-?\d+) (-?\d+)", open("out/%s.log" % name).read())
cols = 6
rows = (len(snaps) + cols - 1) // cols
sheet = Image.new("RGB", (cols * size * zoom, rows * size * zoom), (20, 20, 20))
for i, (n, x, y) in enumerate(snaps):
    im = Image.open("out/%s.png" % n).convert("RGB")
    x, y = int(x), int(y)
    box = (x - size // 2, y - int(size * 0.72), x + size // 2, y + int(size * 0.28))
    c = im.crop(box).resize((size * zoom, size * zoom), Image.NEAREST)
    sheet.paste(c, ((i % cols) * size * zoom, (i // cols) * size * zoom))
sheet.save("out/%s_sheet.png" % name)
print("sheet", sheet.size, len(snaps))
