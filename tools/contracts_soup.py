#!/usr/bin/env python3
"""
contracts_soup.py - checker and reference generator for the goat soup
contracts board (contracts.txt).

    python3 contracts_soup.py --check              # verify every line
    python3 contracts_soup.py --board Lave         # a real station's board
    python3 contracts_soup.py --board Lave --day 3 --count 8
    python3 contracts_soup.py --sample 12          # contracts from everywhere
    python3 contracts_soup.py --stats              # storage and variety

This is the reference for the X16 implementation: it does exactly what the
game should do, with the same random generator, so a 6502 version can be
compared against it output for output.

  * Random numbers come from the four-byte generator Ian Bell's Text Elite
    uses for goat soup (gen_rnd_number).
  * A Words table has exactly five options, picked with the goat soup
    thresholds (0x33, 0x66, 0x99, 0xCC). Other lists pick with
    (rnd * n) >> 8, which needs only an 8 x 8 multiply.
  * "One time in two" is rnd >= 0x80.
  * A board shuffles each part once (Fisher-Yates, by a generator seeded
    from the board's seed and the part's list number) and deals from it, so
    no variant repeats on a board until its part runs out.
  * Text is expanded into a buffer, fields are filled, then <a> becomes "a"
    or "an" by the next letter. The game then pages the buffer.
  * The dial-up before the board (Board.connect) types at the line speed the
    tech level gives, and ends with the government's connect line, dealt.
  * A destination that is an anarchy is dangerous: its twist is always the
    Dangerous list's, in place of the job's own, and the job pays half as
    much again (the game's pay; the reference's pay is a stand-in).
  * A job complete has the client's last word on the docking screen: its
    done:: line (a removal's the government's wetwork done::), picked with
    (rnd * n) >> 8 by the contract's generator as its one-in-twos left it.
"""

from __future__ import annotations

import argparse
import itertools
import os
import re
import sys
import textwrap
from dataclasses import dataclass, field
from typing import Dict, List, Optional, Tuple

# ============================================================================
# The board's vocabulary: governments, types, fields and budgets
# ============================================================================

GOVERNMENTS = ["Anarchy", "Feudal", "Multi-Government", "Dictatorship",
               "Communist", "Confederacy", "Democracy", "Corporate State"]
ORG_GOVERNMENTS = {"Feudal", "Corporate State"}

# name: (board label, fields the type provides, fields every core must name)
TYPES = {
    "Freight": ("FREIGHT", {"dest", "hours", "tonnes", "goods"}, {"dest", "goods"}),
    "Express": ("EXPRESS", {"dest", "hours", "tonnes", "goods"}, {"dest", "goods"}),
    "Courier": ("COURIER", {"dest", "hours"}, {"dest"}),
    "Diplomatic pouch": ("DIPLOMAT", {"dest", "hours"}, {"dest"}),
    "Passenger": ("PASSNGR", {"dest", "hours", "name", "est"}, {"dest", "name"}),
    "VIP": ("VIP", {"dest", "hours", "name", "est"}, {"dest", "name"}),
    "Supply": ("SUPPLY", {"dest", "hours", "tonnes", "goods"}, {"dest", "goods"}),
    "Salvage": ("SALVAGE", {"dest", "hours", "tonnes", "goods"}, {"dest", "goods"}),
    "Survey": ("SURVEY", {"dest", "hours", "survey"}, {"dest", "survey"}),
    "Patrol": ("PATROL", {"dest", "hours", "count"}, {"dest", "count"}),
    "Bounty": ("BOUNTY", {"dest", "hours", "name"}, {"dest", "name"}),
    "Contraband": ("CONTRBND", {"dest", "hours", "tonnes", "goods"}, {"dest", "goods"}),
    "Fugitive": ("FUGITIVE", {"dest", "hours", "name", "est"}, {"dest", "name"}),
}
CLASSIFIED = {
    "Covert delivery": ({"dest", "hours"}, {"dest"}),
    "Recovery": ({"dest", "hours"}, {"dest"}),
    "Extraction": ({"dest", "hours", "name"}, {"dest", "name"}),
    "Interception": ({"dest", "hours"}, {"dest"}),
}

GOV_PARTS = ["openings", "opening turns", "closings", "closing tags", "euphemisms", "wetwork", "wetwork done", "connect"]
TYPE_PARTS = ["headlines", "cores", "twists", "done"]
CLASSIFIED_PARTS = ["headlines", "cores", "twists", "done"]
FLIGHT_PARTS = ["target", "courier ship", "canister", "pursuers", "police"]   # In flight::, the space view's messages
FLIGHT_COUNT = 4       # lines a flight part: the game picks one with two random bits

FIELD_MAX = {"name": 17, "dest": 8, "goods": 12, "tonnes": 2, "count": 2,
             "survey": 2, "hours": 4, "est": 4, "org": 20}
SPECIAL_MAX = {"here": 8, "hereian": 11, "coined": 6, "a": 2}

BUDGET = {"opening": 190, "closing": 180, "signoff": 80, "headline": 28,
          "euphemism": 28, "core": 260, "wetwork": 220, "request": 640, "connect": 36,
          "danger": 100, "flight": 36, "done": 160}
BOARD_MAX = 8          # warn if a dealt part has fewer variants than this
MAX_DEPTH = 4          # warn if Words nest deeper than this

TOKEN_RE = re.compile(r"<([a-z]+)>")
FIELD_RE = re.compile(r"\{([a-z]+)\}")
DETERMINERS = {"a", "an", "the", "<a>", "his", "her", "its", "their", "our",
               "your", "my", "some", "this", "that", "every", "each"}
VOWELS = "aeiouAEIOU"
AN_EXCEPTIONS = ("heir", "hour", "honest", "honour")          # silent h: an
A_EXCEPTIONS = ("uni", "unan", "use", "usu", "eu", "one", "ur")        # "you" sound: a


def article_for(word: str) -> str:
    w = word.lower()
    if w.startswith(AN_EXCEPTIONS):
        return "an"
    if w.startswith(A_EXCEPTIONS):
        return "a"
    return "an" if w[:1] in "aeiou" else "a"

# ============================================================================
# Parsing
# ============================================================================


@dataclass
class Variant:
    text: str
    line: int


@dataclass
class Book:
    governments: Dict[str, Dict[str, List[Variant]]] = field(default_factory=dict)
    types: Dict[str, Dict[str, List[Variant]]] = field(default_factory=dict)
    classified: Dict[str, Dict[str, List[Variant]]] = field(default_factory=dict)
    signoffs: List[Variant] = field(default_factory=list)
    dangerous: List[Variant] = field(default_factory=list)
    flight: Dict[str, List[Variant]] = field(default_factory=dict)
    words: Dict[str, List[Variant]] = field(default_factory=dict)
    errors: List[str] = field(default_factory=list)


def parse(path: str) -> Book:
    book = Book()
    section: Optional[Tuple[str, str]] = None
    part: Optional[List[Variant]] = None
    raw = open(path, "rb").read().decode("utf-8", errors="replace")
    for number, line in enumerate(raw.splitlines(), start=1):
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if line[0] in " \t":
            if not part:
                book.errors.append(f"line {number}: continuation with nothing to continue")
            else:
                part[-1].text += " " + line.strip()
            continue
        stripped = line.strip()
        if stripped.endswith("::"):
            name = stripped[:-2].strip()
            if name in GOVERNMENTS:
                section, part = ("gov", name), None
                book.governments[name] = {}
            elif name in TYPES:
                section, part = ("type", name), None
                book.types[name] = {}
            elif name in CLASSIFIED:
                section, part = ("classified", name), None
                book.classified[name] = {}
            elif name == "Sign-offs":
                section, part = ("signoffs", name), None
            elif name == "Dangerous":
                section, part = ("dangerous", name), None
            elif name == "In flight":
                section, part = ("flight", name), None
            elif name == "Words":
                section, part = ("words", name), None
            elif section is None:
                book.errors.append(f"line {number}: part '{name}' outside any section")
            else:
                kind, owner = section
                allowed = {"gov": GOV_PARTS, "type": TYPE_PARTS,
                           "classified": CLASSIFIED_PARTS, "signoffs": ["lines"],
                           "dangerous": ["lines"], "flight": FLIGHT_PARTS}.get(kind)
                if allowed is not None and name not in allowed:
                    book.errors.append(f"line {number}: '{name}' is not a part of {owner}")
                    part = []
                elif kind == "gov":
                    part = book.governments[owner].setdefault(name, [])
                elif kind == "type":
                    part = book.types[owner].setdefault(name, [])
                elif kind == "classified":
                    part = book.classified[owner].setdefault(name, [])
                elif kind == "signoffs":
                    part = book.signoffs
                elif kind == "dangerous":
                    part = book.dangerous
                elif kind == "flight":
                    part = book.flight.setdefault(name, [])
                else:
                    if not re.fullmatch(r"[a-z]+", name):
                        book.errors.append(f"line {number}: Words table '{name}' must be lower-case letters")
                    part = book.words.setdefault(name, [])
            continue
        if part is None:
            book.errors.append(f"line {number}: text outside any part")
            continue
        part.append(Variant(stripped, number))
    return book


# ============================================================================
# Static analysis of the Words tables
# ============================================================================

class Words:
    """Facts about every token: its longest expansion, how it can begin,
    how many ways it can expand, and how deep it nests."""

    def __init__(self, book: Book):
        self.tables = {k: [v.text for v in vs] for k, vs in book.words.items()}
        self._max: Dict[str, int] = {}
        self._first: Dict[str, set] = {}
        self._count: Dict[str, int] = {}

    def known(self, token: str) -> bool:
        return token in self.tables or token in SPECIAL_MAX

    def cycles(self) -> List[str]:
        found, state = [], {}

        def visit(t, path):
            if state.get(t) == 1:
                found.append(" -> ".join(path + [t]))
                return
            if state.get(t) == 2 or t not in self.tables:
                return
            state[t] = 1
            for option in self.tables[t]:
                for sub in TOKEN_RE.findall(option):
                    visit(sub, path + [t])
            state[t] = 2
        for t in self.tables:
            visit(t, [])
        return found

    def depth(self, token: str, seen=()) -> int:
        if token not in self.tables or token in seen:
            return 0
        return 1 + max((self.depth(s, seen + (token,)) for o in self.tables[token]
                        for s in TOKEN_RE.findall(o)), default=0)

    def max_len(self, text: str) -> int:
        text = FIELD_RE.sub(lambda m: "X" * FIELD_MAX.get(m.group(1), 0), text)
        return len(TOKEN_RE.sub(lambda m: "X" * self.token_max(m.group(1)), text))

    def token_max(self, token: str) -> int:
        if token in SPECIAL_MAX:
            return SPECIAL_MAX[token]
        if token not in self._max:
            self._max[token] = 0                  # guards against cycles
            self._max[token] = max(self.max_len(o) for o in self.tables.get(token, [""]))
        return self._max[token]

    def first_words(self, token: str) -> set:
        """Every word a token's expansion can begin with ('Lavian' stands for
        <here>, <hereian> and <coined>; '<a>' for itself)."""
        if token == "a":
            return {"<a>"}
        if token in ("here", "hereian", "coined"):
            return {"Lavian"}
        if token not in self._first:
            self._first[token] = set()
            found = set()
            for option in self.tables.get(token, []):
                m = re.match(r"<([a-z]+)>", option)
                found |= self.first_words(m.group(1)) if m else {option.split()[0]}
            self._first[token] = found
        return self._first[token]

    def count(self, text: str) -> int:
        n = 1
        for t in TOKEN_RE.findall(text):
            n *= self.token_count(t)
        return n

    def token_count(self, token: str) -> int:
        if token in SPECIAL_MAX:
            return 1
        if token not in self._count:
            self._count[token] = 1
            self._count[token] = sum(self.count(o) for o in self.tables.get(token, []))
        return self._count[token]

    def expansions(self, text: str, world: Dict[str, str], cap: int = 20000) -> List[str]:
        """Every way the text can come out, for one set of special words."""
        tokens = TOKEN_RE.findall(text)
        if not tokens:
            return [text]
        choices = [self.token_options(t, world) for t in tokens]
        pieces = TOKEN_RE.split(text)
        out = []
        for combo in itertools.islice(itertools.product(*choices), cap):
            s = pieces[0]
            for i, value in enumerate(combo):
                s += value + pieces[2 * i + 2]
            out.append(s)
        return out

    def token_options(self, token: str, world: Dict[str, str]) -> List[str]:
        if token in world:
            return [world[token]]
        result = []
        for option in self.tables.get(token, []):
            result += self.expansions(option, world, cap=5000)
        return result


# Two sets of special words, so every check sees a vowel and a consonant start.
WORLDS = [{"here": "Lave", "hereian": "Lavian", "coined": "Xeqa", "a": "\x01"},
          {"here": "Ontimaxe", "hereian": "Ontimaxian", "coined": "Inri", "a": "\x01"}]


def resolve_articles(text: str) -> str:
    """<a> (held as \\x01) becomes 'a' or 'an' by the next letter, with a
    capital at the start of a sentence."""
    def fix(m):
        word = article_for(m.group(2))
        at_start = m.start() == 0 or text[max(0, m.start() - 2):m.start()] in (". ", "! ", "? ")
        return (word.capitalize() if at_start else word) + " " + m.group(2)
    return re.sub(r"(\x01) (\S+)", fix, text)


# ============================================================================
# The checks
# ============================================================================

def check(book: Book) -> Tuple[List[str], List[str]]:
    errors, warnings = list(book.errors), []
    words = Words(book)

    def err(v: Variant, message: str):
        errors.append(f"line {v.line}: {message}  [{v.text[:60]}]")

    # ---- structure
    for g in GOVERNMENTS:
        if g not in book.governments:
            errors.append(f"government '{g}' is missing")
            continue
        for p in GOV_PARTS:
            if not book.governments[g].get(p):
                errors.append(f"{g}: part '{p}' is missing or empty")
    for t in TYPES:
        if t not in book.types:
            errors.append(f"contract type '{t}' is missing")
            continue
        for p in TYPE_PARTS:
            if not book.types[t].get(p):
                errors.append(f"{t}: part '{p}' is missing or empty")
    for c in CLASSIFIED:
        if c not in book.classified:
            errors.append(f"classified job '{c}' is missing")
            continue
        for p in CLASSIFIED_PARTS:
            if not book.classified[c].get(p):
                errors.append(f"{c}: part '{p}' is missing or empty")
    if not book.signoffs:
        errors.append("Sign-offs has no lines")
    if not book.dangerous:
        errors.append("Dangerous has no lines")
    for p in FLIGHT_PARTS:
        if len(book.flight.get(p, [])) != FLIGHT_COUNT:
            errors.append(f"In flight: part '{p}' needs exactly {FLIGHT_COUNT} lines, has {len(book.flight.get(p, []))}")
    if errors:
        return errors, warnings

    # ---- Words tables
    for name, options in book.words.items():
        if len(options) != 5:
            errors.append(f"Words '{name}' has {len(options)} options; goat soup needs exactly 5")
        for v in options:
            if FIELD_RE.search(v.text):
                err(v, "Words options cannot use fields")
    for loop in words.cycles():
        errors.append(f"Words loop: {loop}")
    if errors:
        return errors, warnings
    for name in book.words:
        if words.depth(name) > MAX_DEPTH:
            warnings.append(f"Words '{name}' nests {words.depth(name)} deep (keep it to {MAX_DEPTH})")

    used_tables = set()

    def check_variant(v: Variant, kind: str, allowed_fields: set, required=(), sentences=True):
        text = v.text
        if not text.isascii():
            err(v, "not ASCII")
        if ":" in text:
            err(v, "colon")
        if re.search(r"(^|\s)-|-(\s|$)|--", text):
            err(v, "dash used as punctuation")
        if sentences and not re.search(r"[.!?]$", text):
            err(v, "not a whole sentence")
        if "  " in text:
            err(v, "two spaces together (one between sentences)")
        for f in FIELD_RE.findall(text):
            if f not in FIELD_MAX:
                err(v, f"unknown field {{{f}}}")
            elif f not in allowed_fields:
                err(v, f"field {{{f}}} is not available here")
        for f in required:
            if "{" + f + "}" not in text:
                err(v, f"must name {{{f}}}")
        tokens = TOKEN_RE.findall(text)
        for t in tokens:
            if not words.known(t):
                err(v, f"unknown word <{t}>")
            used_tables.add(t)
        if any(not words.known(t) for t in tokens):
            return
        tables_here = [t for t in tokens if t in words.tables]
        for t in set(tables_here):
            if tables_here.count(t) > 1:
                err(v, f"<{t}> used twice; the two would expand differently")
        # a token may not start a sentence unless it always starts with a capital
        for m in (re.finditer(r"(?:^|[.!?] )<([a-z]+)>", text) if sentences else []):
            if m.group(1) == "a":
                continue                           # <a> capitalises itself
            if any(w[:1].islower() or w == "<a>" for w in words.first_words(m.group(1))):
                err(v, f"<{m.group(1)}> starts a sentence but can begin in lower case")
        # determiner collisions and bare a/an before a token
        for m in re.finditer(r"(\S+) <([a-z]+)>", text):
            before, t = m.group(1), m.group(2)
            starts = words.first_words(t)
            if before.lower() in DETERMINERS or before.endswith("'s"):
                if any(w.lower() in DETERMINERS for w in starts):
                    err(v, f"'{before} <{t}>' can double a determiner")
            if before.lower() in ("a", "an"):
                err(v, f"bare '{before}' before <{t}>; use <a>")
        # budget
        n = words.max_len(text)
        if kind in BUDGET and n > BUDGET[kind]:
            err(v, f"{n} characters at the longest, budget {BUDGET[kind]}")
        # every expansion, in both worlds, for doubled words and bad articles
        for world in WORLDS:
            problem = None
            for s in words.expansions(text, world):
                s = resolve_articles(FIELD_RE.sub("Field", s))
                for pattern, what in ((r"\b(\w+) \1\b", "a doubled word"),
                                      (r"\b(a|an|the) (a|an|the)\b", "a doubled determiner")):
                    bad = re.search(pattern, s, re.IGNORECASE)
                    if bad:
                        problem = f"can come out with {what}: '...{s[max(0, bad.start() - 12):bad.end() + 12]}...'"
                        break
                for bad in re.finditer(r"\b([aA]n?) ([A-Za-z]\w*)", s):
                    if problem is None and bad.group(1).lower() != article_for(bad.group(2)):
                        problem = f"can come out with a wrong article: '...{bad.group(0)}...'"
                if problem:
                    break
            if problem:
                err(v, problem)
                break

    def check_part(variants: List[Variant], kind, allowed, required=(), sentences=True, dealt=False):
        seen = {}
        for v in variants:
            check_variant(v, kind, allowed, required, sentences)
            if v.text in seen:
                err(v, f"duplicate of line {seen[v.text]}")
            seen[v.text] = v.line
        if dealt and 0 < len(variants) < BOARD_MAX:
            warnings.append(f"line {variants[0].line}: only {len(variants)} variants; "
                            f"a board of {BOARD_MAX} will repeat")

    def longest(vs):
        return max((words.max_len(v.text) for v in vs), default=0)

    for g, parts in book.governments.items():
        gf = {"dest", "hours"} | ({"org"} if g in ORG_GOVERNMENTS else set())
        check_part(parts["openings"], "opening", gf, dealt=True)
        check_part(parts["opening turns"], "opening", gf)
        check_part(parts["closings"], "closing", gf, dealt=True)
        check_part(parts["closing tags"], "closing", gf)
        check_part(parts["euphemisms"], "euphemism", set(), sentences=False)
        check_part(parts["wetwork"], "wetwork", gf | {"name"}, {"name", "dest"})
        check_part(parts["wetwork done"], "done", (gf - {"hours"}) | {"name"})
        check_part(parts["connect"], "connect", set())            # (dealt once a board: no repeat to warn of)
        for base, extra, kind in (("openings", "opening turns", "opening"),
                                  ("closings", "closing tags", "closing")):
            total = longest(parts[base]) + 1 + longest(parts[extra])
            if total > BUDGET[kind]:
                errors.append(f"{g}: longest {base} plus longest {extra} is {total}, "
                              f"budget {BUDGET[kind]}")
    for t, parts in book.types.items():
        _, tf, required = TYPES[t]
        check_part(parts["headlines"], "headline", tf, sentences=False)
        check_part(parts["cores"], "core", tf, required)
        check_part(parts["twists"], "core", tf)
        check_part(parts["done"], "done", tf - {"hours", "est"})      # the job's last word: no time left to tell
    for c, parts in book.classified.items():
        cf, required = CLASSIFIED[c]
        check_part(parts["headlines"], "euphemism", set(), sentences=False)
        check_part(parts["cores"], "core", cf, required)
        check_part(parts["twists"], "core", cf)
        check_part(parts["done"], "done", cf - {"hours"})
    for owner, parts in list(book.types.items()) + list(book.classified.items()):
        total = longest(parts["cores"]) + 1 + max(longest(parts["twists"]), longest(book.dangerous))
        if total > BUDGET["core"]:
            errors.append(f"{owner}: longest core plus longest twist (or danger line) is {total}, budget {BUDGET['core']}")
    for g, parts in book.governments.items():
        total = longest(parts["wetwork"]) + 1 + longest(book.dangerous)
        if total > BUDGET["core"]:
            errors.append(f"{g}: longest wet work plus longest danger line is {total}, budget {BUDGET['core']}")
    check_part(book.signoffs, "signoff", set())
    check_part(book.dangerous, "danger", {"dest", "hours"}, dealt=True)
    for p, vs in book.flight.items():
        check_part(vs, "flight", {"name"} if p == "target" else set(), sentences=False)
        for v in vs:
            if TOKEN_RE.search(v.text):
                err(v, "no Words or <tokens> in flight: the space view's printer takes plain text and {name}")
            if '"' in v.text:
                err(v, "no double quotes in flight")
    for options in book.words.values():
        for v in options:
            check_variant(v, "words", set(), sentences=False)

    # ---- whole requests
    for g, parts in book.governments.items():
        opening = longest(parts["openings"]) + 1 + longest(parts["opening turns"])
        closing = max(longest(parts["closings"]) + 1 + longest(parts["closing tags"]),
                      longest(book.signoffs))
        for t, tp in book.types.items():
            whole = opening + longest(tp["cores"]) + 1 + longest(tp["twists"]) + closing + 2
            if whole > BUDGET["request"]:
                errors.append(f"{g} / {t}: whole request up to {whole}, budget {BUDGET['request']}")

    for name in book.words:
        if name not in used_tables:
            warnings.append(f"Words '{name}' is never used")
    return errors, warnings


# ============================================================================
# The runtime: goat soup random numbers, expansion and board dealing
# ============================================================================

class GoatRng:
    """Text Elite's gen_rnd_number: four bytes, add with carry."""

    def __init__(self, a: int, b: int, c: int, d: int):
        self.a, self.b, self.c, self.d = a & 0xFF, b & 0xFF, c & 0xFF, d & 0xFF
        if not (self.a | self.b | self.c | self.d):
            self.a = 0x5A                       # an all-zero seed never moves

    def next(self) -> int:
        x = (self.a * 2) & 0xFF
        a = x + self.c
        if self.a > 127:
            a += 1
        self.a = a & 0xFF
        self.c = x
        a = ((a >> 8) + self.b + self.d) & 0xFF
        self.d = self.b
        self.b = a
        return a

    def pick5(self) -> int:
        r = self.next()
        return (r >= 0x33) + (r >= 0x66) + (r >= 0x99) + (r >= 0xCC)

    def pick(self, n: int) -> int:
        return (self.next() * n) >> 8

    def half(self) -> bool:
        return self.next() >= 0x80

    def child(self) -> "GoatRng":
        return GoatRng(self.next(), self.next(), self.next(), self.next())


NAME_PAIRS = "..LEXEGEZACEBISOUSESARMAINDIREA.ERATENBERALAVETIEDORQUANTEISRION"


def adjective(name: str) -> str:
    """The planet descriptions' rule: drop a final E or I, add 'ian'."""
    stem = name[:-1] if name[-1:].lower() in ("e", "i") else name
    return stem + "ian"


def coin(rng: GoatRng) -> str:
    """An invented word: two or three system-name pairs, at least 3 letters."""
    word = ""
    while len(word) < 3:
        word = ""
        for _ in range(2 + rng.half()):
            pair = 1 + rng.pick(31)               # skip the empty first pair
            word += NAME_PAIRS[2 * pair:2 * pair + 2]
        word = word.replace(".", "")
    return word.capitalize()


def expand(text: str, words: Words, here: str, rng: GoatRng) -> str:
    def one(m):
        t = m.group(1)
        if t == "a":
            return "\x01"
        if t == "here":
            return here
        if t == "hereian":
            return adjective(here)
        if t == "coined":
            return coin(rng)
        return expand(words.tables[t][rng.pick5()], words, here, rng)
    return TOKEN_RE.sub(one, text)


class Deck:
    """A part shuffled once per board and dealt in order."""

    def __init__(self, variants: List[Variant], rng: GoatRng):
        self.items = [v.text for v in variants]
        for i in range(len(self.items) - 1, 0, -1):
            j = rng.pick(i + 1)
            self.items[i], self.items[j] = self.items[j], self.items[i]
        self.pos = 0
        self.rng = rng                              # where the shuffle left it: the connect line's Words draw from it

    def deal(self) -> str:
        item = self.items[self.pos % len(self.items)]
        self.pos += 1
        return item


# ============================================================================
# The classic galaxy (for real stations, destinations and governments)
# ============================================================================

@dataclass(frozen=True)
class System:
    name: str
    galaxy: int
    index: int
    x: int
    y: int
    government: int
    seed: tuple
    tech: int                                       # the tech level less one (the game's tek): 0 to 14


_GALAXIES: Dict[int, List[System]] = {}


def galaxy(number: int) -> List[System]:
    if number in _GALAXIES:
        return _GALAXIES[number]

    def rotl(b): return ((b << 1) & 0xFF) | (b >> 7)
    w = (0x5A4A, 0x0248, 0xB753)
    for _ in range(number - 1):
        w = tuple((rotl(x >> 8) << 8) | rotl(x & 0xFF) for x in w)
    systems = []
    for index in range(256):
        w0, w1, w2 = w
        origin, name = w, ""
        for i in range(4):
            pair = 2 * ((w[2] >> 8) & 31)
            if i < 3 or (w0 & 64):
                name += NAME_PAIRS[pair:pair + 2]
            w = (w[1], w[2], (w[0] + w[1] + w[2]) & 0xFFFF)
        gov = (w1 >> 3) & 7
        econ = (w1 >> 8) & 7
        if gov <= 1:
            econ |= 2
        tech = ((w1 >> 8) & 3) + (econ ^ 7) + (gov >> 1) + (gov & 1)
        systems.append(System(name.replace(".", "").capitalize(), number, index,
                              w1 >> 8, w0 >> 8, gov, origin, tech))
    _GALAXIES[number] = systems
    return systems


def find_system(name: str, number: Optional[int] = None) -> System:
    for g in ([number] if number else range(1, 9)):
        for s in galaxy(g):
            if s.name.lower() == name.lower():
                return s
    raise SystemExit(f"No system called {name!r}")


def in_range(home: System) -> List[System]:
    def dist(a, b):
        dx, dy = a.x - b.x, a.y - b.y
        return int(4 * ((dx * dx + (dy * dy) // 4) ** 0.5) + 0.5)
    near = [s for s in galaxy(home.galaxy) if s.index != home.index and dist(home, s) <= 70]
    return near or [home]


# ============================================================================
# Assembling contracts
# ============================================================================

FIRST = ["Ada", "Bors", "Cassia", "Dorn", "Elsa", "Fenwick", "Hesper", "Ivo", "Juno",
         "Kestrel", "Lomax", "Mira", "Nadir", "Osric", "Petra", "Quill", "Rook", "Sable"]
LAST = ["Jameson", "Blackwood", "Okonkwo", "Vasquez", "Thrupp", "Kowalski", "Haverford",
        "Grimsby", "Dunmore", "Ferreira", "Lindqvist", "Moreau", "Stroud", "Whitlock"]
CORP = ["Holdings", "Combine", "Group", "Ventures", "Industries"]
GOODS = {"legal": ["Food", "Textiles", "Radioactives", "Liquor/Wines", "Luxuries", "Computers",
                   "Machinery", "Alloys", "Furs", "Minerals", "Alien Items"],
         "Salvage": ["Minerals", "Alloys"], "Contraband": ["Slaves", "Narcotics", "Firearms"]}
KINDS = list(TYPES) + list(CLASSIFIED) + ["Removal"]


# The lists' numbers, as tools/contracts_text.py packs them (its CTX_L_*), which
# seed the decks: a government's part by government, a type's by the board's
# type number (CT_ORDER is the contracts bank's CT_ order), a classified job's
# by subtype, and the sign-offs.
CT_ORDER = ["Freight", "Courier", "Passenger", "Express", "Diplomatic pouch", "VIP", "Supply",
            "Salvage", "Survey", "Patrol", "Bounty", "Contraband", "Fugitive"]
SUB_ORDER = ["Covert delivery", "Recovery", "Extraction", "Removal", "Interception"]
L_OPEN, L_CLOSE, L_EUPH, L_WET, L_HEAD, L_CORE, L_CCORE, L_SIGN = 0, 8, 16, 24, 32, 45, 58, 63
L_OTURN, L_CTAG, L_TWIST, L_CTWIST, L_CONNECT, L_DANGER, L_CHEAD = 64, 72, 80, 93, 98, 106, 107
GOV_LISTS = {"openings": L_OPEN, "closings": L_CLOSE, "euphemisms": L_EUPH, "wetwork": L_WET,
             "opening turns": L_OTURN, "closing tags": L_CTAG, "connect": L_CONNECT}


def list_number(part: str, gov: Optional[str] = None, kind: Optional[str] = None) -> int:
    if part == "signoffs":
        return L_SIGN
    if part == "danger":
        return L_DANGER
    if part in GOV_LISTS:
        return GOV_LISTS[part] + GOVERNMENTS.index(gov)
    if kind in CT_ORDER:
        return {"headlines": L_HEAD, "cores": L_CORE, "twists": L_TWIST}[part] + CT_ORDER.index(kind)
    return {"headlines": L_CHEAD, "cores": L_CCORE, "twists": L_CTWIST}[part] + SUB_ORDER.index(kind)


class Board:
    """One station's board for one day: every part dealt from its own deck.

    As the game does it (x16-contracts, con_textrec): the board's seed is made
    from the system's seeds, the day (the market's random byte there) and the
    galaxy; each contract's generator is the next child of it, in order; and a
    list's deck is shuffled by a generator seeded from the board's seed and the
    list's number, so any deck can be made again on its own, in any order. A
    contract's generator draws its one-in-twos first, then its Words, articles
    and coined words as its text is said. The game's own choices (the type and
    the fields) are stood in for here from a generator apart."""

    def __init__(self, book: Book, home: System, day: int):
        self.book, self.home, self.words = book, home, Words(book)
        self.gov = GOVERNMENTS[home.government]
        _, w1, w2 = home.seed
        self.seed = GoatRng(w1 ^ day, (w1 >> 8) ^ day, w2 ^ home.galaxy, (w2 >> 8) ^ day)      # the day in three of the four bytes: the first draws barely feel the first
        self.rng = GoatRng(self.seed.a, self.seed.b, self.seed.c, self.seed.d)
        self.stand = GoatRng(self.seed.a ^ 0xFF, self.seed.b ^ 0xFF, self.seed.c, self.seed.d)
        self.decks: Dict[int, Deck] = {}

    def deck(self, number: int, variants: List[Variant]) -> Deck:
        if number not in self.decks:
            s = self.seed
            self.decks[number] = Deck(variants, GoatRng(s.a ^ number, s.b, s.c ^ number, s.d))
        return self.decks[number]

    def connect(self) -> List[str]:
        """The dial-up before the board, a line a row: the line speed by the
        tech level (TL 1 to 5 300 baud, 6 to 10 1200/75, 11 to 15 2400), the
        node this system, and the government's connect line, dealt like the
        other parts, its Words from the deck's generator."""
        speed = ["300/300", "1200/75", "2400"][min(self.home.tech // 5, 2)]
        deck = self.deck(list_number("connect", self.gov), self.book.governments[self.gov]["connect"])
        line = resolve_articles(expand(deck.deal(), self.words, self.home.name, deck.rng))
        return ["Connecting to GAL-TEL...", speed + " CARRIER DETECTED", "GAL-TEL Contracts Exchange",
                self.home.name + " node", line]

    def contract(self) -> Dict:
        rng = self.rng.child()                      # the contract's own generator
        stand = self.stand                          # stands in for the game's choices
        gov, g = self.gov, self.book.governments[self.gov]
        classified = stand.next() < 0x40                 # one in four
        kind = (KINDS[len(TYPES) + stand.pick(len(CLASSIFIED) + 1)] if classified
                else KINDS[stand.pick(len(TYPES))])
        near = in_range(self.home)
        dest = near[stand.pick(len(near))]
        danger = dest.government == 0                    # an anarchy: the danger twist, and half as much pay again
        if not classified:
            parts = self.book.types[kind]
            turn, twist, tag = rng.half(), rng.half(), rng.half()
            last = GoatRng(rng.a, rng.b, rng.c, rng.d)  # the done line's generator, as the one-in-twos left it
            done = parts["done"]
            head = self.deck(list_number("headlines", kind=kind), parts["headlines"]).deal()
            opening = self.deck(list_number("openings", gov), g["openings"]).deal()
            if turn:
                opening += " " + self.deck(list_number("opening turns", gov), g["opening turns"]).deal()
            core = self.deck(list_number("cores", kind=kind), parts["cores"]).deal()
            if danger:
                core += " " + self.deck(L_DANGER, self.book.dangerous).deal()
            elif twist:
                core += " " + self.deck(list_number("twists", kind=kind), parts["twists"]).deal()
            closing = self.deck(list_number("closings", gov), g["closings"]).deal()
            if tag:
                closing += " " + self.deck(list_number("closing tags", gov), g["closing tags"]).deal()
            paragraphs, label = [opening, core, closing], TYPES[kind][0]
        else:
            twist = rng.half() if kind != "Removal" else False
            sign = rng.half()
            tag = False if sign else rng.half()
            last = GoatRng(rng.a, rng.b, rng.c, rng.d)
            done = g["wetwork done"] if kind == "Removal" else self.book.classified[kind]["done"]
            if kind == "Removal":
                head = self.deck(list_number("euphemisms", gov), g["euphemisms"]).deal()
            else:
                head = self.deck(list_number("headlines", kind=kind), self.book.classified[kind]["headlines"]).deal()
            if kind == "Removal":
                core = self.deck(list_number("wetwork", gov), g["wetwork"]).deal()
            else:
                core = self.deck(list_number("cores", kind=kind), self.book.classified[kind]["cores"]).deal()
            if danger:
                core += " " + self.deck(L_DANGER, self.book.dangerous).deal()
            elif twist and kind != "Removal":
                core += " " + self.deck(list_number("twists", kind=kind),
                                        self.book.classified[kind]["twists"]).deal()
            if sign:
                closing = self.deck(list_number("signoffs"), self.book.signoffs).deal()
            else:
                closing = self.deck(list_number("closings", gov), g["closings"]).deal()
                if tag:
                    closing += " " + self.deck(list_number("closing tags", gov), g["closing tags"]).deal()
            paragraphs, label = [core, closing], "CLASSIFD"
        fields = self.fields(stand, kind, dest)
        out = []
        for text, r in [(t, rng) for t in [head] + paragraphs] + [(done[last.pick(len(done))].text, last)]:
            text = expand(text, self.words, self.home.name, r)
            text = FIELD_RE.sub(lambda m: fields[m.group(1)], text)
            out.append(resolve_articles(text))
        return {"label": label, "kind": kind, "government": self.gov,
                "headline": out[0], "paragraphs": out[1:-1], "done": out[-1]}

    def fields(self, rng: GoatRng, kind: str, dest: System) -> Dict[str, str]:
        hours = [12, 24, 36, 48, 72, 96, 120, 168, 240][rng.pick(9)]
        goods = GOODS.get(kind, GOODS["legal"])
        near = in_range(self.home)
        org = (LAST[rng.pick(len(LAST))] if self.gov == "Feudal"
               else f"{self.home.name} {CORP[rng.pick(len(CORP))]}")
        small = kind in ("Express", "Contraband")
        return {"name": f"{FIRST[rng.pick(len(FIRST))]} {LAST[rng.pick(len(LAST))]}"[:17],
                "dest": dest.name, "goods": goods[rng.pick(len(goods))],
                "tonnes": str(2 + rng.pick(5) if small else 5 + rng.pick(26)),
                "count": str(3 + rng.pick(10)), "survey": str(2 + rng.pick(8)),
                "hours": str(hours), "est": str(max(2, hours // 3)), "org": org[:20]}


def render(contract: Dict, width: int = 40) -> str:
    inner = width - 2
    rule = "+" + "-" * inner + "+"
    row = lambda t="": "|" + t.ljust(inner) + "|"
    out = [rule, row(f"[{contract['label']}] {contract['government']}"),
           row(contract["headline"][:inner]), rule]
    for i, para in enumerate(contract["paragraphs"]):
        if i:
            out.append(row())
        out += [row(l) for l in textwrap.wrap(para, inner, break_on_hyphens=False)]
    out.append(rule)
    out += [row(l) for l in textwrap.wrap(contract["done"], inner, break_on_hyphens=False)]     # on the docking screen, once the job is done
    out.append(rule)
    return "\n".join(out)


# ============================================================================
# Statistics
# ============================================================================

def stats(book: Book) -> str:
    words = Words(book)
    texts = [v.text for g in book.governments.values() for vs in g.values() for v in vs]
    texts += [v.text for t in list(book.types.values()) + list(book.classified.values())
              for vs in t.values() for v in vs]
    texts += [v.text for v in book.signoffs] + [v.text for v in book.dangerous] + [v.text for vs in book.words.values() for v in vs]
    raw = sum(len(t) + 1 for t in texts)

    def variety(vs): return sum(words.count(v.text) for v in vs)

    def with_extra(base, extra): return variety(base) * (1 + variety(extra))
    total = 0
    for g in book.governments.values():
        opening = with_extra(g["openings"], g["opening turns"])
        closing = with_extra(g["closings"], g["closing tags"])
        tail = closing + variety(book.signoffs)
        for t in book.types.values():
            total += opening * with_extra(t["cores"], t["twists"]) * closing * variety(t["headlines"])
        for c in book.classified.values():
            total += variety(c["headlines"]) * with_extra(c["cores"], c["twists"]) * tail
        total += variety(g["euphemisms"]) * variety(g["wetwork"]) * tail
    return (f"{len(texts)} lines and words, {raw:,} bytes of raw text before encoding\n"
            f"{total:.3e} distinct requests per station (more with invented words and fields)")


# ============================================================================
# Command line
# ============================================================================

def main() -> None:
    here = os.path.dirname(os.path.abspath(__file__))
    in_repo = os.path.join(os.path.dirname(here), "assets", "contracts", "texts.txt")
    default = in_repo if os.path.exists(in_repo) else os.path.join(here, "contracts.txt")
    ap = argparse.ArgumentParser(description="Goat soup contracts board: checker and reference generator.")
    ap.add_argument("--file", default=default, help="default: assets/contracts/texts.txt in the repo")
    ap.add_argument("--check", action="store_true", help="verify the file and stop")
    ap.add_argument("--board", metavar="SYSTEM", help="show a station's board")
    ap.add_argument("--galaxy", type=int, help="galaxy 1-8 (default: search all)")
    ap.add_argument("--day", type=int, default=0)
    ap.add_argument("--count", type=int, default=6)
    ap.add_argument("--sample", type=int, metavar="N", help="N contracts from stations everywhere")
    ap.add_argument("--stats", action="store_true")
    ap.add_argument("--width", type=int, default=40)
    args = ap.parse_args()

    book = parse(args.file)
    errors, warnings = check(book)
    for w in warnings:
        print("warning: " + w)
    for e in errors:
        print("error: " + e)
    if errors:
        sys.exit(f"{len(errors)} errors")
    if args.check or not (args.board or args.sample or args.stats):
        print(f"{os.path.basename(args.file)} is clean, {len(warnings)} warnings")
    if args.stats:
        print(stats(book))
    if args.board:
        home = find_system(args.board, args.galaxy)
        board = Board(book, home, args.day)
        print(f"{home.name} ({GOVERNMENTS[home.government]}), day {args.day}\n")
        for line in board.connect():
            print(line)
        print()
        for _ in range(args.count):
            print(render(board.contract(), args.width))
            print()
    if args.sample:
        stations = galaxy(1)
        for i in range(args.sample):
            home = stations[(i * 37 + 11) % 256]
            print(render(Board(book, home, i).contract(), args.width))
            print()


if __name__ == "__main__":
    main()
