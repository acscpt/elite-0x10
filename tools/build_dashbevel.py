#!/usr/bin/env python3
"""Slice the dash-0x10 metal bevel (frame) into thin 4bpp sprites.

The bevel is a grey frame around transparent screen cutouts. It is drawn as a
handful of THIN sprites (not a full-width overlay) so it costs almost nothing on
the busy middle scanlines: two full-width top/bottom border BANDS (only on the
edge rows, clear of the scanner) plus three 8px vertical borders and the compass
ring. Own palette window (offset 3, entries 48-63), so the greys never touch the
view (0-15), scanner (16-31) or bars.

Each piece comes from its own position-true full-canvas layer (Bevel
Divider.png / Bevel compass.png); the bbox IS the dash position.

Output:
  out/disk/BEVEL.BIN   2-byte header + the sprite images (4bpp)
  out/bevel_gen.inc    palette + the sprite attribute table
  out/disk/BEVEL.png   the bevel reconstructed from the sliced sprites (check)
"""
import os

VRAM_BASE = 0x0A000          # must match VRAM_BEVEL in src/x16-mem.inc
PAL_OFFSET = 3               # sprite palette offset -> entries 48-63
SPR0 = 40                    # first bevel sprite (40..53)
DASH_OX, DASH_OY = 0, 184    # the 320x56 dash's top-left on the 320x240 screen

# Each piece is its OWN full-canvas 320x56 layer (position-true: the piece
# sits at its dash position, everything else transparent), exported from
# Aseprite. The tool AUTO-DETECTS the bounding box from alpha and pads to the
# next VERA sprite size - no hand-tuned crop coordinates (a guessed crop box
# can trim the divider's diagonals and cut the compass box). The full-width
# top/bottom bands and the left/right edge verticals stay BAKED INTO THE L0
# BITMAP (base_paint, x16-draw); only these thin pieces are sprites.
PIECES = [
    ("bevel-divider", "assets/dash/Bevel Divider.png"),
    ("bevel-compass", "assets/dash/Bevel compass.png"),
]
SPR_SIZES = (8, 16, 32, 64)


def snap(v):
    for s in SPR_SIZES:
        if v <= s:
            return s
    raise SystemExit("piece dimension %d exceeds the 64px sprite limit" % v)


def main():
    from PIL import Image
    os.makedirs("out/disk", exist_ok=True)

    # ---- gather the palette across all pieces (index 0 = transparent) ----
    order, idxof = [], {}

    def q(v):
        return round(v / 17)

    def index(im):
        px = im.load(); w, h = im.size
        g = [[0] * w for _ in range(h)]
        for y in range(h):
            for x in range(w):
                r, gg, b, a = px[x, y]
                if a == 0:
                    continue
                c = (q(r), q(gg), q(b))
                if c not in idxof:
                    if len(order) >= 15:
                        # snap to nearest existing (bevel is ~10 greys, shouldn't hit)
                        c = min(order, key=lambda o: sum((o[i] - c[i]) ** 2 for i in range(3)))
                    else:
                        idxof[c] = 1 + len(order); order.append(c)
                g[y][x] = idxof[c]
        return g

    layers = {name: Image.open(path).convert("RGBA") for name, path in PIECES}
    boxes = {}                          # name -> (x0, y0, w, h) content bbox
    for name, im in layers.items():
        px = im.load(); W, H = im.size
        xs = [x for y in range(H) for x in range(W) if px[x, y][3]]
        ys = [y for y in range(H) for x in range(W) if px[x, y][3]]
        if not xs:
            raise SystemExit(name + ": layer is empty")
        boxes[name] = (min(xs), min(ys), max(xs) - min(xs) + 1, max(ys) - min(ys) + 1)
    grids = {name: index(im.crop((bx, by, bx + bw, by + bh)))
             for (name, im), (bx, by, bw, bh)
             in zip(layers.items(), boxes.values())}

    def pack4(g, x0, y0, w, h):        # w x h nibble block from grid g at (x0,y0)
        gw = len(g[0]); gh = len(g)
        out = bytearray()
        for y in range(y0, y0 + h):
            for x in range(x0, x0 + w, 2):
                a = g[y][x] if 0 <= y < gh and 0 <= x < gw else 0
                b = g[y][x + 1] if 0 <= y < gh and 0 <= x + 1 < gw else 0
                out.append((a << 4) | b)
        return out

    blob = bytearray([VRAM_BASE & 0xFF, (VRAM_BASE >> 8) & 0xFF])
    sprites = []                        # (img_off, sw, sh, screen_x, screen_y)

    def emit(g, x0, y0, sw, sh, sx, sy):
        off = len(blob) - 2
        blob.extend(pack4(g, x0, y0, sw, sh))
        sprites.append((off, sw, sh, sx, sy))

    for name, _path in PIECES:
        g = grids[name]
        bx, by, bw, bh = boxes[name]
        sw, sh = snap(bw), snap(bh)     # pad to the next sprite size
        emit(g, 0, 0, sw, sh, DASH_OX + bx, DASH_OY + by)
        print("  %-14s content %dx%d at (%d,%d) -> %dx%d sprite"
              % (name, bw, bh, bx, by, sw, sh))

    with open("out/disk/BEVEL.BIN", "wb") as f:
        f.write(blob)

    # ---- palette + attr table .inc ----
    pal = [(0x00, 0x00)]
    for (r, gg, b) in order:
        pal.append(((gg << 4) | b, r))
    while len(pal) < 16:
        pal.append((0x00, 0x00))

    rows = []
    for i, (off, sw, sh, sx, sy) in enumerate(sprites):
        img = (VRAM_BASE + off) >> 5
        wf = {8: 0, 16: 1, 32: 2, 64: 3}[sw]
        hf = {8: 0, 16: 1, 32: 2, 64: 3}[sh]
        b7 = (hf << 6) | (wf << 4) | PAL_OFFSET
        rows.append((SPR0 + i, img & 0xFF, (img >> 8) & 0x0F, sx & 0xFF, sx >> 8, sy, b7))

    with open("out/bevel_gen.inc", "w") as f:
        f.write("; generated by tools/build_dashbevel.py - metal bevel sprites\n")
        f.write("BEVEL_SPRITES = %d\n" % len(rows))
        f.write("BEVEL_PAL_ENTRY = %d\n" % (PAL_OFFSET * 16))
        f.write("bevel_palette:\n")
        for i in range(0, 16, 8):
            f.write("        .byte " + ", ".join("$%02X, $%02X" % p for p in pal[i:i + 8]) + "\n")
        for lbl, col in [("bevel_spr_num", 0), ("bevel_img_lo", 1), ("bevel_img_hi", 2),
                         ("bevel_spr_x", 3), ("bevel_spr_xh", 4), ("bevel_spr_y", 5),
                         ("bevel_spr_b7", 6)]:
            fmt = ("$%02X" if lbl in ("bevel_img_lo", "bevel_img_hi", "bevel_spr_b7") else "%d")
            f.write(lbl + ":\n        .byte " + ", ".join(fmt % r[col] for r in rows) + "\n")

    # ---- preview: reconstruct the bevel from the sliced sprites ----
    palrgb = [(6, 10, 16)] + [(r * 17, g2 * 17, b * 17) for (r, g2, b) in order]
    W, Hh = 320, 56
    prev = Image.new("RGB", (W, Hh), (0, 0, 0))
    pp = prev.load()
    for (off, sw, sh, sx, sy) in sprites:
        dx, dy = sx - DASH_OX, sy - DASH_OY
        # re-decode this sprite's nibbles and paint (only on-dash pixels)
        data = blob[2 + off:2 + off + sw * sh // 2]
        k = 0
        for yy in range(sh):
            for xx in range(0, sw, 2):
                byte = data[k]; k += 1
                for half, idx in ((0, byte >> 4), (1, byte & 0xF)):
                    px, py = dx + xx + half, dy + yy
                    if idx and 0 <= px < W and 0 <= py < Hh:
                        pp[px, py] = palrgb[idx]
    prev.resize((W * 3, Hh * 3), Image.NEAREST).save("out/disk/BEVEL.png")

    print("BEVEL: %d sprites, %d colours, %d bytes -> out/disk/BEVEL.BIN"
          % (len(rows), len(order), len(blob)))
    print("preview -> out/disk/BEVEL.png (reconstructed from the sprites)")


if __name__ == "__main__":
    main()
