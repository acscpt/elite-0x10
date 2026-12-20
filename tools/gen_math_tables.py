#!/usr/bin/env python3
"""Generate Elite math lookup tables as raw .bin files.

Reproduces three BeebAsm-evaluated tables that ca65 cannot compute because
they use floating-point math intrinsics (SIN, ATN, 2^x). The generated .bin
files are deterministic build artifacts (gitignored, like the ca65 out/ and
obj/ output); the MATH_TABLES make rule regenerates them as needed. The files
match what BeebAsm would produce byte-for-byte.

Tables produced:

    data/sne.bin    32 bytes  Sine table for I in 0..31:
                              N = abs(sin((I/64) * 2*pi))
                              if N >= 1: 255
                              else:      int(256 * N + 0.5)

    data/act.bin    32 bytes  Arctan table for I in 0..31:
                              int((128/pi) * atan(I/32) + 0.5)

    data/alogh.bin  256 bytes Antilog high byte for I in 0..255:
                              hi(int(2^((I/2 + 128)/16) + 0.5))

    data/qsq_lo.bin 766 bytes The quarter squares for the port's own
    data/qsq_hi.bin 766 bytes multiplication routines (src/x16-math.asm), low
                              bytes and high bytes, for I in 0..765:
                              int((I - 255)^2 / 4)

The log / logL tables in elite-source.asm are NOT generated here because
those sites have an `IF _MATCH_ORIGINAL_BINARIES` literal-data fallback
that we activate via the build options instead. SNE / ACT / alogh have
no such fallback and require pre-computation.

Usage:

    python3 tools/gen_math_tables.py <out-dir>

Files are written to <out-dir> (the Makefile passes out/data).
"""

import math, sys
from pathlib import Path


def gen_sne():
    """Sine table, 32 bytes."""
    out = bytearray()
    for i in range(32):
        n = abs(math.sin((i / 64) * 2 * math.pi))
        if n >= 1:
            out.append(255)
        else:
            out.append(int(256 * n + 0.5))
    return bytes(out)


def gen_act():
    """Arctan table, 32 bytes."""
    out = bytearray()
    for i in range(32):
        v = int((128 / math.pi) * math.atan(i / 32) + 0.5)
        out.append(v & 0xff)
    return bytes(out)


def gen_alogh():
    """Antilog high byte, 256 bytes."""
    out = bytearray()
    for i in range(256):
        v = int(2 ** ((i / 2 + 128) / 16) + 0.5)
        out.append((v >> 8) & 0xff)
    return bytes(out)


def gen_qsq():
    """The quarter squares f(n) = int(n^2 / 4) for n = -255 to 510, as a table
    of low bytes and a table of high bytes, 766 bytes each."""
    f = [(i - 255) ** 2 // 4 for i in range(766)]
    return bytes(v & 0xff for v in f), bytes(v >> 8 for v in f)


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    OUT_DIR = Path(sys.argv[1])
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    tables = [
        ('sne.bin', gen_sne()),
        ('act.bin', gen_act()),
        ('alogh.bin', gen_alogh()),
        ('qsq_lo.bin', gen_qsq()[0]),
        ('qsq_hi.bin', gen_qsq()[1]),
    ]
    for name, data in tables:
        path = OUT_DIR / name
        path.write_bytes(data)
        print(f'{path}: {len(data)} bytes')


if __name__ == '__main__':
    main()
