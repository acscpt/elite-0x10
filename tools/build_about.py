#!/usr/bin/env python3
"""build_about.py - the About screen's text -> ABOUT.BIN (the disk, BANK_ABOUT).

    python3 tools/build_about.py assets/about/about.txt out/disk/ABOUT.BIN
    python3 tools/build_about.py assets/about/about.txt --preview

The text is laid out here, so the 6502 (src/x16-about.asm) only plays a byte
stream through the LCD typewriter:

    $80 | col    the column for the text that follows (XC)
    $10 | slot   the colour: a slot of the screens palette, the cell attribute
    $0A          the next row
    $0C          the next page ("...more", a key, a cleared terminal)
    $00          the end (a key, then back to the disc menu)
    $20-$7E      a printed character

The text file's rules:

  * A line is a paragraph: it word-wraps to the terminal's text column, cells
    1 to 38 of the 40 (the one-cell margin every wide terminal keeps). A line
    indented by two or more spaces is centred, row by row; a line indented by
    one space starts one cell in; any other line starts at column 1. A
    paragraph that opens with "- " hangs its wrapped rows under the text
    after the dash. Runs of spaces inside a line are kept (the title's spaced
    letters); a word wider than the column is an error.

  * A blank line ends a paragraph and prints as an empty row.

  * Markup, within a line or across lines, each marker a toggle: *...* white,
    ~...~ the link blue, and the rest of MARK below; everything unmarked is
    the accent cyan. A different marker inside an open span switches straight
    to its colour (no nesting); the same marker closes back to cyan. The
    markers take no cells and cannot be printed.

  * {version} is the release version, from --version=X (the Makefile reads it
    from .env). A stamp of the build, never of the clock, so a release's bytes
    are the same on any day.

  * Pages are PAGE_ROWS rows (the terminal's rows 2 to 20; rows 0 and 1 are
    the banner band and row 21 takes "...more"). A page prefers to break at
    a blank line, and a blank line never tops a page.
"""
import re, sys

WIDTH = 40            # the LCD terminal's cells
LEFT_COL = 1          # the text column starts here: cells 1 to 38, the
                      #   one-cell margin of every wide terminal (text_jw)
COLS = 38             # the column's width, the wrap
HANG = 2              # a "- " paragraph's wrapped rows hang under its text
PAGE_ROWS = 19        # rows 2 to 20
LOOKBACK = 6          # a page break looks this far back for a blank line

# marker -> the screens palette slot (screen_palette in x16-screens.asm), the
# byte $10 | slot in the stream. The unmarked text is C_CYAN. Not offered: 0
# (black), 8 (the terminal's own base blue), 14 (M-class red, too dark on it)
# and 15 (held for the alert red).
C_CYAN = 2            # S_ACCENT 7CF
MARK = {
    '*': 1,           # S_BODY   DEF  body white: titles, names
    '~': 9,           # S_STAR_O 48F  the link blue: websites
    '#': 3,           # S_NUM    FE9  yellow, the game's number colour
    '%': 4,           # S_DESC   9D9  green, the system description colour
    '^': 12,          # S_STAR_G E94  orange
    '|': 10,          # S_STAR_B 6AF  light blue
    '`': 11,          # S_STAR_F CB6  sand
    '_': 5,           # S_RULE   CCD  grey
    '$': 7,           # S_WHITE  FFF  pure white
    '\\': 6,          # S_WIRE   0FF  the title ship cyan
    '>': 13,          # S_STAR_K D63  red-orange
}


def visible(s):
    return sum(1 for ch in s if ch not in MARK)


def plain(s):
    return ''.join(ch for ch in s if ch not in MARK)


def wrap(body, first, rest, n):
    """Greedy word wrap on the spaces, measuring visible cells. The runs of
    spaces inside a row are kept, the one at a break is dropped. first and
    rest are the widths of the first row and of the rows after it."""
    rows, row, w, gap, width = [], '', 0, '', first
    for tok in re.split(r'( +)', body):
        if not tok:
            continue
        if tok[0] == ' ':
            gap = tok
            continue
        tw = visible(tok)
        if row and w + len(gap) + tw > width:
            rows.append(row)
            row, w, gap, width = '', 0, '', rest
        if tw > width:
            sys.exit(f"about.txt line {n}: {plain(tok)!r} is {tw} cells, the column takes {width}")
        row += gap + tok
        w += len(gap) + tw
        gap = ''
    if row:
        rows.append(row)
    return rows


def layout(raw, n):
    """A paragraph -> its rows as (col, text with markers)."""
    indent = len(raw) - len(raw.lstrip(' '))
    body = raw.strip()
    if indent >= 2:
        return [((WIDTH - visible(r)) // 2, r) for r in wrap(body, COLS, COLS, n)]
    col = LEFT_COL + indent
    hang = HANG if body.startswith('- ') else 0
    rows = wrap(body, COLS - indent, COLS - indent - hang, n)
    return [(col, rows[0])] + [(col + hang, r) for r in rows[1:]]


def paginate(rows):
    pages, page = [], []
    i = 0
    while i < len(rows):
        if not page and rows[i] is None:
            i += 1
            continue
        page.append(rows[i]); i += 1
        if len(page) == PAGE_ROWS and i < len(rows) and rows[i] is not None:
            for back in range(1, LOOKBACK + 1):
                if page[-back] is None:
                    i -= back - 1
                    page = page[:-back]
                    break
            pages.append(page); page = []
        elif len(page) == PAGE_ROWS:
            pages.append(page); page = []
    if page:
        pages.append(page)
    return pages


def encode(text, version=None):
    if '{version}' in text:
        if not version:
            sys.exit('build_about.py: the text stamps {version}; pass --version=X')
        text = text.replace('{version}', version)
    lines = text.split('\n')
    while lines and not lines[-1].strip():
        lines.pop()
    rows = []                          # (col, text with markers) or None for a blank
    for n, raw in enumerate(lines, 1):
        raw = raw.rstrip()
        if not raw.strip():
            rows.append(None)
            continue
        for ch in raw:
            if not (32 <= ord(ch) < 127):
                sys.exit(f"about.txt line {n}: character {ch!r} is not printable ASCII")
        rows.extend(layout(raw, n))
    pages = paginate(rows)
    out = bytearray()
    colour = C_CYAN
    for p, page in enumerate(pages):
        if p:
            out.append(0x0C)
            if colour != C_CYAN:         # a span that crossed the page break
                out.append(0x10 | colour)
        for r, row in enumerate(page):
            if r:
                out.append(0x0A)
            if row is None:
                continue
            col, body = row
            out.append(0x80 | col)
            for ch in body:
                if ch in MARK:
                    colour = C_CYAN if colour == MARK[ch] else MARK[ch]
                    out.append(0x10 | colour)
                else:
                    out.append(ord(ch))
    out.append(0x00)
    if colour != C_CYAN:
        sys.exit("about.txt: a colour span is left open at the end")
    return pages, out


def preview(pages):
    ruler = ''.join(str(c % 10) for c in range(WIDTH))
    for p, page in enumerate(pages, 1):
        print(f"--- page {p}: {len(page)} rows")
        print(ruler)
        for row in page:
            if row is None:
                print()
                continue
            col, body = row
            print(' ' * col + plain(body))
        print(ruler)


def main():
    version = next((a.split('=', 1)[1] for a in sys.argv[1:] if a.startswith('--version=')), None)
    args = [a for a in sys.argv[1:] if a != '--preview' and not a.startswith('--version=')]
    src = args[0]
    dst = args[1] if len(args) > 1 else None
    pages, stream = encode(open(src).read(), version)
    if len(stream) > 0x2000 - 2:
        sys.exit(f"ABOUT.BIN: {len(stream)} bytes, the bank takes {0x2000 - 2}")
    if dst:
        with open(dst, 'wb') as f:
            f.write(b'\x00\xa0' + bytes(stream))
        print(f"{dst}: {len(stream)} bytes, {len(pages)} pages of up to {PAGE_ROWS} rows ("
              + ", ".join(str(len(p)) for p in pages) + ")")
    if '--preview' in sys.argv or not dst:
        preview(pages)


if __name__ == '__main__':
    main()
