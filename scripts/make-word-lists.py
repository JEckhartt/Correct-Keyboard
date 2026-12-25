#!/usr/bin/env python3
"""Builds Keyboard/Resources/words-*.txt: which words exist, and how common they are.

    python3 scripts/make-word-lists.py <opentaal-wordlist> <FrequencyWords>

Sources: OpenTaal (https://github.com/OpenTaal/opentaal-wordlist, BSD-3-Clause / CC BY 3.0) and
FrequencyWords 2018 (https://github.com/hermitdave/FrequencyWords, content CC BY-SA 4.0).

One word per line, sorted by UTF-8 bytes: the word, a tab, a character for how common it is
('!' = never seen in the subtitles, one step up is about 1.4 times as often) and a '*' when no
dictionary vouches for the word (slang, names, and everything outside Dutch), or a '>' and the right
spelling for a well-known mistake.
"""
import math, re, sys
from pathlib import Path

opentaal, frequency = Path(sys.argv[1]), Path(sys.argv[2])
out = Path(__file__).resolve().parent.parent / 'Keyboard' / 'Resources'
WORD = re.compile(r"^[^\W\d_]+(?:['’-][^\W\d_]+)*$|^['’][^\W\d_]+$")


def counts(language, name):
    result = {}
    for line in open(frequency / 'content' / '2018' / language / f'{language}_{name}.txt', encoding='utf8'):
        parts = line.split()
        if len(parts) == 2:
            result[parts[0]] = int(parts[1])
    return result


def level(count):
    return chr(33 + min(90, round(2 * math.log2(count + 1))))


def write(language, entries):
    lines = sorted(f'{w}\t{v}'.encode() for w, v in entries.items())
    path = out / f'words-{language}.txt'
    path.write_bytes(b'\n'.join(lines) + b'\n')
    print(path.name, len(lines), 'words', path.stat().st_size // 1024, 'kB')


def occurrences(word):
    """How often a word was seen. The source cuts words at an apostrophe, so "auto's" was counted as
    "auto" and "s": take it as a quarter of the rarest of the two."""
    if "'" not in word:
        return seen.get(word, 0)
    return min(seen.get(part, 0) for part in word.split("'") if part) // 4


seen = counts('nl', 'full')
dictionary = {w for w in (l.strip() for l in open(opentaal / 'wordlist.txt', encoding='utf8')) if WORD.match(w) and len(w) <= 28}
lower = {w for w in dictionary if w == w.lower()}
entries = {}
for w in dictionary:
    # "Pas" (a name) must not borrow how common "pas" is.
    entries[w] = level(0 if w != w.lower() and w.lower() in lower else occurrences(w.lower()))
folded = {w.lower() for w in dictionary}
for w, n in counts('nl', '50k').items():
    if w not in folded and WORD.match(w) and n >= 100:
        entries[w] = level(n) + '*'
for line in open(opentaal / 'elements' / 'corrections.tsv', encoding='utf8'):
    wrong, _, right = line.rstrip('\n').partition('\t')
    parts = right.split(' ')
    if WORD.match(wrong) and 4 <= len(wrong) <= 28 and wrong.lower() not in folded and not wrong.endswith(('ke', 'kes')) \
            and len(parts) <= 2 and all(p in dictionary for p in parts):
        entries[wrong] = level(seen.get(wrong.lower(), 0)) + '>' + right
write('nl', entries)

for language in ('en', 'de', 'fr'):
    write(language, {w: level(n) + '*' for w, n in counts(language, '50k').items() if WORD.match(w)})
