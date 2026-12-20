#!/usr/bin/env python3
"""Radar blip sprites for dash-0x10: a length ladder of 2px blob + 1px tail.

Each ship contact is one 8x32 sprite whose image encodes the tail LENGTH (the
ship's height off the scanner plane); the game side (SCAN) projects the ship,
picks the ladder frame for the length, positions the sprite so the plane point
lands on the dish, and toggles V-flip for up (dot above the plane) vs down.

The ladder is baked in ONE orientation - "down": the plane point is at sprite
row 0, the tail runs down col 3 to the blob (a 2x2 dot) at row L..L+1. For an
"up" blip the same frame is V-flipped (row 0 <-> row 31), so the plane lands at
row 31 and the blob sits above it - no separate up ladder. 32 lengths (0..31),
covering the full clamped dish span.

Colouring is the FAITHFUL BBC scacol mapping (hybrid rendering: dash-washed
hues, Thargoid hard white): seven sprite palette windows (offsets 8-14), and
blip_scacol maps TYPE -> the sprite byte-7 value (palette offset baked in;
0 = draw nothing, which keeps the Cougar's invisibility easter egg).

Output:
  out/disk/BLIPS.BIN   2-byte VLOAD header + 32 ladder frames (8x32 4bpp)
  out/blips_gen.inc    palette + per-length image-address table + sprite params
  out/disk/BLIPS.png   preview (the ladder, a few lengths)
"""
import os

SPR_W, SPR_H = 8, 32         # VERA sprite (content is col 3-4, all 32 rows usable)
LADDER = 32                  # tail lengths 0..31
TAIL_COL = 3                 # the 1px tail column; the 2x2 blob is cols 3-4
VRAM_BASE = 0x0B000          # must match VRAM_BLIPS in src/x16-mem.inc (free block
                             #   above the bevel, below the old sight region)
PAL_OFFSET = 8               # sprite palette offset -> entries 128-143
BLIP_SPR0 = 102              # first blip sprite (102..112 = 11 contacts; were
                             #   42-52, moved above the Trumbles 71-100 so
                             #   they win the z-3 tie)
BLIP_COUNT = 11              # 10 ships + the station

# THE FAITHFUL scacol COLOURS (a hybrid: the BBC's ship-type assignments
# verbatim, rendered in the dash-washed hues, except the Thargoid which keeps
# hard white). One sprite palette window per colour (offsets 8..14); SCAN
# looks TYPE up in blip_scacol below and writes the byte-7 value straight in.
# NO bitmap-palette involvement (entries 0-15 are committed to
# dust/planets/sun/text/bevel).
BLIP_COLS = [
    ("yellow", (0xEE, 0xDD, 0x99)),    # missile (dash-number yellow)
    ("green", (0x57, 0xFF, 0xA5)),     # Coriolis station (the S-lamp green)
    ("blue", (0x6D, 0xB3, 0xF2)),      # pod / alloy / canister / Worm (accent)
    ("red", (0xFC, 0x7F, 0x7D)),       # boulder / asteroid / splinter / hermit
    ("cyan", (0x99, 0xDD, 0xFF)),      # the ship rank and file
    ("magenta", (0xEE, 0x99, 0xDD)),   # the big traders: Python / Boa / Anaconda
    ("white", (0xFF, 0xFF, 0xFF)),     # Thargoid (hard white, not washed)
]

# scacol, transcribed from the BBC Master table (elite-source ELTA tail):
# TYPE index -> colour name, or None = no blip (entry 0 unused; the Cougar
# is DELIBERATELY invisible on the scanner - the elusive-Cougar easter egg).
SCACOL = [
    None,        # 0 unused
    "yellow",    # 1 Missile
    "green",     # 2 Coriolis space station
    "blue",      # 3 Escape pod
    "blue",      # 4 Alloy plate
    "blue",      # 5 Cargo canister
    "red",       # 6 Boulder
    "red",       # 7 Asteroid
    "red",       # 8 Splinter
    "cyan",      # 9 Shuttle
    "cyan",      # 10 Transporter
    "cyan",      # 11 Cobra Mk III
    "magenta",   # 12 Python
    "magenta",   # 13 Boa
    "magenta",   # 14 Anaconda
    "red",       # 15 Rock hermit (asteroid)
    "cyan",      # 16 Viper
    "cyan",      # 17 Sidewinder
    "cyan",      # 18 Mamba
    "cyan",      # 19 Krait
    "cyan",      # 20 Adder
    "cyan",      # 21 Gecko
    "cyan",      # 22 Cobra Mk I
    "blue",      # 23 Worm
    "cyan",      # 24 Cobra Mk III (pirate)
    "cyan",      # 25 Asp Mk II
    "magenta",   # 26 Python (pirate)
    "cyan",      # 27 Fer-de-lance
    "cyan",      # 28 Moray
    "white",     # 29 Thargoid
    "cyan",      # 30 Thargon
    "cyan",      # 31 Constrictor
    None,        # 32 Cougar - invisible (scacol 0 on the BBC)
]


def rgb444(r, g, b):
    return (round(r / 17), round(g / 17), round(b / 17))


def ladder_image(length):
    """8x32 index grid, "down" orientation: plane at row 0, tail down col 3 to
    the 2x2 blob at rows length..length+1."""
    g = [[0] * SPR_W for _ in range(SPR_H)]
    for y in range(0, min(length + 1, SPR_H)):     # tail: plane (row 0) to the dot
        g[y][TAIL_COL] = 1
    for dy in range(2):                            # 2x2 blob at the dot
        for dx in range(2):
            y, x = length + dy, TAIL_COL + dx
            if 0 <= y < SPR_H:
                g[y][x] = 1
    return g


def pack4(g):
    out = bytearray()
    for y in range(SPR_H):
        for x in range(0, SPR_W, 2):
            out.append((g[y][x] << 4) | g[y][x + 1])
    return out


def main():
    os.makedirs("out/disk", exist_ok=True)
    frames = [ladder_image(L) for L in range(LADDER)]

    blob = bytearray([VRAM_BASE & 0xFF, (VRAM_BASE >> 8) & 0xFF])
    for g in frames:
        blob += pack4(g)
    with open("out/disk/BLIPS.BIN", "wb") as f:
        f.write(blob)

    imgs = [(VRAM_BASE + L * (SPR_W * SPR_H // 2)) >> 5 for L in range(LADDER)]
    # byte 7 per colour: width 8 (code 0), height 32 (code 2), palette offset
    # 8..14; blip_scacol maps TYPE -> the whole byte-7 value (0 = no blip)
    b7_of = {name: (2 << 6) | (0 << 4) | (PAL_OFFSET + i)
             for i, (name, _) in enumerate(BLIP_COLS)}

    with open("out/blips_gen.inc", "w") as f:
        f.write("; generated by tools/build_blips.py - radar blip ladder\n")
        f.write("BLIP_COUNT = %d\n" % BLIP_COUNT)
        f.write("BLIP_SPR0 = %d\n" % BLIP_SPR0)
        f.write("BLIP_LADDER = %d\n" % LADDER)
        f.write("BLIP_NPAL = %d\n" % len(BLIP_COLS))
        f.write("BLIP_PAL_ENTRY = %d\n" % (PAL_OFFSET * 16))
        f.write("blip_palette:            ; per colour: entry 0 transparent,\n")
        for name, col in BLIP_COLS:
            r4, g4, b4 = rgb444(*col)
            f.write("        .byte $00, $00, $%02X, $%02X   ; %s\n"
                    % ((g4 << 4) | b4, r4, name))
        f.write("blip_pal_lo:             ; palette window starts (entry*2, low)\n")
        f.write("        .byte " + ", ".join(
            "$%02X" % (((PAL_OFFSET + q) * 16 * 2) & 0xFF)
            for q in range(len(BLIP_COLS))) + "\n")
        f.write("blip_scacol:             ; TYPE -> sprite byte 7 (0 = no blip;\n")
        f.write("                         ;   the Cougar is faithfully invisible)\n")
        f.write("        .byte " + ", ".join(
            "$%02X" % (b7_of[c] if c else 0) for c in SCACOL) + "\n")
        f.write("blip_img_lo:\n        .byte " +
                ", ".join("$%02X" % (v & 0xFF) for v in imgs) + "\n")
        f.write("blip_img_hi:\n        .byte " +
                ", ".join("$%02X" % ((v >> 8) & 0x0F) for v in imgs) + "\n")

    # ---- preview: a few ladder lengths side by side ----
    from PIL import Image
    show = [0, 1, 4, 8, 16, 31]
    prev = Image.new("RGB", (len(show) * (SPR_W + 1), SPR_H), (0, 0, 20))
    pp = prev.load()
    for i, L in enumerate(show):
        g = frames[L]
        tint = BLIP_COLS[i % len(BLIP_COLS)][1]
        for y in range(SPR_H):
            for x in range(SPR_W):
                if g[y][x]:
                    pp[i * (SPR_W + 1) + x, y] = tint
    prev.resize((prev.width * 8, prev.height * 8), Image.NEAREST).save("out/disk/BLIPS.png")

    print("BLIPS.BIN: %d ladder frames (%dx%d), %d bytes -> out/disk/BLIPS.BIN"
          % (LADDER, SPR_W, SPR_H, len(blob)))
    print("preview -> out/disk/BLIPS.png (lengths %s)" % show)


if __name__ == "__main__":
    main()
