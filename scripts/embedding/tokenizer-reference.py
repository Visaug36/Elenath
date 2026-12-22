#!/usr/bin/env python3
"""Writes the token ids Hugging Face's tokenizer gives for a fixed set of texts, the reference that Elenath's
WordPieceTokenizer is tested against (docs/ARCHITECTURE.md, "The candidates' tokenizer").

    python3 -I scripts/embedding/tokenizer-reference.py <tokenizer.json> \
        ElenathCoreTests/Fixtures/Tokenizer/reference.json

Needs `tokenizers` 0.23.3 (pip install tokenizers==0.23.3) and one of the candidates' tokenizer.json files: the
four are the same apart from settings the ids don't depend on. Never run by the app or by CI.
"""

import hashlib
import json
import sys

import tokenizers
from tokenizers import Tokenizer

EXPECTED_VERSION = "0.23.3"

# A note's paragraph, invented, at the length of one of the chunker's passages.
LECTURE = (
    "Angular momentum is the rotational counterpart of linear momentum. For a rigid body turning about a fixed "
    "axis it is the moment of inertia times the angular velocity, L = I\u03c9, and it points along the axis by "
    "the right-hand rule. When no external torque acts, L stays the same: a skater who pulls her arms in lowers "
    "her moment of inertia, so her angular velocity has to rise. The same idea explains why a diver tucks to "
    "spin faster and opens out before entering the water, why a collapsing cloud of gas spins up into a disc, "
    "and why a bicycle wheel resists being tipped over while it turns. Torque is the rate of change of angular "
    "momentum, \u03c4 = dL/dt, just as force is the rate of change of momentum. A torque at right angles to L "
    "doesn't change how fast the wheel spins; it turns the axis instead, which is precession. Worked example: a "
    "disc of mass 2.0 kg and radius 0.15 m spins at 30 rad/s. Its moment of inertia is \u00bd m r\u00b2 = "
    "0.0225 kg\u00b7m\u00b2, so L = 0.675 kg\u00b7m\u00b2/s. If a second, identical disc at rest is dropped onto it "
    "and they stick, L is conserved, I doubles, and the pair turns at 15 rad/s; half the kinetic energy goes to "
    "heat and sound in the collision. Check the units every time: kg\u00b7m\u00b2/s for L, N\u00b7m for torque."
)

TEXTS = [
    "",
    "   \n\t  ",
    "Physics lecture 7: angular momentum and torque.",
    "Why does a spinning skater speed up when she pulls her arms in?",
    "Caf\u00e9 cr\u00e8me, na\u00efve r\u00e9sum\u00e9 \u2014 d\u00e9j\u00e0 vu \u00e0 la fran\u00e7aise.",
    "Cafe\u0301 decomposed, and cafe\u0301s again",
    "NASA's JWST & the CMB (Cosmic Microwave Background)",
    "10\u00b0C is 50\u00b0F; 3.14159 \u2248 \u03c0; 1,000 km/h; \u20ac5.99; $20; 50% off",
    "Wait... what?! (Really) [yes] {no} <maybe> \"quoted\" 'single' \u2014 \u2013 - _ ~ ` ^ | \\ / @ # * + = &",
    "# Lecture 7\n\n## Torque\n\n- [ ] read chapter 10\n- [x] problem set **4** _due_ `friday`\n\n> a quote\n\n"
    "[[Lecture 6|last week]] ![[whiteboard.png]] #physics #uni/term-2",
    "see https://example.com/path?q=1&x=2#frag or write to someone@example.org",
    "don't won't can't it's they're we'd I'll y'all",
    "state-of-the-art, well-known, e-mail, x-ray, CO2-neutral",
    "x" * 100 + " ok",
    "y" * 101 + " ok",
    "\u00e9" * 101 + " \u00e9\u00e9",
    "e\u0301" * 60,
    "unbelievably antidisestablishmentarianism photosynthesis electroencephalography",
    "qwrtzplkj xyzzy grrr hmmm",
    "I \u2764\ufe0f physics \U0001f680\U0001f52d \U0001f469\u200d\U0001f52c \U0001f44d\U0001f3fd great\U0001f970 so "
    "good\U0001fae0",
    "Flags \U0001f1eb\U0001f1f7 \U0001f3f4\U000e0067\U000e0062\U000e0065\U000e006e\U000e0067\U000e007f and keycaps "
    "1\ufe0f\u20e3 #\ufe0f\u20e3",
    "\u4e2d\u6587\u6d4b\u8bd5\uff1a\u7269\u7406\u5b66\u5f88\u6709\u8da3\u3002\u4f60\u597d\uff0c\u4e16\u754c\uff01",
    "\u65e5\u672c\u8a9e\u306e\u30c6\u30ad\u30b9\u30c8\u3001\u30ab\u30bf\u30ab\u30ca\u3068\u3072\u3089\u304c\u306a"
    "\u3002\u6f22\u5b57\t\u6f22\u5b57",
    "\ud55c\uad6d\uc5b4 \ud14d\uc2a4\ud2b8\uc785\ub2c8\ub2e4",
    "\u0645\u0631\u062d\u0628\u0627 \u0628\u0627\u0644\u0639\u0627\u0644\u0645 \u2014 "
    "\u0645\u064e\u0631\u0652\u062d\u064e\u0628\u064b\u0627",
    "\u05e9\u05b8\u05c1\u05dc\u05d5\u05b9\u05dd \u05e2\u05d5\u05b9\u05dc\u05b8\u05dd and the word "
    "\u05e9\u05dc\u05d5\u05dd means peace",
    "\u0928\u092e\u0938\u094d\u0924\u0947 \u0926\u0941\u0928\u093f\u092f\u093e, "
    "\u0939\u093f\u0928\u094d\u0926\u0940",
    "\u0e2a\u0e27\u0e31\u0e2a\u0e14\u0e35\u0e0a\u0e32\u0e27\u0e42\u0e25\u0e01",
    "\u0395\u03bb\u03bb\u03b7\u03bd\u03b9\u03ba\u03ac: \u039f\u0394\u039f\u03a3 \u03a3\u039f\u03a6\u0399\u0391 "
    "\u03c3\u03bf\u03c6\u03af\u03b1 \u03ac\u03bb\u03c6\u03b1",
    "\u041f\u0440\u0438\u0432\u0435\u0442, \u043c\u0438\u0440! \u0401\u043b\u043a\u0430 \u0438 "
    "\u0451\u0436\u0438\u043a",
    "\u0130stanbul \u0131i \u0132 \u01c5 \u1e9e Stra\u00dfe \u00c4\u00d6\u00dc",
    "\ufb01nance \ufb02ow \uff21\uff42\uff43\uff11\uff12\uff13 \u00b2\u00b3 H\u2082O x\u00b2 \u00bd",
    "Kelvin \u212a, ohm \u2126, angstrom \u212b",
    "tab\there\nnew line\r\nCRLF\u0007bell\u0000nul\ufffdreplacement\u200bzws\u00adsoft\u2028line\u00a0nbsp"
    "\u3000ideo\u0085nel\u000bvt\u000cff\u001fus\ufeffbom\ue000pua",
    "unassigned \u0378 kept, new mark a\u0897b, new dash a\u2e5db, old dash a\u058ab, new format a\u08e2b",
    "Changed since Unicode 8: a\u1734b a\u1885b a\ua9bdb a\U000111c9b a\U0001171eb a\u166db a\U00011938b",
    "CJK edges: a\U0002b820b a\U0002b920b a\U0002ceb0b a\U00030000b a\uf900b a\U0002f800b a\u3400b a\u9fffb",
    "\u2211 x\u00b2 + \u221ay \u2264 \u221e \u00b1 \u2202f/\u2202x \u222b dx \u2192 \u2207\u00b7E = "
    "\u03c1/\u03b5\u2080",
    "\u201csmart quotes\u201d \u2018single\u2019 \u00abguillemets\u00bb \u201elow\u201c \u2039angle\u203a",
    "a\u2014b\u2013c\u2010d wait\u2026 rock \u2019n\u2019 roll, O\u2019Brien\u2019s",
    "1,234,567.89 and 3/4 and 2024-12-22 at 14:30 (UTC+1)",
    "C6H12O6 + 6O2 \u2192 6CO2 + 6H2O",
    "Ti\u1ebfng Vi\u1ec7t c\u00f3 d\u1ea5u, \u0110\u00e0 N\u1eb5ng",
    "the [MASK] token, [CLS] and [SEP] here, [UNK] and [PAD]",
    "Represent this sentence for searching relevant passages: why does ice float?",
    "query: how does a gyroscope stay upright",
    "passage: Angular momentum is conserved when no external torque acts on a system.",
    "!!!???...",
    "ALL CAPS SHOUTING AND MiXeD CaSe",
    "a\u0323\u0301 o\u0301\u0323 combining marks in either order",
    "Musical \U0001d165\U0001d16e and zero width joiner a\u200db non-joiner a\u200cb",
    "The quick brown fox jumps over the lazy dog. " * 60,
    LECTURE,
]


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    if tokenizers.__version__ != EXPECTED_VERSION:
        sys.exit(f"Needs tokenizers {EXPECTED_VERSION}, not {tokenizers.__version__}.")
    source = open(sys.argv[1], "rb").read()
    tokenizer = Tokenizer.from_str(source.decode("utf-8"))
    tokenizer.no_truncation()
    tokenizer.no_padding()
    # Text is data: "[SEP]" in a note is its characters, never the token.
    tokenizer.encode_special_tokens = True
    cases = [{"text": text, "ids": tokenizer.encode(text).ids} for text in TEXTS]
    reference = {
        "tokenizers": tokenizers.__version__,
        "tokenizerSHA256": hashlib.sha256(source).hexdigest(),
        "cases": cases,
    }
    with open(sys.argv[2], "w", encoding="utf-8") as out:
        json.dump(reference, out, ensure_ascii=True, indent=1)
        out.write("\n")
    print(f"{len(cases)} texts, {sum(len(c['ids']) for c in cases)} ids")


if __name__ == "__main__":
    main()
