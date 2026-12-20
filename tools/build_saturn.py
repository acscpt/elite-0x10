#!/usr/bin/env python3
"""Pre-render the BBC Master loading-screen Saturn as an
ordered list of pixel plots so the X16 boot stub can replay it with
the BBC's progressive build-up effect.

Faithfully ports BBC's PLL1 (planet body), PLL2 (background stars),
and PLL3 (rings) algorithms from elite-loader.asm into Python,
together with the matching DORND / SQUA2 / ROOT primitives and the
deterministic seed $34785349. Output is 4bpp: each plot
becomes a 4-byte record targeting one nibble of a VERA byte:

    byte 0..1: VERA byte offset (Y * 160 + X/2) in the 4bpp bitmap
    byte 2:    nibble mask ($0F keep low pixel / $F0 keep high pixel)
    byte 3:    the colour in its nibble (index<<4 for even x, index for odd)

saturn_animate replays each: set ADDR (increment 0), read the byte,
(old AND mask) OR value, write it back - so accumulating two pixels in
one byte and overdraw both stay correct.

Records are emitted in BBC visual order: planet body first, then
background stars, then rings, with the 32-px side-band bonus stars
appended (extending PLL2's logic across the full 320 width).

Output:
  - SATPLOTS.BIN: 2-byte PRG header + 2-byte count + N * 4 bytes.
                  Typical N ~ 1500, so file fits inside one HiRAM
                  bank (8 KB) easily.
  - SATPLOTS.png: same image pre-baked for visual comparison.

The X16 boot stub KERNAL-LOADs SATPLOTS into bank 5 $A000 and the
saturn_animate routine reads four bytes at a time, programs VERA,
writes the colour, and paces ~20 plots per VBL so the full Saturn
reveals over roughly one second - matching the BBC's iconic dot-
by-dot loading aesthetic.

Usage:
    build_saturn.py <SATPLOTS.BIN>
"""

import math
import os
import sys

from PIL import Image


WIDTH = 320
HEIGHT = 240

# Saturn position in BBC -> X16 mapping. Matches src/x16-vera.asm
# saturn_pix's SATURN_XBIAS / SATURN_YOFF so the planet body lands
# at the same place in both the procedural and pre-rendered paths.
BBC_XBIAS = 32                  # X16 x = (BBC_x + 128) + 32
BBC_YOFF = 8                    # X16 y = (BBC_y + 128) - 8

COL_BLACK = 0
COL_RED = 1
COL_YELLOW = 2

# White-gradient palette indices. In our 4bpp Saturn palette (16 colours,
# see PALETTE_RGB) indices 3..10 are a dim-grey -> white gradient; stars
# pick per-pixel from the brighter half so the field shimmers instead of
# BBC's flat red/yellow. The X16 boot vera_init loads this same palette.
STAR_PALETTE = [5, 6, 8, 9, 10]       # mid grey through bright white

LOAD_LO = 0x00
LOAD_HI = 0xA0

# Side-band bonus stars. PLL2 generates 477 BBC stars in the 256-wide
# region; we add roughly the same density across the 64 px of side
# bands (32 each side) by running an extended PLL2-like loop after
# the BBC algorithms finish. That seed-driven generator deliberately
# reuses the same Rand instance so output stays deterministic.
SIDE_BAND_STARS = 120           # ~60 per side at 64 px wide / 240 tall

# The 4bpp Saturn palette (16 colours). The X16 boot vera_init loads these
# into the VERA palette slice; the debug PNG mirrors them. 0 black, 1 red,
# 2 yellow (planet), 3..10 dim-grey -> bright white (stars).
PALETTE_RGB = {
    0: (0x00, 0x00, 0x00),    # black
    1: (0xFF, 0x00, 0x00),    # red (planet)
    2: (0xFF, 0xFF, 0x00),    # yellow (planet)
    3: (0x44, 0x44, 0x44),    # dim grey ...
    4: (0x66, 0x66, 0x66),
    5: (0x88, 0x88, 0x88),
    6: (0xAA, 0xAA, 0xAA),
    7: (0xBB, 0xBB, 0xBB),
    8: (0xCC, 0xCC, 0xCC),
    9: (0xDD, 0xDD, 0xDD),
    10: (0xFF, 0xFF, 0xFF),   # ... bright white
}


# -----------------------------------------------------------------------------
# 6502 helpers


def signed(b):
    """Convert byte 0..255 to signed -128..127 (BBC sign-magnitude convention)."""
    return b - 256 if b >= 128 else b


def squa2(b):
    """(A P) = signed_b * signed_b - returns 16-bit unsigned product."""
    sb = signed(b)
    return (sb * sb) & 0xFFFF


def root16(zp):
    """Integer 16-bit square root (matches BBC ROOT for non-negative inputs)."""
    return int(math.isqrt(zp))


# -----------------------------------------------------------------------------
# DORND simulator


class Rand:
    """Models the BBC loader's 4-byte DORND. The seed is RAND .dword $34785349
    laid out little-endian as r0=$49, r1=$53, r2=$78, r3=$34. Each call
    returns A and X like the BBC routine; carry flag persists between calls.
    """

    def __init__(self):
        self.r0 = 0x49
        self.r1 = 0x53
        self.r2 = 0x78
        self.r3 = 0x34
        self.c = 0

    def dornd(self):
        # First half: r1' = r1 + r3 + C (carry propagates to second half).
        s = self.r1 + self.r3 + self.c
        new_r1 = s & 0xFF
        c1 = 1 if s > 0xFF else 0
        new_r3 = self.r1                   # X = old r1, then STX RAND+3
        # Second half: r0' = r0 + r2 + carry-from-first-half.
        t = self.r0 + self.r2 + c1
        new_r0 = t & 0xFF
        c2 = 1 if t > 0xFF else 0
        new_r2 = self.r0                   # X = old r0, then STX RAND+2
        # Commit
        self.r0 = new_r0
        self.r1 = new_r1
        self.r2 = new_r2
        self.r3 = new_r3
        self.c = c2
        # Return (A, X) where A = new_r0 and X = old_r0 = new_r2
        return new_r0, new_r2


# -----------------------------------------------------------------------------
# Plot helper


def planet_color(bbc_x_unsigned):
    """BBC TWOS-table colour for the planet body & rings: yellow for
    x mod 8 in 0..3, red for 4..7. We keep this BBC-faithful palette
    on Saturn (the warm body and ring colours are iconic)."""
    return COL_YELLOW if (bbc_x_unsigned & 7) < 4 else COL_RED


def star_color(rng):
    """Star colour - spread across the white-gradient palette so the
    star field shimmers instead of being flat red/yellow. Picked
    deterministically from the same RNG so the output stays stable."""
    a, _ = rng.dornd()
    return STAR_PALETTE[a % len(STAR_PALETTE)]


def emit(plots, img, x, y, color):
    """Plot to the in-memory image AND append (x, y, color) to the ordered
    plot list; the 4bpp byte record is computed at output in write_plots_bin."""
    if 0 <= y < HEIGHT and 0 <= x < WIDTH:
        # Skip a same-colour re-paint so overdraw does not record a
        # spurious second plot.
        if img[y][x] == color:
            return
        img[y][x] = color
        plots.append((x, y, color))


def plot_planet(plots, img, bbc_x_signed, bbc_y_signed):
    """Plot a planet/ring pixel via the BBC PIX semantic.

    PIX plots at unsigned (bbc_x + 128, bbc_y + 128). We then apply
    the X16 bias to centre the BBC 256x256 area on our 320x240
    bitmap, and skip silently if the result lands outside.
    """
    bx = (bbc_x_signed + 128) & 0xFF
    by = (bbc_y_signed + 128) & 0xFF
    x = bx + BBC_XBIAS
    y = by - BBC_YOFF
    emit(plots, img, x, y, planet_color(bx))


def plot_star(plots, img, bbc_x_signed, bbc_y_signed, rng):
    """Plot a background star with a randomised grey/white shade."""
    bx = (bbc_x_signed + 128) & 0xFF
    by = (bbc_y_signed + 128) & 0xFF
    x = bx + BBC_XBIAS
    y = by - BBC_YOFF
    emit(plots, img, x, y, star_color(rng))


def plot_star_x16(plots, img, x16_x, x16_y, rng):
    """Plot a side-band bonus star at raw X16 coords."""
    emit(plots, img, x16_x, x16_y, star_color(rng))


# -----------------------------------------------------------------------------
# PLL1 - planet body (768 iterations)


def pll1(rng, img, plots):
    rng.r1 = 0x0F                          # PLL1 entry: STA RAND+1 with A=$0F
    cnt = 0x0300
    while cnt > 0:
        a, _ = rng.dornd()                 # r1
        zp = squa2(a)
        a, _ = rng.dornd()                 # r2
        yy = a
        sq2 = squa2(a)
        zp_full = zp + sq2
        if zp_full > 0xFFFF:
            cnt -= 1
            continue
        zp = zp_full
        # ZP = $4000 - ZP (the BBC code computes $4001 - ZP - (1 - C)
        # with C=0, which simplifies to $4000 - ZP). Skip if negative.
        if zp > 0x4000:
            cnt -= 1
            continue
        zp = 0x4000 - zp
        sqrt_zp = root16(zp)
        x_unsigned = (sqrt_zp >> 1) & 0xFF  # X = sqrt(...) / 2
        # A = YY = r2 byte. CMP #128 sets C to bit 7 of r2; ROR A then
        # halves A while preserving its sign (= arithmetic shift right).
        sign_bit = (yy >> 7) & 1
        a_halved = ((sign_bit << 7) | (yy >> 1)) & 0xFF
        # PIX plots at (X+128, A+128) - X is unsigned 0..63 here so
        # signed_x is in 0..63. signed_y = signed(a_halved) in -64..63.
        plot_planet(plots, img, signed(x_unsigned), signed(a_halved))
        cnt -= 1


# -----------------------------------------------------------------------------
# PLL2 - background stars (477 iterations)


def pll2(rng, img, plots):
    cnt2 = 0x01DD
    while cnt2 > 0:
        a1, _ = rng.dornd()                # r3 -> the "X" passed to PIX
        sq1 = squa2(a1)
        sq1_hi = (sq1 >> 8) & 0xFF
        a2, _ = rng.dornd()                # r4 -> the "A" passed to PIX
        sq2 = squa2(a2)
        sq2_hi = (sq2 >> 8) & 0xFF
        # ADC ZP+1 ignoring carry (small effect on threshold)
        total = (sq1_hi + sq2_hi) & 0xFF
        if total < 0x11:
            cnt2 -= 1
            continue
        plot_star(plots, img, signed(a1), signed(a2), rng)
        cnt2 -= 1


# -----------------------------------------------------------------------------
# PLL3 - rings (819 iterations)


def pll3(rng, img, plots):
    cnt3 = 0x0333
    while cnt3 > 0:
        a, _ = rng.dornd()                 # r5
        zp = a                             # STA ZP -> ZP = r5 (unsigned byte)
        sq = squa2(a)
        zp1 = (sq >> 8) & 0xFF             # ZP+1 = r5^2 / 256

        a, _ = rng.dornd()                 # r6
        yy = a
        sq2 = squa2(a)
        t = (sq2 >> 8) & 0xFF              # T = r6^2 / 256
        # ZP+1 = r6^2/256 + r5^2/256 (mod 256, ignoring carry)
        zp1 = (t + zp1) & 0xFF

        # A = ZP = r5. Two CMP/ROR steps squash to range -32..31.
        # (Each iteration: bit 7 of A copied into carry then ROR
        # propagates carry into bit 7. After two passes, bits 5-7 are
        # all the sign bit, giving signed -32..31.)
        a_zp = zp
        for _ in range(2):
            sign_bit = (a_zp >> 7) & 1
            a_zp = ((sign_bit << 7) | (a_zp >> 1)) & 0xFF
        # ADC YY (= r6). r7 = a_zp; total = r7 + r6 (mod 256).
        total = (a_zp + yy) & 0xFF         # = r7 + r6
        x_pix = total                      # the X passed to PIX

        sq3 = squa2(total)
        sq3_hi = (sq3 >> 8) & 0xFF         # Y = (r6+r7)^2 / 256
        # ADC ZP+1: A = sq3_hi + zp1
        a_full = sq3_hi + zp1
        if a_full > 0xFF:
            cnt3 -= 1
            continue                       # BCS PLC3 (overflow)
        a_check = a_full & 0xFF
        if a_check >= 80:
            cnt3 -= 1
            continue                       # CMP #80 / BCS PLC3
        if a_check < 32:
            cnt3 -= 1
            continue                       # CMP #32 / BCC PLC3
        # TYA / ADC T -> A = sq3_hi + T = ((r6+r7)^2 + r6^2) / 256
        b = (sq3_hi + t) & 0xFF
        if b < 16:
            # CMP #16 / BCS PL1 (skip the next test if >=16)
            # ELSE: LDA ZP / BPL PLC3 (skip if r5 < 128 = positive sign)
            if zp < 0x80:
                cnt3 -= 1
                continue
        # PL1: LDA YY (= r6); JSR PIX with X = total (= r6+r7), A = r6
        plot_planet(plots, img, signed(x_pix), signed(yy))
        cnt3 -= 1


# -----------------------------------------------------------------------------
# Side-band bonus stars - reuses Rand for determinism


def side_band_stars(rng, img, plots):
    """Sprinkle stars into the 32-px black bands either side of BBC 256.

    Reuses BBC's DORND so the pattern is reproducible. Uses the PLL2
    "magnitude threshold" idea (skip if r3^2 + r4^2 < 17) to avoid
    clumping near zero, but applied to X16 coords directly so the
    stars actually land in 0..31 and 288..319.
    """
    placed = 0
    safety = SIDE_BAND_STARS * 8           # cap retries
    while placed < SIDE_BAND_STARS and safety > 0:
        safety -= 1
        a1, _ = rng.dornd()
        a2, _ = rng.dornd()
        # Use a1 to choose left or right band, low 5 bits as offset.
        if a1 & 0x80:
            x = (a1 & 0x1F)                # 0..31 (left band)
        else:
            x = 288 + (a1 & 0x1F)          # 288..319 (right band)
        y = a2 % HEIGHT                    # 0..239
        # Same magnitude-threshold filter as PLL2 to keep density
        # reasonable instead of every random hit landing.
        sq1 = signed(a1) * signed(a1)
        sq2 = signed(a2) * signed(a2)
        if (sq1 + sq2) >> 8 < 0x11:
            continue
        # Skip if the slot is already occupied (overdraw waste).
        if img[y][x] != COL_BLACK:
            continue
        plot_star_x16(plots, img, x, y, rng)
        placed += 1


# -----------------------------------------------------------------------------
# Main


def write_debug_png(img, png_path):
    p = Image.new("RGB", (WIDTH, HEIGHT))
    flat = []
    for row in img:
        for v in row:
            flat.append(PALETTE_RGB.get(v, (0xFF, 0x00, 0xFF)))
    p.putdata(flat)
    p.save(png_path)


def write_plots_bin(plots, path):
    out = bytearray()
    out.append(LOAD_LO)                # PRG header lo
    out.append(LOAD_HI)                # PRG header hi
    n = len(plots)
    if n > 0xFFFF:
        sys.exit(f"plot count {n} exceeds 16-bit count slot")
    out.append(n & 0xFF)               # count lo
    out.append((n >> 8) & 0xFF)        # count hi
    stride = WIDTH // 2                 # 4bpp: 2 pixels per byte
    for x, y, color in plots:
        byte_off = y * stride + (x >> 1)
        if x & 1:                       # odd x -> low nibble
            mask, value = 0xF0, color & 0x0F
        else:                           # even x -> high nibble
            mask, value = 0x0F, (color << 4) & 0xF0
        out.append(byte_off & 0xFF)     # offset lo
        out.append((byte_off >> 8) & 0xFF)  # offset mid
        out.append(mask)                # nibble mask (keep the other pixel)
        out.append(value)               # colour in its nibble
    with open(path, "wb") as f:
        f.write(out)
    return len(out)


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: build_saturn.py <SATPLOTS.BIN>")
    dst_path = sys.argv[1]

    img = [[COL_BLACK] * WIDTH for _ in range(HEIGHT)]

    # Track plots per phase so we can interleave stars + side-band stars
    # before flattening to the final ordered list. Without this, the
    # side-band bonus stars all appear after PLL3 (the rings) which looks
    # visually wrong - they should sprinkle in during PLL2's star phase
    # so the eye sees one continuous "stars are appearing" event.
    planet_plots = []
    star_plots = []
    ring_plots = []
    sideband_plots = []

    rng = Rand()
    pll1(rng, img, planet_plots)
    pll2(rng, img, star_plots)
    pll3(rng, img, ring_plots)
    side_band_stars(rng, img, sideband_plots)

    # Round-robin merge: insert one side-band star after every K BBC
    # stars (K = ratio of star to side-band counts) so they trickle in
    # together. Order within each list is preserved (still LFSR-driven
    # so the build remains reproducible). Any leftover side-band plots
    # tail-append to the merged list.
    merged_stars = []
    if len(star_plots) and len(sideband_plots):
        ratio = len(star_plots) / len(sideband_plots)
        si = 0
        for i, plot in enumerate(star_plots):
            merged_stars.append(plot)
            target_si = int((i + 1) / ratio)
            while si < target_si and si < len(sideband_plots):
                merged_stars.append(sideband_plots[si])
                si += 1
        merged_stars.extend(sideband_plots[si:])
    else:
        merged_stars = star_plots + sideband_plots

    plots = planet_plots + merged_stars + ring_plots

    file_bytes = write_plots_bin(plots, dst_path)

    png_path = os.path.splitext(dst_path)[0] + ".png"
    write_debug_png(img, png_path)

    print(f"SATPLOTS.BIN: {len(plots)} plots ({file_bytes} bytes incl. PRG + count header) -> {dst_path}")
    print(f"SATPLOTS.png: debug preview                          -> {png_path}")


if __name__ == "__main__":
    main()
