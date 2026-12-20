#!/usr/bin/env python3
"""Composite the dash-0x10 STATIC blue chrome into sprites: the bar labels +
detent ticks + group separators, plus the compass reticle.

The artist provides each element as its own trimmed layer (Left/Right labels,
Left/Right detents, Compass_Scale). Each is pasted at its matched dash offset -
the position it occupies in assets/dash/dash-layout.png - into a 64x64 sprite (left = 35,
right = 36); the reticle rides in its own 32x32 sprite (28). All share one
palette window (offset 4, entries 64-79), all static, shown/hidden with the
dashboard like the bevel.

Compositing the ISOLATED layers (rather than cutting a region out of the mock)
is what makes this robust: the dynamic bars' ice-blue family appears all over
the composite, so a region cut needs a fragile bar-mask AND breaks the moment
the bars change width. The trimmed layers carry only the static chrome, so there
is nothing to mask.

Sprite numbers are explicit (the routines index a per-sprite table): labels at
35-36, reticle at 28 - a LOW index so it draws in FRONT of the compass dot
(renumbered to 29) and the octagon frame (41): crosshairs over the blob.

Output:
  out/disk/STATIC.BIN     2-byte VLOAD header + the sprite images (4bpp)
  out/dashstatic_gen.inc  palette (used entries) + the sprite attribute table
  out/disk/STATIC.png     reconstructed preview (check)
"""
import os
import sys

PARTS = "assets/dash/"
VRAM_BASE = 0x1D800          # must match VRAM_DASHSTATIC in src/x16-mem.inc
PAL_OFFSET = 4               # sprite palette offset -> entries 64-79
DASH_OY = 184                # the 320x56 dash's top row on the 320x240 screen

# background colours -> transparent (index 0), in case a trimmed layer carries any
BG = {(0, 0, 34), (17, 17, 51)}

# COMPOSITE sprites: (spr_num, size, origin_dx, origin_dy, [(layer_png, dx, dy)]).
# Each layer is pasted at (dx - origin_dx, dy - origin_dy) inside the sprite; the
# origin is the sprite's on-screen dash coordinate. The (dx, dy) offsets are the
# layers' positions in dash-layout.png (template-matched, exact and unambiguous).
COMPOSITE = [
    (35, 64,   5, 6, [("Left labels.png",    5, 6), ("Left detents.png",  14, 6)]),
    (36, 64, 264, 6, [("Right detents.png", 264, 6), ("Right labels.png", 309, 6)]),
]
# FILE sprites: (spr_num, filename, dash_x, dash_y, size). size in {8,16,32,64}.
FILES = [
    (28, "Compass_Scale.png", 231, 5, 32),   # compass reticle, over the dot (29)
]

SIZE_CODE = {8: 0, 16: 1, 32: 2, 64: 3}


def rgb444(r, g, b):
    return (round(r / 17), round(g / 17), round(b / 17))


def remap_add(remap, c):
    if c not in remap:
        if len(remap) >= 16:
            sys.exit("static layer over 15 colours")
        remap[c] = len(remap)
    return remap[c]


def paste_layer(g, size, origin_dx, origin_dy, fn, dx, dy, remap):
    """Paste an isolated trimmed layer PNG into the size x size sprite grid at
    (dx - origin_dx, dy - origin_dy), remapping its opaque colours to 4bpp."""
    from PIL import Image
    p = Image.open(PARTS + fn).convert("RGBA")
    pw, ph = p.size
    pp = p.load()
    ox, oy = dx - origin_dx, dy - origin_dy
    for y in range(ph):
        for x in range(pw):
            c = pp[x, y]
            if c[3] == 0 or c[:3] in BG:
                continue
            gx, gy = ox + x, oy + y
            if 0 <= gx < size and 0 <= gy < size:
                g[gy][gx] = remap_add(remap, c[:3])


def composite(size, origin_dx, origin_dy, layers, remap):
    g = [[0] * size for _ in range(size)]
    for fn, dx, dy in layers:
        paste_layer(g, size, origin_dx, origin_dy, fn, dx, dy, remap)
    return g


def slice_file(fn, size, dash_x, dash_y, remap):
    """Slice a sprite from a part PNG. POSITION-TRUE full-canvas layers
    (320x56, the current art convention) auto-detect their bbox - content
    AND dash position come from the file, the declared coords are ignored.
    Trimmed legacy layers slice from (0,0) at the declared position."""
    from PIL import Image
    p = Image.open(PARTS + fn).convert("RGBA")
    pw, ph = p.size
    pp = p.load()
    g = [[0] * size for _ in range(size)]
    if (pw, ph) == (320, 56):
        op = [(x, y) for y in range(ph) for x in range(pw)
              if pp[x, y][3] and pp[x, y][:3] not in BG]
        if not op:
            sys.exit(fn + ": full-canvas layer is empty")
        bx = min(x for x, _ in op)
        by = min(y for _, y in op)
        for x, y in op:
            gx, gy = x - bx, y - by
            if 0 <= gx < size and 0 <= gy < size:
                g[gy][gx] = remap_add(remap, pp[x, y][:3])
        return g, bx, by
    for y in range(min(size, ph)):
        for x in range(min(size, pw)):
            c = pp[x, y]
            if c[3] == 0 or c[:3] in BG:
                continue
            g[y][x] = remap_add(remap, c[:3])
    return g, dash_x, dash_y


def pack4(g, size):
    out = bytearray()
    for y in range(size):
        for x in range(0, size, 2):
            out.append((g[y][x] << 4) | g[y][x + 1])
    return out


def main():
    from PIL import Image
    remap = {None: 0}
    sprites = []          # (num, size, grid, screen_x, screen_y)
    for num, size, odx, ody, layers in COMPOSITE:
        g = composite(size, odx, ody, layers, remap)
        sprites.append((num, size, g, odx, DASH_OY + ody))
    for num, fn, dx, dy, size in FILES:
        g, ax, ay = slice_file(fn, size, dx, dy, remap)
        sprites.append((num, size, g, ax, DASH_OY + ay))

    inv = {v: k for k, v in remap.items()}

    # ---- image blob + per-sprite VRAM address (running by size) ----
    os.makedirs("out/disk", exist_ok=True)
    blob = bytearray([VRAM_BASE & 0xFF, (VRAM_BASE >> 8) & 0xFF])
    imgs = []
    off = 0
    for num, size, g, sx, sy in sprites:
        imgs.append((VRAM_BASE + off) >> 5)
        blob += pack4(g, size)
        off += size * size // 2
    with open("out/disk/STATIC.BIN", "wb") as f:
        f.write(blob)

    # ---- palette: only the entries actually used ----
    palbytes = []
    for i in range(len(remap)):
        c = inv.get(i)
        if not c or i == 0:
            palbytes += [0x00, 0x00]
            continue
        r4, g4, b4 = rgb444(*c)
        palbytes += [(g4 << 4) | b4, r4]         # lo = GB, hi = 0R

    def b7_of(size):
        code = SIZE_CODE[size]
        return (code << 6) | (code << 4) | PAL_OFFSET

    with open("out/dashstatic_gen.inc", "w") as f:
        f.write("; generated by tools/build_dashstatic.py - static blue layer\n")
        f.write("DASHSTATIC_SPRITES = %d\n" % len(sprites))
        f.write("DASHSTATIC_PAL_ENTRY = %d\n" % (PAL_OFFSET * 16))
        f.write("DASHSTATIC_PAL_BYTES = %d\n" % len(palbytes))
        f.write("dashstatic_palette:\n        .byte " +
                ", ".join("$%02X" % b for b in palbytes) + "\n")
        f.write("dashstatic_spr_num:\n        .byte " +
                ", ".join(str(s[0]) for s in sprites) + "\n")
        f.write("dashstatic_img_lo:\n        .byte " +
                ", ".join("$%02X" % (v & 0xFF) for v in imgs) + "\n")
        f.write("dashstatic_img_hi:\n        .byte " +
                ", ".join("$%02X" % ((v >> 8) & 0x0F) for v in imgs) + "\n")
        f.write("dashstatic_spr_x:\n        .byte " +
                ", ".join(str(s[3] & 0xFF) for s in sprites) + "\n")
        f.write("dashstatic_spr_xh:\n        .byte " +
                ", ".join(str(s[3] >> 8) for s in sprites) + "\n")
        f.write("dashstatic_spr_y:\n        .byte " +
                ", ".join(str(s[4]) for s in sprites) + "\n")
        f.write("dashstatic_spr_b7:\n        .byte " +
                ", ".join("$%02X" % b7_of(s[1]) for s in sprites) + "\n")

    # ---- reconstructed preview on a dash-sized deep-blue canvas ----
    prev = Image.new("RGB", (320, 56), (0, 0, 34))
    pp = prev.load()
    for num, size, g, sx, sy in sprites:
        for y in range(size):
            for x in range(size):
                if g[y][x]:
                    cx, cy = sx + x, (sy - DASH_OY) + y
                    if 0 <= cx < 320 and 0 <= cy < 56:
                        pp[cx, cy] = inv[g[y][x]]
    prev.resize((320 * 3, 56 * 3), Image.NEAREST).save("out/disk/STATIC.png")

    print("STATIC.BIN: %d sprites, %d bytes; %d colours -> offset %d"
          % (len(sprites), len(blob), len(remap) - 1, PAL_OFFSET))
    for num, size, g, sx, sy in sprites:
        print("  sprite %2d: %dx%d at screen (%d,%d)" % (num, size, size, sx, sy))


if __name__ == "__main__":
    main()
