#!/usr/bin/env python3
"""build_sprvera.py - bake the dashboard sprites' one-shot VERA data:
the family palettes and the initial sprite
attribute records load
straight from disk at boot:

  SPRPAL.BIN -> VRAM $1FA20  (palette entries 16..239: sprite windows
                              1-14; window 0 is the view's and 15 the
                              dash band's - both runtime-loaded)
  SPRATR.BIN -> VRAM $1FC00  (the full 128-sprite attribute table:
                              zeros = hidden, plus the baked records;
                              later writers - border_init's frame,
                              dash_init's compass dot, SIGHT, SCAN -
                              overwrite their own sprites as ever)

Sources: the generated out/*_gen.inc tables and the few loose layout
constants in src/x16-dash.asm / src/x16-draw.asm. Every value baked
here is the same value the deleted init loops wrote.
"""
import re, sys, pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
GEN = [ROOT/'out'/f for f in (
    'scanner_gen.inc','dashbars_gen.inc','bevel_gen.inc','dashstatic_gen.inc',
    'mnemonics_gen.inc','missiles_gen.inc','blips_gen.inc','trumbles_gen.inc')]
SRC = [ROOT/'src'/'x16-dash.asm', ROOT/'src'/'x16-draw.asm']

# ---- parse `NAME = expr` constants (iterate until the symbol table settles)
consts = {}
lines_all = []
for f in GEN + SRC:
    lines_all += open(f).read().split('\n')
pend = []
for l in lines_all:
    m = re.match(r'^(\w+)\s*=\s*([^;]+?)\s*(?:;.*)?$', l)
    if m: pend.append((m.group(1), m.group(2)))
for _ in range(4):
    for n, e in pend:
        if n in consts: continue
        try: consts[n] = eval(re.sub(r'\$([0-9A-Fa-f]+)', r'0x\1', e), {}, dict(consts))
        except Exception: pass

# ---- parse the labelled .byte tables from the gen incs
tables = {}
for f in GEN:
    cur = None
    for l in open(f):
        m = re.match(r'^(\w+):', l)
        if m: cur = m.group(1); tables.setdefault(cur, []); continue
        m = re.match(r'^\s*\.byte\s+([^;]+)', l)
        if m and cur:
            for tok in m.group(1).split(','):
                tok = tok.strip()
                if not tok: continue
                v = eval(re.sub(r'\$([0-9A-Fa-f]+)', r'0x\1', tok), {}, dict(consts))
                tables[cur].append(v & 0xFF)

def T(n): return tables[n]
def C(n): return consts[n]

# ---- SPRPAL.BIN: entries 16..239 -------------------------------------------
PAL_BASE = 16
pal = bytearray(2 * (240 - PAL_BASE))
def pal_put(entry, data):
    off = (entry - PAL_BASE) * 2
    assert 0 <= off and off + len(data) <= len(pal), entry
    pal[off:off+len(data)] = bytes(data)
pal_put(16,  T('scanner_palette'))                    # window 1
pal_put(C('DASHBARS_PAL_ENTRY'),  T('dashbars_palette'))
pal_put(C('DASHBARS_PAL_ENTRY2'), T('dashbars_palette2'))
pal_put(C('BEVEL_PAL_ENTRY'), T('bevel_palette'))     # window 3
pal_put(C('BEVEL_PAL_ENTRY') + 11, [0xCD, 0x0C])      # entry 59: the frame grey
                                                      #   (bevel_init's hand poke)
pal_put(72, [0xD9, 0x09, 0xD9, 0x0E])                 # the compass ball pair
pal_put(12 * 16 + 8, [0xC6, 0x0F, 0x63, 0x0A])        # the Stellar Compass's
                                                      #   pair: window 12's 8/9
                                                      #   (unused by its blips),
                                                      #   the sun's FC6 front /
                                                      #   A63 behind
pal_put(C('DASHSTATIC_PAL_ENTRY'), T('dashstatic_palette'))
pal_put(C('MNEM_PAL_ENTRY'), T('mnem_palette'))
pal_put(C('MISS_PAL_ENTRY'), T('missiles_palette'))
bp = T('blip_palette')
for q in range(C('BLIP_NPAL')):                       # windows 8-14: 2 entries each
    pal_put((8 + q) * 16, bp[q*4:(q+1)*4])
tp = T('trumb_palette')                               # the Trumbles: windows 8-11's
for k in range(C('TRUMB_COLOURS')):                   #   entries 2-15, a colourway each
    n = C('TRUMB_PAL_BYTES')
    pal_put(C('TRUMB_PAL_ENTRY') + k * 16, tp[k*n:(k+1)*n])

# ---- SPRATR.BIN: sprites 0..127, 8 bytes each ------------------------------
atr = bytearray(1024)
claimed = set()
def rec(addr8, img_lo, img_hi, x, xh, y, b7):
    assert addr8 % 8 == 0 and 0 <= addr8 < 1024, addr8
    assert addr8 not in claimed, f"overlap at {addr8}"
    claimed.add(addr8)
    atr[addr8:addr8+8] = bytes([img_lo, img_hi, x & 0xFF, xh, y & 0xFF, 0, 0, b7])
def spr(n, *a): rec(n * 8, *a)

# the scanner dish halves (sprites 26/27), frame 0, hidden
spr(26, C('SCANNER_DISH_IMG_LO'), C('SCANNER_DISH_IMG_HI'), C('SCN_LX'), 0, C('SCN_Y'), 0xF1)
spr(27, C('SCANNER_DISH_IMG_LO'), C('SCANNER_DISH_IMG_HI'), C('SCN_RX'), 0, C('SCN_Y'), 0xF1)
# the scanner's 2x range label (the atlas tail), hidden: scanner_live shows it
#   while scan_zoom is up
spr(C('SCN_ZOOM_SPR'), C('SCANNER_ZOOM_IMG_LO'), C('SCANNER_ZOOM_IMG_HI'),
    C('SCANNER_ZOOM_X'), 0, C('SCANNER_ZOOM_Y'), C('SCANNER_ZOOM_B7'))
# the nine bars, level 0, at their published attribute addresses
for i in range(C('DASHBARS_COUNT')):
    addr = ((T('dashbars_attr_mid')[i] << 8) | T('dashbars_attr_lo')[i]) - 0xFC00
    rec(addr, T('dashbars_img_lo')[0], T('dashbars_img_hi')[0],
        T('dashbars_base_x')[i], T('dashbars_base_xh')[i],
        T('dashbars_base_y')[i] + C('DBAR_OY'), T('dashbars_b7')[i])
# the missile row: the arrow icon + four empty blocks
spr(38, C('MISS_ICON_IMG_LO'), C('MISS_ICON_IMG_HI'), C('MISS_ICON_X'), 0,
    C('MISS_ICON_Y'), C('MISS_ICON_B7'))
for s in range(1, 5):
    spr(3 + s, T('miss_blk_img_lo')[0], T('miss_blk_img_hi')[0],
        T('miss_slot_x')[s], 0, C('MISS_BLK_Y'), C('MISS_BLK_B7'))
# the bevels
for i in range(C('BEVEL_SPRITES')):
    spr(T('bevel_spr_num')[i], T('bevel_img_lo')[i], T('bevel_img_hi')[i],
        T('bevel_spr_x')[i], T('bevel_spr_xh')[i], T('bevel_spr_y')[i],
        T('bevel_spr_b7')[i])
# the static labels
for i in range(C('DASHSTATIC_SPRITES')):
    spr(T('dashstatic_spr_num')[i], T('dashstatic_img_lo')[i], T('dashstatic_img_hi')[i],
        T('dashstatic_spr_x')[i], T('dashstatic_spr_xh')[i], T('dashstatic_spr_y')[i],
        T('dashstatic_spr_b7')[i])
# the mnemonic lamps, dim frame
for i in range(C('MNEM_COUNT')):
    spr(T('mnem_spr_num')[i], T('mnem_dim_lo')[i], T('mnem_dim_hi')[i],
        T('mnem_spr_x')[i], T('mnem_spr_xh')[i], T('mnem_spr_y')[i], C('MNEM_B7'))

out = ROOT/'out'/'disk'
(out/'SPRPAL.BIN').write_bytes(bytes([0x20, 0xFA]) + bytes(pal))
(out/'SPRATR.BIN').write_bytes(bytes([0x00, 0xFC]) + bytes(atr))

# ---- the filtered runtime-only includes ------------------------------------
# The asm modules include *_rt.inc: the same generated file minus the
# init-only tables baked above (which would otherwise still assemble,
# unreferenced, into RODATA). The full *_gen.inc stays this script's
# source of truth.
INIT_ONLY = {
    'scanner_gen':   ['scanner_palette'],
    'dashbars_gen':  ['dashbars_palette', 'dashbars_palette2',
                      'dashbars_base_x', 'dashbars_base_xh',
                      'dashbars_base_y', 'dashbars_b7'],
    'bevel_gen':     ['bevel_palette', 'bevel_img_lo', 'bevel_img_hi',
                      'bevel_spr_x', 'bevel_spr_xh', 'bevel_spr_y',
                      'bevel_spr_b7'],
    'dashstatic_gen':['dashstatic_palette', 'dashstatic_img_lo',
                      'dashstatic_img_hi', 'dashstatic_spr_x',
                      'dashstatic_spr_xh', 'dashstatic_spr_y',
                      'dashstatic_spr_b7'],
    'mnemonics_gen': ['mnem_palette', 'mnem_spr_x', 'mnem_spr_xh',
                      'mnem_spr_y'],
    'missiles_gen':  ['missiles_palette'],
    'blips_gen':     ['blip_palette', 'blip_pal_lo'],
    'trumbles_gen':  ['trumb_palette'],
}
dropped = 0
for stem, drops in INIT_ONLY.items():
    outl, skip = [], False
    for l in open(ROOT/'out'/f'{stem}.inc'):
        m = re.match(r'^(\w+):', l)
        if m:
            skip = m.group(1) in drops
            if skip:
                outl.append(f'; ({m.group(1)} baked into SPRPAL/SPRATR)\n')
                continue
        if skip:
            if re.match(r'^\s*\.byte', l):
                dropped += len(re.findall(r'[^,\s;]+', re.match(r'^\s*\.byte\s+([^;]*)', l).group(1)))
                continue
            skip = False
        outl.append(l)
    (ROOT/'out'/f'{stem}_rt.inc').write_text(''.join(outl))
print(f"SPRPAL.BIN {len(pal)} B (entries {PAL_BASE}-239), "
      f"SPRATR.BIN {len(atr)} B ({len(claimed)} sprite records), "
      f"{dropped} table bytes filtered from the _rt includes")
