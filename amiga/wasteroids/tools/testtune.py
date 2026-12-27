"""testtune.py: a short test tune for the MOD player -> art/music/test.mod.

Not the game's music: a tune that uses each effect the player handles, so a wrong effect is
heard (and openmpt123 can render the same file for comparison). The instruments are drawn
by maths: single-cycle waves that loop (square, pulse, saw) and one-shot drums (noise).

The patterns below read like a tracker's screen: a row per line, the 4 channels side by
side, each cell "note sample effect", ... = empty. Effects are hex, as in ProTracker:
    0xy arpeggio   1xx slide up   2xx slide down   3xx slide to the note   4xy vibrato
    Axy volume slide   Bxx jump to order   Cxx volume   Dxx next pattern at row   Fxx speed

    python tools/testtune.py
"""
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE.parent / "tools"))
from modfile import Cell, Mod, Sample, empty_pattern, note  # noqa: E402

rng = np.random.default_rng(64)


def s8(x):
    return (np.clip(np.round(np.asarray(x) * 127), -128, 127).astype(np.int8)).tobytes()


def cycle(n, kind):
    t = np.arange(n) / n
    if kind == "square":
        return np.where(t < 0.5, 0.8, -0.8)
    if kind == "pulse":
        return np.where(t < 0.25, 0.8, -0.8)
    if kind == "saw":
        return 0.9 - 1.8 * t
    raise ValueError(kind)


def drum(length, hz_from, hz_to, noise, power=2.0):
    """A one-shot: a falling sine mixed with noise, dying away; first word 0 (MOD custom)."""
    t = np.arange(length) / 8287
    f = hz_from * (hz_to / hz_from) ** (t / t[-1])
    x = np.sin(2 * np.pi * np.cumsum(f) / 8287) * (1 - noise) + rng.uniform(-1, 1, length) * noise
    x *= (1 - t / t[-1]) ** power
    x[:2] = 0
    return x


SAMPLES = [
    Sample("square lead", s8(cycle(32, "square")), 40, loop_start=0, loop_len=32),
    Sample("saw bass", s8(cycle(64, "saw")), 48, loop_start=0, loop_len=64),
    Sample("kick", s8(drum(1800, 160, 45, 0.05, 2.5)), 64),
    Sample("snare", s8(drum(2400, 220, 140, 0.75, 1.6)), 52),
    Sample("hat", s8(drum(500, 5000, 5000, 1.0, 3.0)), 32),
    Sample("pulse chord", s8(cycle(32, "pulse")), 28, loop_start=0, loop_len=32),
]

# 16 rows each (pattern rows 0-15, 16-31, ... are filled by repeating where marked)
P0 = """
C-2 1 F06 | A-1 2 ... | C-2 3 ... | A-2 6 037
... . ... | ... . ... | C-2 5 ... | ... . 037
E-2 1 ... | A-2 2 ... | C-2 4 ... | ... . 037
... . 403 | ... . ... | C-2 5 ... | ... . 037
G-2 1 ... | A-1 2 ... | C-2 3 ... | F-2 6 047
... . 403 | ... . ... | C-2 5 ... | ... . 047
A-2 1 ... | A-2 2 ... | C-2 4 ... | ... . 047
... . A02 | ... . ... | C-2 5 ... | ... . 047
G-2 1 ... | G-1 2 ... | C-2 3 ... | G-2 6 047
... . ... | ... . ... | C-2 5 ... | ... . 047
E-2 1 ... | G-2 2 ... | C-2 4 ... | ... . 047
... . 404 | ... . ... | C-2 5 ... | ... . 047
D-2 1 ... | E-1 2 ... | C-2 3 ... | E-2 6 037
... . 404 | ... . ... | C-2 5 ... | ... . 037
... . A03 | E-2 2 ... | C-2 4 ... | ... . 037
... . A03 | ... . 202 | C-2 5 ... | ... . 037
"""
P1 = """
C-3 1 ... | F-1 2 ... | C-2 3 ... | F-2 6 047
... . 102 | ... . ... | C-2 5 ... | ... . 047
A-2 1 C30 | F-2 2 ... | C-2 4 ... | ... . 047
... . ... | ... . ... | C-2 5 ... | ... . 047
C-3 1 C40 | G-1 2 ... | C-2 3 ... | G-2 6 047
... . ... | ... . ... | C-2 5 ... | ... . 047
D-3 1 ... | G-2 2 ... | C-2 4 ... | ... . 047
... . 403 | ... . ... | C-2 5 ... | ... . 047
E-3 1 ... | A-1 2 ... | C-2 3 ... | A-2 6 037
... . 404 | ... . ... | C-2 5 ... | ... . 037
... . ... | A-2 2 ... | C-2 4 ... | ... . 037
G-2 . 308 | ... . ... | C-2 5 ... | ... . 037
... . 308 | E-1 2 ... | C-2 3 ... | E-2 6 037
... . A02 | E-2 2 ... | C-2 4 ... | ... . 037
... . A04 | ... . ... | C-2 4 ... | ... . 037
... . A04 | ... . ... | C-2 4 C20 | ... . 037
"""


def parse(text):
    rows = []
    for line in text.strip().splitlines():
        cells = []
        for part in line.split("|"):
            n, s, e = part.split()
            cells.append(Cell(note(n) if n != "..." else 0, int(s) if s != "." else 0,
                              *((int(e[0], 16), int(e[1:], 16)) if e != "..." else (0, 0))))
        rows.append(cells)
    return rows


def pattern(*blocks, end=None):
    """64 rows from 16-row blocks; end = (effect, param) on the last row's channel 0."""
    pat = empty_pattern()
    rows = [r for b in blocks for r in parse(b)]
    for i, r in enumerate(rows[:64]):
        pat[i] = r
    if end:
        pat[63][0].effect, pat[63][0].param = end
    return pat


def main():
    m = Mod("wasteroids test tune")
    for i, s in enumerate(SAMPLES):
        m.samples[i] = s
    m.patterns = [pattern(P0, P0, P0, P1), pattern(P1, P0, P1, P1, end=(0xB, 0))]
    m.patterns[1][31][1] = Cell(0, 0, 0xD, 0)          # half way: on to the next order (Dxx)
    m.order = [0, 1, 0]
    out = HERE / "art" / "music"
    out.mkdir(parents=True, exist_ok=True)
    data = m.to_bytes()
    (out / "test.mod").write_bytes(data)
    print(f"{out / 'test.mod'}: {len(data):,} bytes, {len(m.patterns)} patterns, order {m.order}")


if __name__ == "__main__":
    main()
