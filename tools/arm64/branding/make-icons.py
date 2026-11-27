#!/usr/bin/env python3
#
# make-icons.py [output dir]
#
# Writes the neutral web GUI icons that rebrand-src.sh puts in place of
# Netgate's (favicons, touch and tile icons, Safari pinned tab): a white
# "n" on a slate rounded square. Standard library only, so it runs on
# the build host or on the Mac. The generated files are committed next
# to this script; run it again only to change the design.
#
import os
import struct
import sys
import zlib

BG = (51, 65, 85)        # slate
FG = (255, 255, 255)

# The "n", on a 100x100 grid: two stems joined by a half annulus
STEM_W = 14
LEFT_X, RIGHT_X = 28, 58
TOP, BASE, BOTTOM = 28, 50, 74
CX, R_OUT, R_IN = 50, 22, 8


def in_glyph(x, y):
    # Full-height left stem: its square top corner makes the arch an "n"
    if LEFT_X <= x <= LEFT_X + STEM_W and TOP <= y <= BOTTOM:
        return True
    if RIGHT_X <= x <= RIGHT_X + STEM_W and BASE <= y <= BOTTOM:
        return True
    if TOP <= y <= BASE:
        d2 = (x - CX) ** 2 + (y - BASE) ** 2
        return R_IN ** 2 <= d2 <= R_OUT ** 2
    return False


def in_background(x, y, radius=18):
    # Rounded square over the whole 100x100 grid
    cx = min(max(x, radius), 100 - radius)
    cy = min(max(y, radius), 100 - radius)
    return (x - cx) ** 2 + (y - cy) ** 2 <= radius ** 2


def render(size, ss=4):
    """RGBA rows, anti-aliased by ss x ss supersampling."""
    rows = []
    n = ss * ss
    for py in range(size):
        row = bytearray()
        for px in range(size):
            bg = fg = 0
            for sy in range(ss):
                for sx in range(ss):
                    x = (px + (sx + 0.5) / ss) * 100 / size
                    y = (py + (sy + 0.5) / ss) * 100 / size
                    if in_background(x, y):
                        bg += 1
                        if in_glyph(x, y):
                            fg += 1
            a = bg / n
            if bg:
                t = fg / bg
                rgb = [round(b + (f - b) * t) for b, f in zip(BG, FG)]
            else:
                rgb = list(BG)
            row += bytes(rgb + [round(a * 255)])
        rows.append(bytes(row))
    return rows


def png(size):
    def chunk(kind, data):
        c = kind + data
        return struct.pack(">I", len(data)) + c + struct.pack(">I", zlib.crc32(c))
    raw = b"".join(b"\x00" + r for r in render(size))
    return (b"\x89PNG\r\n\x1a\n" +
            chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)) +
            chunk(b"IDAT", zlib.compress(raw, 9)) +
            chunk(b"IEND", b""))


def ico(sizes):
    images = [png(s) for s in sizes]
    out = struct.pack("<HHH", 0, 1, len(images))
    offset = 6 + 16 * len(images)
    for s, data in zip(sizes, images):
        out += struct.pack("<BBBBHHII", s % 256, s % 256, 0, 0, 1, 32,
                           len(data), offset)
        offset += len(data)
    return out + b"".join(images)


PINNED_TAB_SVG = f"""<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">
<path d="M{LEFT_X} {BASE}A{R_OUT} {R_OUT} 0 0 1 {CX + R_OUT} {BASE}H{CX + R_IN}A{R_IN} {R_IN} 0 0 0 {CX - R_IN} {BASE}Z"/>
<rect x="{LEFT_X}" y="{TOP}" width="{STEM_W}" height="{BOTTOM - TOP}"/>
<rect x="{RIGHT_X}" y="{BASE}" width="{STEM_W}" height="{BOTTOM - BASE}"/>
</svg>
"""


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.abspath(__file__))
    files = {
        "favicon-16x16.png": png(16),
        "favicon-32x32.png": png(32),
        "android-chrome-192x192.png": png(192),
        "android-chrome-512x512.png": png(512),
        "mstile-150x150.png": png(150),
        "favicon.ico": ico([16, 32]),
        "safari-pinned-tab.svg": PINNED_TAB_SVG.encode(),
    }
    for name, data in files.items():
        with open(os.path.join(out, name), "wb") as f:
            f.write(data)
        print(name, len(data))


if __name__ == "__main__":
    main()
