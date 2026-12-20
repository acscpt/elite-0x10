#!/usr/bin/env python3
"""build_vram_table.py - where each VRAM asset sits in ELITE-0X10.DAT.

  build_vram_table.py <diskdir> <out.inc>

The game can load from one file, ELITE-0X10.DAT, instead of the separate files
in out/disk. That file is every bank image laid out bank by bank from bank 1,
each in its own slot padded to 8 KB (a slot spans as many banks as the image
needs: DASHBASE two, the music thirteen), then the VRAM assets back to back
from the first free bank. One KERNAL LOAD into bank 1 puts the whole file in
place (the KERNAL steps banks at $C000), and the resident boot then copies each
VRAM asset out of its tail banks into VRAM from the table this script writes,
to the same destinations that the separate files load to.

The table is assembled into the boot bank, so every build has it. The bank
numbers come from the source (src/x16-mem.inc, src/x16-defs.inc), so the layout
follows the build. Only the VRAM assets' lengths are needed, which the art
tools produce before the link - except DASHSPR.BIN, a link output, whose length
is the linker area's size (cfg DASHSPRIMG, $0900). A bank image that is not
linked yet counts as one bank.
"""

import os
import re
import sys

BANK_SIZE = 0x2000
DASHSPR_LEN = 0x0900

# the bank images the game link itself writes, each one $2000 cfg area: the
# table is made before that link (the boot bank assembles it), so a new one is
# not on the disk yet - it counts as its one bank
LINK_BANK_PARTS = {'BOOTBANK.BIN', 'SCRBANK.BIN', 'DOCKBANK.BIN', 'FILEIO.BIN',
                   'HYPER.BIN', 'HANGAR.BIN', 'LAUNCH.BIN', 'COMMS.BIN',
                   'ROUTE.BIN', 'MISSION.BIN', 'CONTRACT.BIN',
                   'CONTEXT.BIN', 'CONSTR.BIN'}

# bank images: file -> the bank constant that names its first bank
BANK_PARTS = [
    ('BLUEPRT.BIN', 'BANK_BLUEPRINTS'),
    ('TOKENS.BIN',  'TOKEN_BANK'),
    ('SCRBANK.BIN', 'BANK_SCREENS'),
    ('DOCKBANK.BIN', 'BANK_DOCKED'),
    ('BOOTBANK.BIN', 'BOOT_BANK'),
    ('FILEIO.BIN',  'BANK_DISKIO'),
    ('DASHBASE.BIN', 'BANK_DASHBASE'),
    ('ZSMKIT.BIN',  'BANK_ZSMKIT'),
    ('DANUBE.ZSM',  'BANK_MUSIC'),
    ('TITLE.ZSM',   'BANK_TITLE'),
    ('HYPER.BIN',   'BANK_HYPER'),
    ('HANGAR.BIN',  'BANK_HANGAR'),
    ('LAUNCH.BIN',  'BANK_LAUNCH'),
    ('COMMS.BIN',   'BANK_COMMS'),
    ('ROUTE.BIN',   'BANK_ROUTE'),
    ('MISSION.BIN', 'BANK_MISSIONS'),
    ('CONTRACT.BIN', 'BANK_CONTRACTS'),
    ('CONTEXT.BIN', 'BANK_CONTEXT'),
    ('CONSTR.BIN',  'BANK_CONSTR'),
    ('VOICE.BIN',   'BANK_VOICE'),
    ('ABOUT.BIN',   'BANK_ABOUT'),
]

# VRAM assets: file -> the VRAM constant (or a literal), in the boot's order
VRAM_PARTS = [
    ('SCANNER.BIN',  'VRAM_SCANNER'),
    ('SCANNER2.BIN', 'VRAM_SCANNER2'),
    ('DASHBARS.BIN', 'VRAM_DASHBARS'),
    ('MISSILES.BIN', 'VRAM_MISSILES'),
    ('DASHSPR.BIN',  'VRAM_DASHSPR'),
    ('BLIPS.BIN',    'VRAM_BLIPS'),
    ('TRUMBLES.BIN', 'VRAM_TRUMBLES'),
    ('BEVEL.BIN',    'VRAM_BEVEL'),
    ('STATIC.BIN',   'VRAM_DASHSTATIC'),
    ('SPRPAL.BIN',   0x1FA20),
    ('SPRATR.BIN',   0x1FC00),
    ('MNEM.BIN',     'VRAM_MNEM'),
]


def constants():
    """BANK_* / VRAM_* / BOOT_BANK / TOKEN_BANK / BANK_DISKIO from the source."""
    here = os.path.dirname(os.path.abspath(__file__))
    root = os.path.dirname(here)
    vals = {}
    rx = re.compile(r'^\s*([A-Z_0-9]+)\s*=\s*(\$[0-9A-Fa-f]+|\d+)')
    for f in ('src/x16-mem.inc', 'src/x16-defs.inc'):
        for line in open(os.path.join(root, f)):
            m = rx.match(line)
            if m:
                v = m.group(2)
                vals[m.group(1)] = int(v[1:], 16) if v.startswith('$') else int(v)
    return vals


def body_len(diskdir, name):
    """A LOAD-format file's data length (the 2-byte header stripped)."""
    if name == 'DASHSPR.BIN' and not os.path.exists(os.path.join(diskdir, name)):
        return DASHSPR_LEN
    if name in LINK_BANK_PARTS and not os.path.exists(os.path.join(diskdir, name)):
        if name == 'CONTEXT.BIN':
            return 2 * BANK_SIZE          # the contracts' texts, as they are
                                          #   (three banks are kept for them,
                                          #   and a rebuild counts what is there)
        return BANK_SIZE                  # not linked yet: its one bank
    return os.path.getsize(os.path.join(diskdir, name)) - 2


def layout(diskdir):
    c = constants()
    slots = []            # (name, first bank, banks)
    top = 0
    for name, const in BANK_PARTS:
        bank = c[const]
        n = -(-body_len(diskdir, name) // BANK_SIZE)
        slots.append((name, bank, n))
        top = max(top, bank + n)
    asset_bank = top
    assets = []           # (name, src bank, src addr, vram, len)
    off = 0
    for name, dest in VRAM_PARTS:
        ln = DASHSPR_LEN if name == 'DASHSPR.BIN' else body_len(diskdir, name)
        vram = dest if isinstance(dest, int) else c[dest]
        bank, addr = divmod(off, BANK_SIZE)
        assets.append((name, asset_bank + bank, 0xA000 + addr, vram, ln))
        off += ln
    return slots, asset_bank, assets, off


def write_table(diskdir, out_inc):
    """The table, as an include for the boot bank."""
    slots, asset_bank, assets, _ = layout(diskdir)
    with open(out_inc, 'w') as f:
        f.write("; GENERATED by tools/build_vram_table.py - the VRAM copy table:\n"
                "; source bank, source address, VRAM address (24-bit), length.\n"
                "; The boot copies each asset out of ELITE-0X10.DAT's tail banks.\n")
        f.write(f"PKG_ASSET_BANK = {asset_bank}\n")
        f.write("pkg_copy_tab:\n")
        for name, bank, addr, vram, ln in assets:
            f.write(f"        .byte   {bank}, ${addr & 255:02X}, ${addr >> 8:02X}, "
                    f"${vram & 255:02X}, ${(vram >> 8) & 255:02X}, ${vram >> 16:02X}, "
                    f"${ln & 255:02X}, ${ln >> 8:02X}   ; {name}\n")
        f.write("        .byte   0                  ; end\n")
    print(f"{out_inc}: {len(assets)} VRAM assets from bank {asset_bank}; "
          f"bank slots: " + ", ".join(f"{n}@{b}" + (f"x{k}" if k > 1 else "")
                                       for n, b, k in slots))


if __name__ == '__main__':
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    write_table(sys.argv[1], sys.argv[2])
