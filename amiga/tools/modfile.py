"""modfile.py: read and write ProTracker MOD files (the 4-channel "M.K." kind), from Python.

A MOD is the Amiga's own music file: up to 31 SAMPLES (short 8-bit recordings, the
instruments), PATTERNS of 64 rows x 4 channels (which note, which sample, which effect, row
by row) and an ORDER: the patterns' play order. Paula plays the 4 channels; a player routine
on the Amiga reads the rows, 50 "ticks" a second, `speed` ticks a row.

The layout, all numbers big-endian:

    0     title, 20 bytes
    20    31 samples x 30 bytes: name (22), length in words (2), finetune (1, low nibble),
          volume 0-64 (1), loop start in words (2), loop length in words (2; 1 = no loop)
    950   song length: how many orders are used (1), restart (1, ignored: 127 is customary)
    952   the order: 128 pattern numbers
    1080  "M.K."
    1084  the patterns, 1024 bytes each: 64 rows x 4 channels x 4 bytes
    ...   the samples' data, signed 8-bit, one after another

A cell's 4 bytes: ssss pppp  pppp pppp  ssss eeee  xxxx yyyy
    s = sample number 1-31 (0 = keep the channel's), split high and low nibble
    p = the note as a Paula period (0 = no new note), e = effect 0-15, xy = its parameter

    from modfile import Mod, Sample, note
    m = Mod("test")
    m.samples[0] = Sample("square", data, volume=48, loop_start=0, loop_len=len(data))
    m.patterns.append(pattern); m.order = [0]
    open("test.mod", "wb").write(m.to_bytes())

Used by the games' tools (test tunes) and meant for NinjaMusicStudio's Amiga export (copied,
as the studios copy, they don't import).
"""
from __future__ import annotations

import struct
from dataclasses import dataclass, field

# ProTracker's periods, finetune 0, octaves 1-3 (C-1 = 856 ... B-3 = 113): 36 notes.
PERIODS = [856, 808, 762, 720, 678, 640, 604, 570, 538, 508, 480, 453,
           428, 404, 381, 360, 340, 320, 302, 285, 269, 254, 240, 226,
           214, 202, 190, 180, 170, 160, 151, 143, 135, 127, 120, 113]
NAMES = ["C-", "C#", "D-", "D#", "E-", "F-", "F#", "G-", "G#", "A-", "A#", "B-"]


def note(name: str) -> int:
    """'C-2', 'F#3' -> its period (ProTracker octaves 1-3); '---' or '' -> 0 (no note)."""
    if not name or name.startswith("-"):
        return 0
    if name[:2].upper() not in NAMES or len(name) < 3 or not name[2].isdigit():
        raise ValueError(f"not a note: {name}")
    n = NAMES.index(name[:2].upper())
    octave = int(name[2])
    if not 1 <= octave <= 3:
        raise ValueError(f"{name}: ProTracker notes go from C-1 to B-3")
    return PERIODS[(octave - 1) * 12 + n]


@dataclass
class Sample:
    name: str = ""
    data: bytes = b""            # signed 8-bit; an even length is written (padded with 0)
    volume: int = 64
    finetune: int = 0            # -8..7
    loop_start: int = 0          # bytes (even)
    loop_len: int = 0            # bytes; 0 or 2 = no loop


@dataclass
class Cell:
    period: int = 0
    sample: int = 0
    effect: int = 0
    param: int = 0


def empty_pattern() -> list[list[Cell]]:
    return [[Cell() for _ in range(4)] for _ in range(64)]


@dataclass
class Mod:
    title: str = ""
    samples: list[Sample] = field(default_factory=lambda: [Sample() for _ in range(31)])
    patterns: list[list[list[Cell]]] = field(default_factory=list)
    order: list[int] = field(default_factory=list)

    def to_bytes(self) -> bytes:
        if not 1 <= len(self.order) <= 128:
            raise ValueError("the order needs 1-128 entries")
        if max(self.order) >= len(self.patterns):
            raise ValueError("the order names a pattern that isn't there")
        out = bytearray(self.title.encode("latin-1")[:20].ljust(20, b"\0"))
        datas = []
        for s in self.samples:
            d = bytes(s.data) + (b"\0" if len(s.data) % 2 else b"")
            if len(d) > 131070:
                raise ValueError(f"sample {s.name}: longer than a MOD sample can be (128 KB)")
            looped = s.loop_len > 2
            ls, ll = (s.loop_start // 2, s.loop_len // 2) if looped else (0, 1)
            if looped and (s.loop_start + s.loop_len > len(d)):
                raise ValueError(f"sample {s.name}: the loop runs past its end")
            out += s.name.encode("latin-1")[:22].ljust(22, b"\0")
            out += struct.pack(">HBBHH", len(d) // 2, s.finetune & 15, max(0, min(64, s.volume)), ls, ll)
            datas.append(d)
        out += bytes([len(self.order), 127]) + bytes(self.order).ljust(128, b"\0") + b"M.K."
        for pat in self.patterns[:max(self.order) + 1]:
            if len(pat) != 64 or any(len(r) != 4 for r in pat):
                raise ValueError("a pattern is 64 rows of 4 cells")
            for row in pat:
                for c in row:
                    if not (0 <= c.sample <= 31 and 0 <= c.period < 4096 and 0 <= c.effect < 16 and 0 <= c.param < 256):
                        raise ValueError(f"a cell out of range: {c}")
                    out += bytes([(c.sample & 0xF0) | (c.period >> 8), c.period & 0xFF,
                                  ((c.sample & 15) << 4) | c.effect, c.param])
        for d in datas:
            out += d
        return bytes(out)

    @classmethod
    def from_bytes(cls, b: bytes) -> "Mod":
        if b[1080:1084] not in (b"M.K.", b"M!K!", b"4CHN", b"FLT4"):
            raise ValueError(f"not a 4-channel MOD (its tag is {b[1080:1084]!r})")
        m = cls(b[:20].rstrip(b"\0").decode("latin-1"))
        heads = []
        for i in range(31):
            o = 20 + i * 30
            name = b[o:o + 22].rstrip(b"\0").decode("latin-1", "replace")
            length, ft, vol, ls, ll = struct.unpack(">HBBHH", b[o + 22:o + 30])
            heads.append((name, length * 2, ft, vol, ls * 2, ll * 2))
        n = b[950]
        m.order = list(b[952:952 + n])
        npat = max(b[952:1080]) + 1
        p = 1084
        for _ in range(npat):
            pat = []
            for _r in range(64):
                row = []
                for _c in range(4):
                    a, bb, c, d = b[p:p + 4]
                    row.append(Cell((a & 15) << 8 | bb, (a & 0xF0) | (c >> 4), c & 15, d))
                    p += 4
                pat.append(row)
            m.patterns.append(pat)
        for i, (name, length, ft, vol, ls, ll) in enumerate(heads):
            ft = ft & 15
            m.samples[i] = Sample(name, b[p:p + length], vol, ft - 16 if ft > 7 else ft, ls, ll if ll > 2 else 0)
            p += length
        return m
