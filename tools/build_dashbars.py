#!/usr/bin/env python3
"""Generate the segmented dashboard bar sprites for dash-0x10.

Nine bars: FS/AS/FU/LT (left) + SP/E1-E4 (right), each a 10-segment ladder with
three states - a dark-blue well (inactive), a lit body, and an ice-white lead
(the current segment). Rather than draw or stretch a bar, we bake 11 level-images
(levels 0..10) and a bar sprite simply displays image[level]; a value change is a
2-byte image-address swap, no blit. The 11 images are shared across all nine bars.

TWO COLOUR SCHEMES share those 11 images: the shield/fuel/temp/speed bars are
cyan; the four energy banks are a paler blue. The only difference is the LIT
colour, so a per-bar palette OFFSET (sprite byte 7) selects the scheme - no extra
images. Cyan bars ride palette offset 2 (entries 32..35), energy bars offset 6
(entries 96..99); the shared image indices are 1 = well, 2 = lit, 3 = lead.

Sprites are 64x8 4bpp (content 39x5, the 10 segments at 3px wide / 4px pitch).

Geometry + colours were measured from the isolated Left/Right dials layers and
dash-layout.png (bars start screen x18 left / x264 right).

Output:
  out/disk/DASHBARS.BIN   2-byte VLOAD header + 11 level-images (64x8 4bpp)
  out/dashbars_gen.inc    the two palette windows + per-level image-address table
                          + bar count + per-bar base positions + per-bar byte 7
  out/disk/DASHBARS.png   preview: the 11 levels + a mock 9-bar panel
"""
import os

SEGS = 10
SEG_W = 3                    # lit segment width (px); gap is PITCH - SEG_W
PITCH = 4                    # segment + gap pitch (px)
BAR_TOP = 2                  # bar top row inside the 8-tall sprite
BAR_H = 5                    # bar height (px)
SPR_W, SPR_H = 64, 8         # VERA sprite (content 39x5, rest transparent)
N_LEVELS = SEGS + 1          # 0..10

# Two palette windows share the 11 level-images (image indices 1/2/3 map to each
# window's well/lit/lead). Well and lead are shared; only the LIT body differs.
WELL = (0x33, 0x44, 0x66)    # index 1: inactive well (dark slate) - both schemes
LIT = (0x99, 0xdd, 0xff)     # index 2: lit cyan body (shield / fuel / temp / speed)
LEAD = (0xff, 0xff, 0xff)    # index 3: lead / current segment (white tip) - both
LIT_E = (0xcb, 0xdb, 0xfc)   # index 2 in the energy window: paler blue body

VRAM_BASE = 0x0E000          # must match VRAM_DASHBARS in src/x16-mem.inc
PAL_OFFSET = 2               # cyan bars  -> entries 32..47 (uses 33/34/35)
PAL_OFFSET_E = 6             # energy bars -> entries 96..111 (uses 97/98/99)

# bar layout, dash-0x10 (from the isolated dials layers, matched into dash-layout.png).
# Each bar is one 64x8 sprite; segments start at screen x = base_x, sprite Y =
# base_y + 184. LEFT column starts screen x18, RIGHT column x264 (so base_x 264
# crosses 256 -> a high X bit). Sprite numbers are explicit (a gap 13-29 holds
# the viewport-frame sprites). label / spr / base_x / base_y / demo / pal_offset:
BARS = [
    ("FS",  9,  18,  4, 10, PAL_OFFSET),    # left: front shield  (FSH)
    ("AS", 10,  18, 12,  7, PAL_OFFSET),    #       aft shield     (ASH)
    ("FU", 11,  18, 22,  8, PAL_OFFSET),    #       fuel           (QQ14)
    ("LT", 12,  18, 32,  5, PAL_OFFSET),    #       laser temp     (GNTMP)
    ("SP", 30, 264,  4,  6, PAL_OFFSET),    # right: speed         (DELTA)
    ("E1", 31, 264, 16,  9, PAL_OFFSET_E),  #        energy bank 1 (top)
    ("E2", 32, 264, 24, 10, PAL_OFFSET_E),  #        energy bank 2
    ("E3", 33, 264, 32, 10, PAL_OFFSET_E),  #        energy bank 3
    ("E4", 34, 264, 40, 10, PAL_OFFSET_E),  #        energy bank 4 (bottom)
]
SPR_ATTR_MID = 0xFC          # (VRAM_SPR_ATTR $1FC00 >> 8); +1 when sprite >= 32


def level_image(level):
    """64x8 index grid for a bar filled to `level` (0..10)."""
    g = [[0] * SPR_W for _ in range(SPR_H)]
    for s in range(SEGS):
        if s < level:
            idx = 3 if s == level - 1 else 2      # lead = topmost lit segment
        else:
            idx = 1                               # well
        x0 = s * PITCH
        for dx in range(SEG_W):
            for y in range(BAR_TOP, BAR_TOP + BAR_H):
                g[y][x0 + dx] = idx
    return g


def pack4(g):
    out = bytearray()
    for y in range(SPR_H):
        for x in range(0, SPR_W, 2):
            out.append((g[y][x] << 4) | g[y][x + 1])
    return out


def rgb444(r, g, b):
    return (round(r / 17), round(g / 17), round(b / 17))


def pal_bytes(c):
    r, g, b = rgb444(*c)
    return ((g << 4) | b, r)                       # lo = GB, hi = 0R


def b7_of(offset):
    return (3 << 4) | offset                        # width 64 (code 3), height 8


def main():
    os.makedirs("out/disk", exist_ok=True)
    levels = [level_image(L) for L in range(N_LEVELS)]

    blob = bytearray([VRAM_BASE & 0xFF, (VRAM_BASE >> 8) & 0xFF])
    for g in levels:
        blob += pack4(g)
    with open("out/disk/DASHBARS.BIN", "wb") as f:
        f.write(blob)

    pal_cyan = [pal_bytes(WELL), pal_bytes(LIT), pal_bytes(LEAD)]
    pal_energy = [pal_bytes(WELL), pal_bytes(LIT_E), pal_bytes(LEAD)]
    imgs = [(VRAM_BASE + k * (SPR_W * SPR_H // 2)) >> 5 for k in range(N_LEVELS)]

    with open("out/dashbars_gen.inc", "w") as f:
        f.write("; generated by tools/build_dashbars.py - segmented bar sprites\n")
        f.write("DASHBARS_LEVELS = %d\n" % N_LEVELS)
        f.write("DASHBARS_COUNT = %d\n" % len(BARS))
        f.write("DASHBARS_PAL_ENTRY = %d\n" % (PAL_OFFSET * 16 + 1))     # cyan -> 33
        f.write("DASHBARS_PAL_ENTRY2 = %d\n" % (PAL_OFFSET_E * 16 + 1))  # pale -> 97
        f.write("dashbars_palette:            ; cyan: well, lit, lead -> 33,34,35\n")
        f.write("        .byte " + ", ".join("$%02X, $%02X" % (lo, hi) for lo, hi in pal_cyan) + "\n")
        f.write("dashbars_palette2:           ; energy: well, lit, lead -> 97,98,99\n")
        f.write("        .byte " + ", ".join("$%02X, $%02X" % (lo, hi) for lo, hi in pal_energy) + "\n")
        f.write("dashbars_img_lo:\n        .byte " +
                ", ".join("$%02X" % (v & 0xFF) for v in imgs) + "\n")
        f.write("dashbars_img_hi:\n        .byte " +
                ", ".join("$%02X" % ((v >> 8) & 0x0F) for v in imgs) + "\n")
        # per-bar sprite attribute address (VRAM_SPR_ATTR + spr*8): low byte and
        # mid byte (mid = $FC, or $FD once spr*8 crosses 256, i.e. spr >= 32).
        attr_lo = [(spr * 8) & 0xFF for _, spr, _, _, _, _ in BARS]
        attr_mid = [SPR_ATTR_MID + ((spr * 8) >> 8) for _, spr, _, _, _, _ in BARS]
        f.write("dashbars_attr_lo:\n        .byte " +
                ", ".join("$%02X" % v for v in attr_lo) + "\n")
        f.write("dashbars_attr_mid:\n        .byte " +
                ", ".join("$%02X" % v for v in attr_mid) + "\n")
        # sprite X = base_x (low 8) + base_xh (high 2 bits); base_y is relative to
        # the dash top (the asm adds 184).
        f.write("dashbars_base_x:\n        .byte " +
                ", ".join(str(bx & 0xFF) for _, _, bx, _, _, _ in BARS) + "\n")
        f.write("dashbars_base_xh:\n        .byte " +
                ", ".join(str(bx >> 8) for _, _, bx, _, _, _ in BARS) + "\n")
        f.write("dashbars_base_y:\n        .byte " +
                ", ".join(str(by) for _, _, _, by, _, _ in BARS) + "\n")
        # per-bar sprite byte 7: 64x8 + the bar's palette offset (cyan or energy).
        f.write("dashbars_b7:\n        .byte " +
                ", ".join("$%02X" % b7_of(off) for _, _, _, _, _, off in BARS) + "\n")
        # (value >> 3) in 0..31 -> level 0..10 (32-byte LUT; resident RAM is
        # tight). Shields/temps shift raw; fuel (0..70) is pre-scaled (QQ14 << 2,
        # clamped to 255) into the same 0..255 domain first.
        lut = [min(10, round(p * 10 / 32)) for p in range(32)]
        f.write("dashbars_lut:               ; index = value >> 3 (0..31)\n")
        for i in range(0, 32, 16):
            f.write("        .byte " + ", ".join(str(x) for x in lut[i:i + 16]) + "\n")

    # ---- preview: the 11-level ladder, and a mock 9-bar panel ----
    from PIL import Image

    def rgb(idx, lit):
        return {0: (8, 12, 20), 1: WELL, 2: lit, 3: LEAD}[idx]

    ladder = Image.new("RGB", (SPR_W, N_LEVELS * (SPR_H + 1)), (0, 0, 0))
    lp = ladder.load()
    for L in range(N_LEVELS):
        g = levels[L]
        for y in range(SPR_H):
            for x in range(SPR_W):
                lp[x, L * (SPR_H + 1) + y] = rgb(g[y][x], LIT)

    panelW, panelH = 320, 56               # the full dash; bars at their base_x/y
    panel = Image.new("RGB", (panelW, panelH), (0, 0, 34))
    pp = panel.load()
    for _, _, bx, by, lvl, off in BARS:
        lit = LIT_E if off == PAL_OFFSET_E else LIT
        g = levels[lvl]
        for y in range(SPR_H):
            for x in range(SPR_W):
                if g[y][x] and 0 <= bx + x < panelW:
                    pp[bx + x, by + y] = rgb(g[y][x], lit)

    out = Image.new("RGB", (panelW, panelH + ladder.height + 2), (0, 0, 0))
    out.paste(panel, (0, 0))
    out.paste(ladder, (0, panelH + 2))
    out.resize((panelW * 3, out.height * 3), Image.NEAREST).save("out/disk/DASHBARS.png")

    print("DASHBARS.BIN: %d levels (%dx%d), %d bytes -> out/disk/DASHBARS.BIN"
          % (N_LEVELS, SPR_W, SPR_H, len(blob)))
    print("preview -> out/disk/DASHBARS.png (9 bars on the dash panel; level ladder below)")


if __name__ == "__main__":
    main()
