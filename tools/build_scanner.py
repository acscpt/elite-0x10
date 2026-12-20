#!/usr/bin/env python3
"""Slice the dash-0x10 scanner animation sheet into a VERA sprite atlas.

Input:  assets/dash/new-dash-v2-scanner.png  (10 frames of 127x37
        stacked vertically, indexed PNG on the unified dash palette). Frame 0 is
        the QUIESCENT reticle (ellipse + cross, no ping); frames 1..9 are one ping
        sweep - a white pulse emanating outward with secondary waves to the
        rim. The reticle strokes are baked into every frame; everything else is
        index 0 (transparent). Ellipse centre column 63 (odd width -> the spine
        column is shared), H-symmetric about it. The v3 sheet: a finer reticle
        WITH GAPS (so blips behind the dish show through - the art-side fix for
        the dither-hides-blob issue) and two extra sweep frames.

THE SPLIT ATLAS: the bank-1 atlas region holds only 8 frames ($19700..$1D700,
dashstatic above). VERA addresses each frame independently - only the VLOAD
needs contiguity - so frames 0..7 (dish + pings 1-7) ship in SCANNER.BIN at
VRAM_BASE and pings 8-9 in SCANNER2.BIN at VRAM_BASE2 (bank 0, the block the
border/missile images vacated). The per-frame address table hides the seam.

Because the art is left-right symmetric, we store only the LEFT half (columns
[0..63], 64 wide, includes the spine at 63) and H-flip it for the right half,
halving the VRAM. Each stored frame is 64x64 (the 37 content rows sit at the
top, rows 37..63 are transparent padding to reach the 64px sprite size).

The playback (unchanged game side, x16-draw scanner_anim): frame 0 is the rest
frame held through the pause, frames 1..6 are the sweep - giving the cadence
ping....... ping....... The two sprites (26 left, 27 right h-flip) draw at
palette offset 1 (entries 16-31).

THE 2x RANGE LABEL: the R key halves the scanner's range, and
the sign of it is the ELITE painted under the dish reading "-- ELITE --" in
the ping's blue. That is one more image at the atlas tail - a 64x8 sprite,
256 B, filling the hole between the eight bank-1 frames and the dashstatic
layer at $1D800 exactly - cut from the base art's own ELITE pixels (so the
sprite covers the painted word pixel for pixel; the base art is the font's
source of truth) with two 3px dashes either side. scanner_live (x16-draw)
shows the sprite while scan_zoom is up and hides it at 1x; the painted word
shows through underneath. The colour is looked up in the atlas palette, so
the label can only ever use a colour the scanner already has.

Output:
  out/disk/SCANNER.BIN   2-byte VLOAD header + 4bpp images 0..7 (left half,
                           64x64 each): image 0 = quiescent, 1..7 = ping sweep,
                           then the 2x label (64x8)
  out/disk/SCANNER2.BIN  2-byte VLOAD header + ping images 8..9 (bank 0)
  out/scanner_gen.inc    remapped 16-entry sprite palette + frame count +
                           image-address table (dish = frame 0, ping = 1..9)
                           + the label's image address and sprite record
  out/disk/SCANNER.png    reconstructed preview (left + H-flip right)
  out/disk/ZOOMLBL.png    the label, 6x
"""
import os
import sys

SRC = "assets/dash/new-dash-v2-scanner.png"
FW, FH = 127, 37                   # source frame size
CX_COL = 63                        # centre / spine column (odd width)
X0, X1 = 0, 64                     # left band columns [0..63] = 64 wide
SW, SH = X1 - X0, 64               # sprite 64x64 (37 content rows, rest padded)
N_PING = 9                         # ping-sweep frames 1..9 (frame 0 = quiescent);
                                   #   the art has ten frames in all
N_BANK1 = 8                        # frames that fit the bank-1 atlas region
                                   #   ($19700..$1D700); the rest go to bank 0
VRAM_BASE = 0x19700                # must match VRAM_SCANNER (src/x16-mem.inc)
VRAM_BASE2 = 0x0C000               # must match VRAM_SCANNER2 - the overflow
VRAM_END = 0x1D800                 # must match VRAM_DASHSTATIC: the label ends here

LBL_SRC = "assets/dash/Base.png"   # the band art: the painted ELITE under the dish
LBL_W, LBL_H = 64, 8               # the label sprite
LBL_X, LBL_ROW0 = 128, 48          # its screen x and its top row in the band
DASH_OY = 184                      # the band's first screen row
WORD_X0, WORD_X1 = 151, 168        # the painted ELITE: columns 151..167, band
WORD_Y0, WORD_Y1 = 48, 53          #   rows 48..52, 39 pixels of the band's
WORD_RGB = (0, 68, 153)            #   top blue (#004499)
WORD_PIXELS = 39
DASH_X = (142, 146, 170, 174)      # "--" either side: 3px strokes, 1 apart,
DASH_W = 3                         #   2px off the word, on its middle row
DASH_ROW = 50
LBL_RGB444 = (9, 13, 15)           # the label's colour: the ping's 9DF
LBL_PAL_OFFSET = 1                 # the scanner's window (entries 16-31)


def rgb444(r, g, b):
    return (round(r / 17), round(g / 17), round(b / 17))


def load_frames():
    """Read the indexed sheet -> (frames, art_palette). Each frame is a 2D grid
    of the source palette indices; art_palette maps index -> (r,g,b)."""
    from PIL import Image
    im = Image.open(SRC)
    if im.mode != "P":
        sys.exit("expected an indexed (mode P) PNG: " + SRC)
    if im.width != FW or im.height % FH != 0:
        sys.exit("unexpected sheet size %dx%d" % (im.width, im.height))
    pal = im.getpalette()
    art_palette = {i: (pal[i * 3], pal[i * 3 + 1], pal[i * 3 + 2])
                   for i in range(len(pal) // 3)}
    px = im.load()
    nframes = im.height // FH
    frames = []
    for f in range(nframes):
        frames.append([[px[x, f * FH + y] for x in range(FW)] for y in range(FH)])
    return frames, art_palette


def build_remap(frames):
    """Collect the art indices actually used and map them to a compact 4bpp
    window 0..N (0 stays 0 = transparent), ascending art index for stability."""
    used = set()
    for g in frames:
        for row in g:
            used.update(row)
    used.discard(0)
    if len(used) > 15:
        sys.exit("scanner uses %d colours, over the 15 (+transparent) 4bpp limit"
                 % len(used))
    remap = {0: 0}
    for local, art in enumerate(sorted(used), start=1):
        remap[art] = local
    return remap


def crop_left(grid, remap):
    """Left band [X0..X1) x SH rows, remapped to 4bpp; rows past the source
    height pad as 0 (transparent) to reach the 64px sprite height."""
    out = [[0] * SW for _ in range(SH)]
    for y in range(min(FH, SH)):
        for x in range(X0, X1):
            out[y][x - X0] = remap[grid[y][x]]
    return out


def pack4(band, w=SW, h=SH):
    out = bytearray()
    for y in range(h):
        for x in range(0, w, 2):
            out.append((band[y][x] << 4) | band[y][x + 1])
    return out


def build_label(remap, art_palette):
    """The 2x range label: "-- ELITE --" as a 64x8 4bpp grid in the ping's
    blue - the ELITE cut from the base art's own pixels, so the sprite covers
    the painted word exactly, and two 3px dashes either side on the word's
    middle row. The colour must already be in the atlas palette."""
    from PIL import Image
    col = None
    for art, local in remap.items():
        if local and rgb444(*art_palette[art]) == LBL_RGB444:
            col = local
    if col is None:
        sys.exit("the scanner palette has no %X%X%X for the 2x label" % LBL_RGB444)
    im = Image.open(LBL_SRC).convert("RGBA")
    px = im.load()
    grid = [[0] * LBL_W for _ in range(LBL_H)]
    n = 0
    for y in range(WORD_Y0, WORD_Y1):
        for x in range(WORD_X0, WORD_X1):
            if px[x, y][:3] == WORD_RGB:
                grid[y - LBL_ROW0][x - LBL_X] = col
                n += 1
    if n != WORD_PIXELS:
        sys.exit("%s: the ELITE word has %d pixels of %s, expected %d"
                 % (LBL_SRC, n, WORD_RGB, WORD_PIXELS))
    for x0 in DASH_X:
        for x in range(x0, x0 + DASH_W):
            grid[DASH_ROW - LBL_ROW0][x - LBL_X] = col
    return grid


def main():
    from PIL import Image
    frames, art_palette = load_frames()
    if len(frames) < 1 + N_PING:
        sys.exit("sheet has %d frames, need %d" % (len(frames), 1 + N_PING))
    remap = build_remap(frames)

    dish = crop_left(frames[0], remap)                 # frame 0 = quiescent
    pings = [crop_left(frames[i], remap) for i in range(1, 1 + N_PING)]
    bands = [dish] + pings                             # images 0..N_PING

    # ---- the split atlas: images 0..N_BANK1-1 in SCANNER.BIN (bank 1),
    #      the overflow images in SCANNER2.BIN (bank 0) ----
    os.makedirs("out/disk", exist_ok=True)
    fsz = SW * SH // 2
    blob = bytearray([0x00, 0x97])          # VRAM base low 16 ($19700, A=3)
    for b in bands[:N_BANK1]:
        blob += pack4(b)
    label = build_label(remap, art_palette)  # then the 2x label, at the tail
    lbl_addr = VRAM_BASE + N_BANK1 * fsz
    if lbl_addr + LBL_W * LBL_H // 2 > VRAM_END:
        sys.exit("the 2x label overruns the atlas region at $%05X" % VRAM_END)
    blob += pack4(label, LBL_W, LBL_H)
    with open("out/disk/SCANNER.BIN", "wb") as f:
        f.write(blob)
    blob2 = bytearray([VRAM_BASE2 & 0xFF, (VRAM_BASE2 >> 8) & 0xFF])
    for b in bands[N_BANK1:]:
        blob2 += pack4(b)
    with open("out/disk/SCANNER2.BIN", "wb") as f:
        f.write(blob2)

    # ---- remapped 16-entry sprite palette (entries 16-31 at load) ----
    inv = {local: art for art, local in remap.items()}
    palbytes = []
    for local in range(16):
        art = inv.get(local)
        if art is None or local == 0:
            palbytes += [0x00, 0x00]        # unused / transparent
            continue
        r4, g4, b4 = rgb444(*art_palette[art])
        palbytes += [(g4 << 4) | b4, r4]    # lo = GB, hi = 0R

    # image addresses (VRAM >> 5): frame 0 (dish) then ping frames 1..N, the
    # first N_BANK1 in the bank-1 atlas, the rest at the bank-0 overflow.
    # The bases must match VRAM_SCANNER / VRAM_SCANNER2 in src/x16-mem.inc.
    imgs = [(VRAM_BASE + k * fsz) >> 5 if k < N_BANK1
            else (VRAM_BASE2 + (k - N_BANK1) * fsz) >> 5
            for k in range(1 + N_PING)]
    with open("out/scanner_gen.inc", "w") as f:
        f.write("; generated by tools/build_scanner.py - scanner sprite atlas\n")
        f.write("SCANNER_PING_FRAMES = %d\n" % N_PING)
        f.write("SCANNER_SPR_W = %d\n" % SW)
        f.write("SCANNER_SPR_H = %d\n" % SH)
        f.write("SCANNER_DISH_IMG_LO = $%02X\n" % (imgs[0] & 0xFF))
        f.write("SCANNER_DISH_IMG_HI = $%02X\n" % ((imgs[0] >> 8) & 0x0F))
        f.write("; the 2x range label: a 64x8 sprite record (build_sprvera.py bakes\n"
                "; it, hidden; scanner_live shows it while scan_zoom is up)\n")
        f.write("SCANNER_ZOOM_IMG_LO = $%02X\n" % ((lbl_addr >> 5) & 0xFF))
        f.write("SCANNER_ZOOM_IMG_HI = $%02X\n" % ((lbl_addr >> 13) & 0x0F))
        f.write("SCANNER_ZOOM_X = %d\n" % LBL_X)
        f.write("SCANNER_ZOOM_Y = %d\n" % (DASH_OY + LBL_ROW0))
        f.write("SCANNER_ZOOM_B7 = $%02X\n" % ((3 << 4) | LBL_PAL_OFFSET))  # 64x8
        f.write("scanner_ping_img_lo:\n        .byte " +
                ", ".join("$%02X" % (imgs[k] & 0xFF) for k in range(1, 1 + N_PING)) + "\n")
        f.write("scanner_ping_img_hi:\n        .byte " +
                ", ".join("$%02X" % ((imgs[k] >> 8) & 0x0F) for k in range(1, 1 + N_PING)) + "\n")
        f.write("scanner_palette:\n")
        for i in range(0, 32, 8):
            f.write("        .byte " + ", ".join("$%02X" % b for b in palbytes[i:i + 8]) + "\n")

    # ---- reconstructed preview (left + H-flip right) ----
    def rgb_of(band, y, x):
        local = band[y][x]
        if local == 0:
            return (8, 10, 16)                          # show transparency dark
        return art_palette[inv[local]]

    def render(band):
        img = Image.new("RGB", (FW, SH))
        p = img.load()
        for y in range(SH):
            for x in range(SW):                         # left half [0..63]
                p[x, y] = rgb_of(band, y, x)
                col = FW - 1 - x                        # right = H-flip, col 63..126
                if col >= SW:
                    p[col, y] = rgb_of(band, y, x)
        return img

    strip = [dish, pings[0], pings[4], pings[8]]        # rest + 3 sweep phases
                                                        #   (the last from the
                                                        #   bank-0 overflow)
    prev = Image.new("RGB", (FW, (SH + 2) * len(strip)), (0, 0, 0))
    for i, b in enumerate(strip):
        prev.paste(render(b), (0, i * (SH + 2)))
    prev.resize((FW * 4, (SH + 2) * len(strip) * 4), Image.NEAREST).save("out/disk/SCANNER.png")
    lbl = Image.new("RGB", (LBL_W, LBL_H), (8, 10, 16))
    lp = lbl.load()
    for y in range(LBL_H):
        for x in range(LBL_W):
            if label[y][x]:
                lp[x, y] = art_palette[inv[label[y][x]]]
    lbl.resize((LBL_W * 6, LBL_H * 6), Image.NEAREST).save("out/disk/ZOOMLBL.png")

    print("SCANNER.BIN: frame 0 (quiescent) + %d ping frames + the 2x label at $%05X, %d bytes (%.1f KB)"
          % (N_PING, lbl_addr, len(blob), len(blob) / 1024))
    print("palette: %d colours -> 4bpp window" % (len(remap) - 1))
    print("preview -> out/disk/SCANNER.png (rest; ping1; ping5; ping9)")


if __name__ == "__main__":
    main()
