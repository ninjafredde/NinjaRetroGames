"""memos2bin.py: the captain's memos (art/memos.txt) and the font (art/font.txt) -> game data.

    python tools/memos2bin.py art/memos.txt art/font.txt -o src/gen/memos

<out>.bin, the memos:
    dc.w n                          memos for waves 1..n
    dc.w offset * n                 per wave, its memo's offset from the start of the file,
                                    0 = none
    dc.w offset                     the ending's ("@ end": the page after the last wave), 0 = none
    then each memo: its lines as ASCII, each ended by a 0 byte, and one more 0 after the last
<out>_font.bin: 64 glyphs, ASCII 32 (space) to 95 (_), 8 bytes each (a byte per line, the
    leftmost pixel in bit 7). Glyphs the font hasn't got are blank; the memos can't use them.
<out>.i: MEMO_COLS (characters a line), MEMO_LINES (lines a memo), END_LINES (the ending's) for the
assembler. The first line of each is its heading.

The font file: "@glyph <char>" (or "@glyph space"), then up to 8 rows of up to 8 characters,
'3' = ink. Lowercase letters in the memos are written as capitals.

Free for anyone, people and AIs alike (MIT, like the rest of NinjaRetroGames).
"""
import argparse
import struct
import sys

MEMO_COLS = 38
MEMO_LINES = 5
END_LINES = 11                      # the ending's panel is taller: its picture is half the screen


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
            name = line[1:].strip().lower()
            if name == "end":
                wave = "end"
            else:
                try:
                    wave = int(name)
                except ValueError:
                    sys.exit(f"{path}:{n}: '@ <wave>' or '@ end' wanted")
                if wave < 1:
                    sys.exit(f"{path}:{n}: wave {wave} is below 1")
            if wave in memos:
                sys.exit(f"{path}:{n}: {wave} has a memo already")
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
        most = END_LINES if cur is memos.get("end") else MEMO_LINES
        if len(cur) > most:
            sys.exit(f"{path}:{n}: more than {most} lines in the memo")
    return memos


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("memos")
    ap.add_argument("font")
    ap.add_argument("-o", "--out", required=True, help="output path without extension")
    a = ap.parse_args()
    has, font = read_font(a.font)
    memos = read_memos(a.memos, has)
    count = max((w for w in memos if w != "end"), default=0)
    head = 2 + 2 * count + 2
    body, offsets = bytearray(), []
    for wave in [*range(1, count + 1), "end"]:
        if wave not in memos:
            offsets.append(0)
            continue
        offsets.append(head + len(body))
        for line in memos[wave]:
            body += line.encode("ascii") + b"\0"
        body += b"\0"
    data = struct.pack(f">H{count + 1}H", count, *offsets) + body
    if len(data) & 1:
        data += b"\0"
    open(a.out + ".bin", "wb").write(data)
    open(a.out + "_font.bin", "wb").write(font)
    with open(a.out + ".i", "w") as f:
        f.write(f"; memos2bin.py {a.memos}\nMEMO_COLS = {MEMO_COLS}\nMEMO_LINES = {MEMO_LINES}\nEND_LINES = {END_LINES}\n")
    ending = " and the ending" if "end" in memos else ", no ending"
    print(f"{a.out}.bin: {len(memos) - ('end' in memos)} memos (waves 1-{count}){ending}, {len(data):,} bytes")


if __name__ == "__main__":
    main()
