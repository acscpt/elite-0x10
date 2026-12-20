#!/usr/bin/env python3
"""Slice the dash-0x10 mnemonic indicators (C / A / E / S / D) into 2-frame sprites.

Each indicator is a small single-letter box (outline + letter) that shows DIM
when inactive and lights when active:
  * E (ECM firing): dim / solid white. S (station in the safe zone): dim / green.
  * C (cabin temp hot) and A (altitude low): dim, then flash faster as the value
    nears critical, solid bright (red) in the final range. The FLASH TIMING is
    the game side (mnemonic_update); here we just bake the two colour frames.

So each box -> two 16x16 4bpp frames: frame 0 = the box in DIM blue, frame 1 =
the box in its BRIGHT colour. mnemonic_update points each sprite at frame 0 or 1.
Source is the trimmed v2 Mnemonics.png; each box's dash position comes from the
mock (BOXES carries slice-window AND dash coordinate separately).

Palette (offset 5, entries 80-95): 0 transparent, 1 dim, 2 red, 3 white, 4 green.

Output:
  out/disk/MNEM.BIN        2-byte VLOAD header + 8 frames (16x16 4bpp)
  out/mnemonics_gen.inc    palette + per-box sprite/frame-address table
  out/disk/MNEM.png        preview (dim + bright per box)
"""
import os

SRC = "assets/dash/Mnemonics.png"
VRAM_BASE = 0x1EA00          # must match VRAM_MNEM in src/x16-mem.inc (above the
                             #   dashstatic layer, below the charset)
PAL_OFFSET = 5               # entries 80-95
SW = SH = 16
DASH_OY = 184

# palette colours, all sampled from the mnemonic art (index 1 dim, then the
# per-box bright states). DIM is the art's own inactive dark-blue: an inactive
# label reads as etched-into-the-screen rather than a glowing box, and lifts
# to its bright frame when the indicator goes active. Bright colours: the two
# danger gauges (CT cabin temp, AL altitude) flash the same warn-red; E (ECM)
# is white; S (station in the safe zone) is green; D (docking computer) is the
# orangey lamp.
DIM = (0x22, 0x21, 0x45)     # 1: #222145 inactive
RED = (0xfc, 0x7f, 0x7d)     # 2: #FC7F7D CT / AL warning
WHITE = (0xff, 0xff, 0xff)   # 3: #FFFFFF E (ECM) active
GREEN = (0x57, 0xff, 0xa5)   # 4: #57FFA5 S (station) active
ORANGE = (0xf3, 0xa7, 0x80)  # 5: #F3A780 D (docking computer) active
BLUE = (0x1f, 0x38, 0xba)    # 6: #1F38BA M (mass locked) active
PAL = [None, DIM, RED, WHITE, GREEN, ORANGE, BLUE]

# The art is a POSITION-TRUE full-canvas 320x56 layer: each box sits at its
# dash position in the PNG, so the slice window doubles as the screen
# coordinate. Boxes are single letters; bright_index selects PAL. D is
# appended LAST so the game side's frame indices 0-3 (C/A/E/S) held by
# mnemonic_update stay stable; D = index 4.
# name, sx, sy, w, h, spr_num, bright_index
BOXES = [
    ("C",  65, 10, 7, 9, 13, 2),   # cabin temp       -> red
    ("A",  65, 24, 7, 9, 14, 2),   # altitude         -> red
    ("E",  65, 38, 7, 9, 15, 3),   # ECM              -> white
    ("S", 240, 34, 7, 9, 37, 4),   # station          -> green
    ("D", 249, 34, 7, 9, 39, 5),   # docking computer -> orange (39: sprite 30
                                   #   is the SP bar - the bars hold 9-12 and
                                   #   30-34, see the x16-mem.inc allocation)
    ("M", 240, 45, 7, 7, 53, 6),   # mass locked      -> blue
]

def rgb444(r, g, b):
    return (round(r / 17), round(g / 17), round(b / 17))


def mask(px, x0, y0, w, h):
    """16x16 grid: 1 where the box art is opaque (outline + letter), 0 where the
    layer is transparent (the interior gaps). Mnemonics.png is a trimmed layer,
    so alpha - not colour - marks the art."""
    g = [[0] * SW for _ in range(SH)]
    for y in range(min(h, SH)):
        for x in range(min(w, SW)):
            if px[x0 + x, y0 + y][3] > 0:
                g[y][x] = 1
    return g


def frame(shape, idx):
    return [[idx if shape[y][x] else 0 for x in range(SW)] for y in range(SH)]


def pack4(g):
    out = bytearray()
    for y in range(SH):
        for x in range(0, SW, 2):
            out.append((g[y][x] << 4) | g[y][x + 1])
    return out


def main():
    from PIL import Image
    im = Image.open(SRC).convert("RGBA")
    px = im.load()

    os.makedirs("out/disk", exist_ok=True)
    blob = bytearray([VRAM_BASE & 0xFF, (VRAM_BASE >> 8) & 0xFF])
    frames = []              # (spr_num, dim_img, bright_img, x, y)
    off = 0
    for name, sx, sy, w, h, num, bright in BOXES:
        shape = mask(px, sx, sy, w, h)
        dim_img = (VRAM_BASE + off) >> 5
        blob += pack4(frame(shape, 1)); off += SW * SH // 2       # frame 0 dim
        bright_img = (VRAM_BASE + off) >> 5
        blob += pack4(frame(shape, bright)); off += SW * SH // 2  # frame 1 bright
        frames.append((num, dim_img, bright_img, sx, DASH_OY + sy))
    with open("out/disk/MNEM.BIN", "wb") as f:
        f.write(blob)

    palbytes = []
    for c in PAL:
        if c is None:
            palbytes += [0x00, 0x00]
            continue
        r4, g4, b4 = rgb444(*c)
        palbytes += [(g4 << 4) | b4, r4]
    b7 = (1 << 6) | (1 << 4) | PAL_OFFSET      # 16x16, palette offset 5

    with open("out/mnemonics_gen.inc", "w") as f:
        f.write("; generated by tools/build_mnemonics.py - CT/AL/E/S indicators\n")
        f.write("MNEM_COUNT = %d\n" % len(BOXES))
        f.write("MNEM_PAL_ENTRY = %d\n" % (PAL_OFFSET * 16))
        f.write("MNEM_PAL_BYTES = %d\n" % len(palbytes))
        f.write("MNEM_B7 = $%02X\n" % b7)
        f.write("mnem_palette:\n        .byte " +
                ", ".join("$%02X" % b for b in palbytes) + "\n")
        f.write("mnem_spr_num:\n        .byte " +
                ", ".join(str(s[0]) for s in frames) + "\n")
        f.write("mnem_dim_lo:\n        .byte " +
                ", ".join("$%02X" % (s[1] & 0xFF) for s in frames) + "\n")
        f.write("mnem_dim_hi:\n        .byte " +
                ", ".join("$%02X" % ((s[1] >> 8) & 0x0F) for s in frames) + "\n")
        f.write("mnem_lit_lo:\n        .byte " +
                ", ".join("$%02X" % (s[2] & 0xFF) for s in frames) + "\n")
        f.write("mnem_lit_hi:\n        .byte " +
                ", ".join("$%02X" % ((s[2] >> 8) & 0x0F) for s in frames) + "\n")
        f.write("mnem_spr_x:\n        .byte " +
                ", ".join(str(s[3] & 0xFF) for s in frames) + "\n")
        f.write("mnem_spr_xh:\n        .byte " +
                ", ".join(str(s[3] >> 8) for s in frames) + "\n")
        f.write("mnem_spr_y:\n        .byte " +
                ", ".join(str(s[4]) for s in frames) + "\n")

    # ---- preview: dim then bright for each box ----
    def col(idx):
        return PAL[idx] if idx else (8, 10, 20)
    prev = Image.new("RGB", (SW * 2 + 4, SH * len(BOXES)), (0, 0, 0))
    pp = prev.load()
    for i, (name, sx, sy, w, h, num, bright) in enumerate(BOXES):
        shape = mask(px, sx, sy, w, h)
        for y in range(SH):
            for x in range(SW):
                pp[x, i * SH + y] = col(1 if shape[y][x] else 0)
                pp[SW + 4 + x, i * SH + y] = col(bright if shape[y][x] else 0)
    prev.resize(((SW * 2 + 4) * 6, SH * len(BOXES) * 6), Image.NEAREST).save("out/disk/MNEM.png")

    names = ["", "", "red", "white", "green", "orange", "blue"]
    print("MNEM.BIN: %d boxes x 2 frames, %d bytes -> out/disk/MNEM.BIN" %
          (len(BOXES), len(blob)))
    for name, sx, sy, w, h, num, bright in BOXES:
        print("  %-2s sprite %2d at screen (%d,%d), bright=%s" %
              (name, num, sx, DASH_OY + sy, names[bright]))


if __name__ == "__main__":
    main()
