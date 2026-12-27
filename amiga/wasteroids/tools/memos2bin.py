"""memos2bin.py: the captain's memos (art/memos.txt) and the font (art/font.txt) -> game data.

    python tools/memos2bin.py art/memos.txt art/font.txt -o src/gen/memos

<out>.bin, the memos:
    dc.w n                          memos for waves 1..n
    dc.w offset * n                 per wave, its memo's offset from the start of the file,
                                    0 = none
    then each memo: its lines as ASCII, each ended by a 0 byte, and one more 0 after the last
<out>_font.bin: 64 glyphs, ASCII 32 (space) to 95 (_), 8 bytes each (a byte per line, the
    leftmost pixel in bit 7). Glyphs the font hasn't got are blank; the memos can't use them.
<out>.i: MEMO_COLS (characters a line), MEMO_LINES (lines a memo) for the assembler.

The font file: "@glyph <char>" (or "@glyph space"), then up to 8 rows of up to 8 characters,
'3' = ink. Lowercase letters in the memos are written as capitals.

Free for anyone, people and AIs alike (MIT, like the rest of NinjaRetroGames).
"""
import argparse
import struct
import sys

MEMO_COLS = 38
MEMO_LINES = 5


def read_font(path):
    glyphs, cur = {}, None
    for raw in open(path, encoding="utf-8"):
        line = raw.rstrip("\n")
        if line.startswith(";"):
            continue
        if line.startswith("@glyph"):
            name = line[6:].strip()
            ch = " " if name == "space" else name
            if len(ch) != 1:
                sys.exit(f"{path}: '@glyph {name}': one character or 'space'")
            cur = glyphs.setdefault(ch, [])
            continue
        if cur is not None and line.strip():
            cur.append(line.strip()[:8])
    out = bytearray(64 * 8)
    for ch, rows in glyphs.items():
        code = ord(ch)
        if not 32 <= code < 96:
            continue
        for y, row in enumerate(rows[:8]):
            byte = 0
            for x, c in enumerate(row):
                if c == "3":
                    byte |= 0x80 >> x
            out[(code - 32) * 8 + y] = byte
    return set(glyphs), bytes(out)


def read_memos(path, has):
    memos, cur = {}, None
    for n, raw in enumerate(open(path, encoding="utf-8"), 1):
        line = raw.rstrip("\n").rstrip()
        if line.startswith(";"):
            continue
        if line.startswith("@"):
            try:
                wave = int(line[1:])
            except ValueError:
                sys.exit(f"{path}:{n}: '@ <wave>' wanted")
            if wave < 1 or wave in memos:
                sys.exit(f"{path}:{n}: wave {wave} is below 1 or has a memo already")
            cur = memos[wave] = []
            continue
        if not line:
            continue
        if cur is None:
            sys.exit(f"{path}:{n}: text before the first '@ <wave>'")
        line = line.upper()
        if len(line) > MEMO_COLS:
            sys.exit(f"{path}:{n}: {len(line)} characters, at most {MEMO_COLS}")
        bad = sorted({c for c in line if c not in has})
        if bad:
            sys.exit(f"{path}:{n}: the font has no {' '.join(bad)}")
        cur.append(line)
        if len(cur) > MEMO_LINES:
            sys.exit(f"{path}:{n}: more than {MEMO_LINES} lines in the memo")
    return memos


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("memos")
    ap.add_argument("font")
    ap.add_argument("-o", "--out", required=True, help="output path without extension")
    a = ap.parse_args()
    has, font = read_font(a.font)
    memos = read_memos(a.memos, has)
    count = max(memos, default=0)
    head = 2 + 2 * count
    body, offsets = bytearray(), []
    for wave in range(1, count + 1):
        if wave not in memos:
            offsets.append(0)
            continue
        offsets.append(head + len(body))
        for line in memos[wave]:
            body += line.encode("ascii") + b"\0"
        body += b"\0"
    data = struct.pack(f">H{count}H", count, *offsets) + body
    if len(data) & 1:
        data += b"\0"
    open(a.out + ".bin", "wb").write(data)
    open(a.out + "_font.bin", "wb").write(font)
    with open(a.out + ".i", "w") as f:
        f.write(f"; memos2bin.py {a.memos}\nMEMO_COLS = {MEMO_COLS}\nMEMO_LINES = {MEMO_LINES}\n")
    print(f"{a.out}.bin: {len(memos)} memos (waves 1-{count}), {len(data):,} bytes")


if __name__ == "__main__":
    main()
