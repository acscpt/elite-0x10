#!/usr/bin/env python3
"""contracts_text.py - the contracts board's texts, and their encoder.

The texts of the contracts board's requests (x16-contracts) are in
assets/contracts/texts.txt, a plain file made to be edited: a
government's openings, opening turns, closings, closing tags,
euphemisms (a removal's headline), wet work, a removal's last word (wetwork
done) and dial-up connect lines together, in its one voice, then each contract
type's headlines, cores, twists and last word (done), the classified jobs'
headlines, cores, twists and last word, the
classified sign-offs, and the Words: the goat soup tables. Its
header says how it is laid out. This module reads it, has
tools/contracts_soup.py check every line, and encodes it. The In flight::
lines, the space view's spawn announcements, are plain strings,
not encoded: flight() writes them in capitals to context_flight.inc beside
the encoded texts' include, for the strings bank.

The encoder packs them into the contracts' text banks, BANK_CONTEXT and the
banks after it (CONTEXT.BIN, BANKS banks), for x16-contracts to decode; the
first three are written to the include x16-contracts' CTXBANK assembles, the
fourth to context_text4.inc, for CTX4BANK (a segment cannot run past $FFFF):

    0           the end of a string
    1 to 8      a field: 1 the tonnes, count or survey's hours, 2 the goods,
                3 a name, 5 the destination, 6 the time allowed in hours,
                7 an organisation, 8 the journey's estimate in hours
                (4 was the government's euphemism, now a list of its own)
    9           <a>: "a" or "an", by the first letter of what follows
    10          <here>: the issuing station's system name
    11          <hereian>: its adjective; drop a final E or I, add "ian"
    12          <coined>: an invented word, two or three system-name pairs
    13 to 28    a Words table, 0 to 15: pick one of its five options
    29 n        Words table 16 + n
    30 n        extended phrase 128 + n; each further 30 before n moves on
                a page of 256
    31          reserved
    32 to 126   a character, as it is
    128 to 255  phrase 0 to 127

The phrases are the substrings that save the most (starting at a word),
chosen greedily; a phrase is plain characters, never a field or a word. Each
list (a slot's variants) is a count and a far pointer to an array of far
pointers, one per variant. A far pointer is two bytes: the offset in its bank
(13 bits) and, in the top three bits, the bank less BANK_CONTEXT. No string
crosses a bank.

The lists, by CTX_L_ number (0 to 63 as before, the rest after them):

    L_OPEN   0   openings, by government        L_OTURN  64  opening turns
    L_CLOSE  8   closings                       L_CTAG   72  closing tags
    L_EUPH  16   euphemisms                     L_TWIST  80  twists, types 1-13
    L_WET   24   wet work                       L_CTWIST 93  classified twists,
    L_HEAD  32   headlines, types 1 to 13                    by subtype
    L_CORE  45   cores, types 1 to 13           L_CONNECT 98 the dial-up's connect
    L_CCORE 58   classified cores, by subtype                lines, by government
    L_SIGN  63   sign-offs                      L_DANGER 106 a dangerous
                                                             destination's twists
                                                L_CHEAD 107  classified headlines,
                                                             by subtype
                                                L_DONE  112  the last word on the
                                                             docking screen, types
                                                             1 to 13
                                                L_CDONE 125  classified, by subtype
                                                L_GDONE 130  a removal's, by
                                                             government
                                                L_WORD  138  Words table 0 on,
                                                             five options each

What x16-contracts must do with them (contracts_soup.py is the reference,
output for output):

  * One time in two an opening gains a turn, a core a twist, a closing a
    tag; a classified closing is a sign-off one time in two.
  * A job complete has its last word on the docking screen, its done list's
    variant (rnd * n) >> 8 from its generator as the one-in-twos left it.
  * A board shuffles each list it uses once and deals from it in order.
  * Words codes recurse (at most four deep): pick an option of the table
    with the goat soup thresholds (0x33, 0x66, 0x99, 0xCC), then decode it.
  * Decode into a buffer, then settle each <a>, then page the buffer.
  * CTX_W_SPECIALITY may be swapped for the system description's phrase.

    python3 tools/contracts_text.py out/context_text.inc

reads assets/contracts/texts.txt and writes the include that x16-contracts'
CTXBANK segment assembles, with the constants that name the lists (CTX_L_*),
the Words tables (CTX_W_*), the codes (CTX_TK_*) and the phrase table
(CTX_PHR).
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEXTS = os.path.join(ROOT, 'assets', 'contracts', 'texts.txt')
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

GOVS = ["Anarchy", "Feudal", "Multi-Government", "Dictatorship", "Communist", "Confederacy", "Democracy", "Corporate State"]
VOICE = ["blunt, lawless, gallows humour", "honour, houses, oaths and dungeons", "rival governments, coups and mutual denial",
         "the Leader's will, and fear", "the collective, its quotas and its plans", "member worlds, charters and politeness",
         "the public interest, discretion and spin", "clients, stakeholders and HR"]
# the types, in the order of the board's CT_ numbers (1 to 13): name, label, track, what
# (the label is the CT_ constant's name, and check_order() holds the table to them)
TYPE_META = [
    ("Freight", "FREIGHT", "Courier", "a tonnage of goods to deliver"),
    ("Courier", "COURIER", "Courier", "a package, which takes no room"),
    ("Passenger", "PASSNGR", "Courier", "a passenger, who takes the hold"),
    ("Express", "EXPRESS", "Courier", "a small tonnage, against a tight clock"),
    ("Diplomatic pouch", "DIPLOMAT", "Courier", "a pouch for an envoy; lateness is an incident"),
    ("VIP", "VIP", "Courier", "a passenger who pays better, and is followed"),
    ("Supply", "SUPPLY", "Courier", "goods we buy ourselves and bring"),
    ("Salvage", "SALVAGE", "Courier", "minerals or alloys, mined or scooped"),
    ("Survey", "SURVEY", "Courier", "hours to spend in the destination's space"),
    ("Patrol", "PATROL", "Bounty Hunter", "pirates to kill in the destination's space"),
    ("Bounty", "BOUNTY", "Bounty Hunter", "a named pirate to kill"),
    ("Contraband", "CONTRBND", "Covert", "illegal goods to deliver"),
    ("Fugitive", "FUGITIVE", "Covert", "a passenger fleeing the law"),
]
# the classified jobs, by subtype (the removal's core is the government's wet work)
CLASS_META = [
    ("Covert delivery", "a package, with hunters on the way"),
    ("Recovery", "a canister to find and scoop"),
    ("Extraction", "a passenger who is pursued"),
    ("Interception", "a courier ship to kill, and what it drops to scoop"),
]
GOV_PARTS = ("openings", "opening turns", "closings", "closing tags", "euphemisms", "wetwork", "wetwork done", "connect")
TYPE_PARTS = ("headlines", "cores", "twists", "done")
CLASS_PARTS = ("headlines", "cores", "twists", "done")
FLIGHT_PARTS = ("target", "courier ship", "canister", "pursuers", "police")    # In flight::, four lines each, in this order


def parse(path=TEXTS):
    """Read the texts file: {header: {part: [variants]}}, checked for shape.
    Under Words::, each part is a goat soup table, kept in file order."""
    data, head, part, lineno = {}, None, None, 0
    known = {g.lower(): g for g in GOVS}
    known.update({t[0].lower(): t[0] for t in TYPE_META})
    known.update({c[0].lower(): c[0] for c in CLASS_META})
    known['sign-offs'] = 'Sign-offs'
    known['dangerous'] = 'Dangerous'
    known['in flight'] = 'In flight'
    known['words'] = 'Words'
    parts = set(GOV_PARTS + TYPE_PARTS + FLIGHT_PARTS + ('lines',))

    def fail(msg):
        sys.exit(f"{path}:{lineno}: {msg}")
    for lineno, line in enumerate(open(path), 1):
        line = line.rstrip('\n').rstrip()
        if not line.strip() or line.lstrip().startswith('#'):
            continue
        if line[0] in ' \t':                                       # carries on the variant above
            if not part or not data[head][part]:
                fail("a carried-on line with no variant above it")
            data[head][part][-1] += ' ' + line.strip()
            continue
        m = re.fullmatch(r'(.+?)::', line)
        if m:
            name = m.group(1).strip().lower()
            if head == 'Words' and name not in known:
                if not re.fullmatch(r'[a-z]+', name) or name in parts:
                    fail(f"a Words table needs a plain lower-case name, not {m.group(1)!r}")
                part = name
                if part in data[head]:
                    fail(f"Words table {name}:: a second time")
                data[head][part] = []
            elif name in parts:
                if not head or head == 'Words':
                    fail(f"{m.group(1)}:: before any government or type")
                part = name
                data[head].setdefault(part, [])
            elif name in known:
                head, part = known[name], None
                if head in data:
                    fail(f"{head}:: a second time")
                data[head] = {}
            else:
                fail(f"no government, type or part called {m.group(1)!r}")
            continue
        if not part:
            fail("a variant before any part (openings::, cores:: ...)")
        data[head][part].append(line.strip())
    for g in GOVS:
        for pt in GOV_PARTS:
            if not data.get(g, {}).get(pt):
                sys.exit(f"{path}: {g}:: has no {pt}::")
    for t in TYPE_META:
        for pt in TYPE_PARTS:
            if not data.get(t[0], {}).get(pt):
                sys.exit(f"{path}: {t[0]}:: has no {pt}::")
    for c in CLASS_META:
        for pt in CLASS_PARTS:
            if not data.get(c[0], {}).get(pt):
                sys.exit(f"{path}: {c[0]}:: has no {pt}::")
    if not data.get('Sign-offs', {}).get('lines'):
        sys.exit(f"{path}: Sign-offs:: has no lines::")
    if not data.get('Dangerous', {}).get('lines'):
        sys.exit(f"{path}: Dangerous:: has no lines::")
    for pt in FLIGHT_PARTS:
        if len(data.get('In flight', {}).get(pt, [])) != 4:
            sys.exit(f"{path}: In flight:: needs four lines in {pt}::")
    if not data.get('Words'):
        sys.exit(f"{path}: Words:: has no tables")
    return data


# the texts by kind, a list for each government or type
_D = parse() if os.path.exists(TEXTS) else None
if _D:
    OPEN = [_D[g]['openings'] for g in GOVS]
    TURN = [_D[g]['opening turns'] for g in GOVS]
    CLOSE = [_D[g]['closings'] for g in GOVS]
    TAG = [_D[g]['closing tags'] for g in GOVS]
    EUPH = [_D[g]['euphemisms'] for g in GOVS]
    WET = [_D[g]['wetwork'] for g in GOVS]
    TYPES = [(n, l, tr, w, _D[n]['headlines'], _D[n]['cores']) for n, l, tr, w in TYPE_META]
    CLASS = [(n, w, _D[n]['cores']) for n, w in CLASS_META]
    TWIST = [_D[n]['twists'] for n, _, _, _ in TYPE_META]          # by type, beside TYPES
    CTWIST = [_D[n]['twists'] for n, _ in CLASS_META]               # by subtype, beside CLASS
    SIGNOFF = _D['Sign-offs']['lines']
    WORDS = _D['Words']


# ---- the encoder ------------------------------------------------------------

FIELD = {'tonnes': 1, 'count': 1, 'survey': 1, 'goods': 2, 'name': 3, 'dest': 5, 'hours': 6, 'org': 7, 'est': 8}
SPECIAL = {'a': 9, 'here': 10, 'hereian': 11, 'coined': 12}
TK_WORD, TK_WORDX, TK_PHRX = 13, 29, 30         # 13 to 28 tables 0 to 15; 29 n beyond
BANKS = 4                                       # banks 35 to 38: CTXBANK has the first three, CTX4BANK the fourth
BANK = 0x2000
L_OPEN, L_CLOSE, L_EUPH, L_WET, L_HEAD, L_CORE, L_CCORE, L_SIGN = 0, 8, 16, 24, 32, 45, 58, 63
L_OTURN, L_CTAG, L_TWIST, L_CTWIST, L_CONNECT, L_DANGER, L_CHEAD = 64, 72, 80, 93, 98, 106, 107
L_DONE, L_CDONE, L_GDONE, L_WORD = 112, 125, 130, 138


def txt(v):
    return v[0] if isinstance(v, tuple) else v


def check_order(src=os.path.join(ROOT, 'src', 'x16-contracts.asm')):
    """The lists are picked by type number, so TYPE_META must run in the
    order of the contracts bank's CT_ constants: stop the build if not."""
    ct = {m.group(1): int(m.group(2)) for m in
          re.finditer(r'^CT_(\w+)\s*=\s*(\d+)', open(src).read(), re.M)}
    bad = [f"{t[0]} is type {n}, but CT_{t[1]} is {ct.get(t[1], 'missing')}"
           for n, t in enumerate(TYPE_META, 1) if ct.get(t[1]) != n]
    if bad:
        sys.exit('contracts_text: TYPE_META is out of step with ' + src + ':\n  ' + '\n  '.join(bad))


def lists(d=None):
    """Every list, in the order of their CTX_L_ numbers, from the parsed
    texts (the default file's if none are given)."""
    d = d or _D
    out = [d[g]['openings'] for g in GOVS]
    out += [d[g]['closings'] for g in GOVS]
    out += [d[g]['euphemisms'] for g in GOVS]
    out += [d[g]['wetwork'] for g in GOVS]
    out += [d[t[0]]['headlines'] for t in TYPE_META]               # the headlines, types 1 to 13
    out += [d[t[0]]['cores'] for t in TYPE_META]                   # the cores, types 1 to 13
    out += [d['Covert delivery']['cores'], d['Recovery']['cores'], d['Extraction']['cores'], [],
            d['Interception']['cores']]                             # by subtype (a removal's: the wet work)
    out += [d['Sign-offs']['lines']]
    assert len(out) == L_OTURN
    out += [d[g]['opening turns'] for g in GOVS]
    out += [d[g]['closing tags'] for g in GOVS]
    out += [d[t[0]]['twists'] for t in TYPE_META]                  # the twists, types 1 to 13
    out += [d['Covert delivery']['twists'], d['Recovery']['twists'], d['Extraction']['twists'], [],
            d['Interception']['twists']]                            # by subtype (a removal has none)
    assert len(out) == L_CONNECT
    out += [d[g]['connect'] for g in GOVS]                          # the dial-up's connect lines, by government
    assert len(out) == L_DANGER
    out += [d['Dangerous']['lines']]                                # a dangerous destination's twist
    assert len(out) == L_CHEAD
    out += [d['Covert delivery']['headlines'], d['Recovery']['headlines'], d['Extraction']['headlines'], [],
            d['Interception']['headlines']]                         # by subtype (a removal's: the euphemism)
    assert len(out) == L_DONE
    out += [d[t[0]]['done'] for t in TYPE_META]                     # the last word, types 1 to 13
    out += [d['Covert delivery']['done'], d['Recovery']['done'], d['Extraction']['done'], [],
            d['Interception']['done']]                              # by subtype (a removal's: the government's)
    out += [d[g]['wetwork done'] for g in GOVS]                     # a removal's, by government
    assert len(out) == L_WORD
    out += list(d['Words'].values())                                # the tables, in file order
    return out


def check(path):
    """Every rule, by tools/contracts_soup.py: ASCII, no colons or dashes,
    known fields where they exist, budgets with every field and word at its
    longest, five options a table, no doubled words or wrong articles in any
    expansion, and the rest. Then a cross-check that both readers of the
    file see the same variants, so they cannot drift apart."""
    import contracts_soup
    book = contracts_soup.parse(path)
    errors, warnings = contracts_soup.check(book)
    for w in warnings:
        print("contracts_text: warning: " + w)
    if errors:
        sys.exit("contracts_text:\n  " + "\n  ".join(errors))
    d = parse(path)
    mine = sorted(t for l in lists(d) for t in l)
    theirs = sorted([v.text for g in book.governments.values() for vs in g.values() for v in vs] +
                    [v.text for t in list(book.types.values()) + list(book.classified.values())
                     for vs in t.values() for v in vs] +
                    [v.text for v in book.signoffs] + [v.text for v in book.dangerous] +
                    [v.text for vs in book.words.values() for v in vs])
    if mine != theirs:
        sys.exit("contracts_text: this reader and contracts_soup.py read the texts differently")
    if len(d['Words']) > 16 + 256:
        sys.exit("contracts_text: more Words tables than codes 13 to 29 can name")
    if len(lists(d)) > 256:
        sys.exit("contracts_text: more than 256 lists, and a list's number is a byte")


def items(t, words):
    """A text as runs of characters, fields (numbers) and words (('T', bytes))."""
    out = []
    for part in re.split(r'(\{\w+\}|<\w+>)', t):
        if not part:
            continue
        m = re.fullmatch(r'\{(\w+)\}', part)
        if m:
            out.append(FIELD[m.group(1)])
            continue
        m = re.fullmatch(r'<(\w+)>', part)
        if m:
            w = m.group(1)
            if w in SPECIAL:
                out.append(('T', bytes([SPECIAL[w]])))
            else:
                n = words.index(w)
                out.append(('T', bytes([TK_WORD + n]) if n < 16 else bytes([TK_WORDX, n - 16])))
            continue
        out.append(part)
    return out


def choose(texts, most=128 + 256):
    """Greedy phrase choice: the substring that saves the most, again and
    again, over substrings of 2 to 24 characters that start at a word (or the
    space before it). The first 128 cost a byte where they are used, the rest
    two ({30} and the number)."""
    phrases = []
    while len(phrases) < most:
        cost = 1 if len(phrases) < 128 else 2
        count = {}
        for t in texts:
            for it in t:
                if not isinstance(it, str):
                    continue
                n = len(it)
                for i in range(n):
                    if i and it[i - 1] != ' ' and it[i] != ' ':
                        continue
                    for ln in range(2, min(24, n - i) + 1):
                        c = it[i:i + ln]
                        count[c] = count.get(c, 0) + 1
        best, gain = None, 0
        for c, k in count.items():
            g = k * (len(c) - cost) - (len(c) + 3)
            if g > gain:
                best, gain = c, g
        if not best:
            break
        k = len(phrases)
        phrases.append(best)
        for t in texts:
            new = []
            for it in t:
                if isinstance(it, str) and best in it:
                    parts = it.split(best)
                    for j, p in enumerate(parts):
                        if p:
                            new.append(p)
                        if j < len(parts) - 1:
                            new.append(('P', k))
                else:
                    new.append(it)
            t[:] = new
    return phrases


def code(t):
    b = bytearray()
    for it in t:
        if isinstance(it, str):
            b += it.encode('ascii')
        elif isinstance(it, int):
            b.append(it)
        elif it[0] == 'T':
            b += it[1]
        else:
            k = it[1]
            if k < 128:
                b.append(128 + k)
            else:
                b += bytes([TK_PHRX] * (1 + (k - 128) // 256) + [(k - 128) % 256])
    return bytes(b) + b'\0'


def flight(d, out):
    """The In flight:: lines for x16-contracts' CSTRBANK: the rest of con_mtab
    (a word a message, CM_SEEN on: four lines a part, in FLIGHT_PARTS' order),
    then the strings, in capitals as the space view's messages are, {name}
    as the message printer's code 2 (the target's name)."""
    lines = [t for pt in FLIGHT_PARTS for t in d['In flight'][pt]]
    with open(out, 'w') as f:
        f.write("; GENERATED by tools/contracts_text.py - the in-flight messages (texts.txt's\n"
                "; In flight::), for x16-contracts' CSTRBANK: the rest of con_mtab, then the\n"
                "; strings, in capitals, {name} as code 2\n")
        f.write("        .word   " + ", ".join(f"m_seen{i}" for i in range(len(lines))) + "\n")
        for i, t in enumerate(lines):
            bits = []
            for k, piece in enumerate(t.split('{name}')):
                if k:
                    bits.append('2')
                if piece:
                    bits.append('"' + piece.upper() + '"')
            f.write(f"m_seen{i}: .byte {', '.join(bits + ['0'])}\n")


def build(path=TEXTS):
    check_order()
    check(path)
    d = parse(path)
    ls = lists(d)
    words = list(d['Words'])
    texts = [items(t, words) for l in ls for t in l]
    phrases = choose(texts)
    blob = bytearray(BANKS * BANK)
    pos = 0

    def far(off):
        bank, a = divmod(off, BANK)
        return bytes([a & 0xFF, (a >> 8) | (bank << 5)])

    def place(data):                                               # no string crosses a bank
        nonlocal pos
        if pos // BANK != (pos + len(data) - 1) // BANK:
            pos = (pos // BANK + 1) * BANK
        if pos + len(data) > len(blob):
            sys.exit(f"contracts_text: the texts outgrew their {BANKS} banks; raise BANKS "
                     f"(and CONTEXT.BIN's share of the banks)")
        blob[pos:pos + len(data)] = data
        at = pos
        pos += len(data)
        return at

    table = place(bytes(3 * len(ls)))
    phr = place(bytes(2 * len(phrases)))
    arrays = []
    for l in ls:
        arrays.append(place(bytes(2 * len(l))))
    for i, p in enumerate(phrases):
        blob[phr + 2 * i:phr + 2 * i + 2] = far(place(p.encode('ascii') + b'\0'))
    k = 0
    for i, l in enumerate(ls):
        blob[table + 3 * i] = len(l)
        blob[table + 3 * i + 1:table + 3 * i + 3] = far(arrays[i])
        for j in range(len(l)):
            blob[arrays[i] + 2 * j:arrays[i] + 2 * j + 2] = far(place(code(texts[k])))
            k += 1
    plain = sum(len(t) for l in ls for t in l)
    return blob[:pos], phrases, plain, phr, words, len(ls)


def main():
    """contracts_text.py [texts.txt] out.inc"""
    path = sys.argv[1] if len(sys.argv) > 2 else TEXTS
    blob, phrases, plain, phr, words, nlists = build(path)
    out = sys.argv[-1]
    flight(parse(path), os.path.join(os.path.dirname(out), 'context_flight.inc'))
    with open(out, 'w') as f:
        f.write("; GENERATED by tools/contracts_text.py - the contracts' texts, for\n"
                f"; x16-contracts' CTXBANK (BANK_CONTEXT and the two banks after it; the\n"
                f"; fourth of the {BANKS} is context_text4.inc's)\n")
        for n, v in (('L_OPEN', L_OPEN), ('L_CLOSE', L_CLOSE), ('L_EUPH', L_EUPH), ('L_WET', L_WET),
                     ('L_HEAD', L_HEAD), ('L_CORE', L_CORE), ('L_CCORE', L_CCORE), ('L_SIGN', L_SIGN),
                     ('L_OTURN', L_OTURN), ('L_CTAG', L_CTAG), ('L_TWIST', L_TWIST),
                     ('L_CTWIST', L_CTWIST), ('L_CONNECT', L_CONNECT), ('L_DANGER', L_DANGER), ('L_CHEAD', L_CHEAD),
                     ('L_DONE', L_DONE), ('L_CDONE', L_CDONE), ('L_GDONE', L_GDONE), ('L_WORD', L_WORD), ('L_COUNT', nlists)):
            f.write(f"CTX_{n} = {v}\n")
        for n, v in (('A', SPECIAL['a']), ('HERE', SPECIAL['here']), ('HEREIAN', SPECIAL['hereian']),
                     ('COINED', SPECIAL['coined']), ('WORD', TK_WORD), ('WORDX', TK_WORDX), ('PHRX', TK_PHRX)):
            f.write(f"CTX_TK_{n} = {v}\n")
        for i, w in enumerate(words):
            f.write(f"CTX_W_{w.upper()} = {i}\n")
        f.write(f"CTX_NWORD = {len(words)}\n")
        f.write(f"CTX_MAXVAR = {max(len(l) for l in lists(parse(path)))}\n")
        f.write(f"CTX_PHR = ${phr:04X}\n")
        f.write(f"CTX_NPHR = {len(phrases)}\n")
        f.write(f"CTX_LEN = {len(blob)}\n")
        for i in range(0, min(len(blob), 3 * BANK), 16):
            f.write("        .byte   " + ", ".join(f"${b:02X}" for b in blob[i:i + 16]) + "\n")
    with open(os.path.join(os.path.dirname(out), 'context_text4.inc'), 'w') as f:
        f.write("; GENERATED by tools/contracts_text.py - the contracts' texts' fourth bank,\n"
                "; for x16-contracts' CTX4BANK (a segment cannot run past $FFFF)\n")
        for i in range(3 * BANK, len(blob), 16):
            f.write("        .byte   " + ", ".join(f"${b:02X}" for b in blob[i:i + 16]) + "\n")
    print(f"{out}: {sum(len(l) for l in lists(parse(path)))} texts, {plain:,} characters plain, "
          f"{len(blob):,} bytes packed with {len(phrases)} phrases, {len(words)} Words tables, "
          f"{len(blob) / (BANKS * BANK):.0%} of {BANKS} banks")


if __name__ == '__main__':
    main()
