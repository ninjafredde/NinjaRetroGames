"""iff2bitmap.py: an IFF ILBM picture -> an Amiga interleaved bitmap + its palette.

IFF ILBM is the Amiga's own picture file: what Deluxe Paint, Personal Paint and Brilliance save,
what img2amiga.py writes, and what NinjaGameStudio's Amiga pictures are. This unpacks one into
the form a game shows straight from memory, the same output as png2bitmap.py:

    <out>.bin       the bitmap, interleaved: for each line, plane 0's words, then plane 1's, ...
    <out>_pal.bin   the palette as Amiga colour words, $0RGB, 2^planes of them
    <out>.i         <SYM>_W, <SYM>_H, <SYM>_PLANES for the assembler

The file's chunks: BMHD (size, planes, packing), CMAP (the palette, 8-bit RGB), BODY (the
picture, line by line and plane by plane, either as is or packed with ByteRun1: a count byte n,
then n+1 bytes as they are when n is 0..127, or one byte repeated 257-n times when n is
129..255). HAM and EHB pictures are refused: their colours aren't a plain palette. A mask plane
(BMHD masking 1) is skipped.

    python iff2bitmap.py title.iff -o gen/title --sym TITLE [--planes 5] [--top 32 --lines 192]

--top and --lines keep a band of the picture: lines top to top+lines-1.

Free for anyone, people and AIs alike (MIT, like the rest of NinjaRetroGames).
"""
import argparse
import struct
import sys


def chunks(data: bytes) -> dict:
    if data[:4] != b"FORM" or data[8:12] != b"ILBM":
        raise ValueError("not an IFF ILBM picture (no FORM ... ILBM)")
    out, i = {}, 12
    while i + 8 <= len(data):
        cid, n = data[i:i + 4], struct.unpack(">I", data[i + 4:i + 8])[0]
        out.setdefault(cid, data[i + 8:i + 8 + n])
        i += 8 + n + (n & 1)              # chunks are padded to an even length
    return out


def unpack_byterun1(src: bytes, size: int) -> bytes:
    out, j = bytearray(), 0
    while len(out) < size and j < len(src):
        n = src[j]
        j += 1
        if n < 128:
            out += src[j:j + n + 1]
            j += n + 1
        elif n > 128:
            out += bytes([src[j]]) * (257 - n)
            j += 1                        # 128 is a no-op
    if len(out) < size:
        raise ValueError(f"BODY unpacks to {len(out)} bytes, the picture needs {size}")
    return bytes(out[:size])


def read(data: bytes) -> dict:
    """{w, h, planes, rows: interleaved bitmap bytes, palette: [(r, g, b)]} from an ILBM file."""
    ch = chunks(data)
    if b"BMHD" not in ch or b"BODY" not in ch:
        raise ValueError("an ILBM needs BMHD and BODY chunks")
    w, h, _x, _y, planes, masking, comp = struct.unpack(">HHhhBBB", ch[b"BMHD"][:11])
    if b"CAMG" in ch:
        camg = struct.unpack(">I", ch[b"CAMG"][:4])[0]
        if camg & 0x800:
            raise ValueError("a HAM picture: its colours aren't a palette (convert it to 32 colours first)")
        if camg & 0x80:
            raise ValueError("an EHB picture (64 colours, half of them darker): not a plain palette")
    row = (w + 15) // 16 * 2              # bytes per line of one plane: whole words
    stored = planes + (1 if masking == 1 else 0)
    size = row * stored * h
    body = ch[b"BODY"]
    if comp == 1:
        body = unpack_byterun1(body, size)
    elif comp != 0:
        raise ValueError(f"unknown packing {comp} (0 = none, 1 = ByteRun1)")
    elif len(body) < size:
        raise ValueError("BODY is short")
    rows = bytearray()
    for y in range(h):                    # drop the mask plane: lines of planes 0..planes-1
        line = body[y * row * stored:(y + 1) * row * stored]
        rows += line[:row * planes]
    cmap = ch.get(b"CMAP", b"")
    palette = [tuple(cmap[k:k + 3]) for k in range(0, len(cmap) - 2, 3)]
    return {"w": row * 8, "h": h, "planes": planes, "rows": bytes(rows), "palette": palette}


def amiga_colour(r, g, b):
    """8-bit RGB -> $0RGB, rounding each gun to the nearest of 16 steps (x17)."""
    return (round(r / 17) << 8) | (round(g / 17) << 4) | round(b / 17)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("iff")
    ap.add_argument("-o", "--out", required=True, help="output path without extension")
    ap.add_argument("--sym", required=True, help="name for the assembler symbols, e.g. TITLE")
    ap.add_argument("--planes", type=int, help="refuse a picture with another number of planes")
    ap.add_argument("--top", type=int, default=0, help="first line to keep")
    ap.add_argument("--lines", type=int, help="lines to keep (default: to the bottom)")
    a = ap.parse_args()

    try:
        pic = read(open(a.iff, "rb").read())
    except (OSError, ValueError) as e:
        sys.exit(f"{a.iff}: {e}")
    if a.planes and pic["planes"] != a.planes:
        sys.exit(f"{a.iff}: has {pic['planes']} planes, the game shows {a.planes}")
    lines = a.lines if a.lines is not None else pic["h"] - a.top
    if a.top < 0 or lines < 1 or a.top + lines > pic["h"]:
        sys.exit(f"{a.iff}: lines {a.top}-{a.top + lines - 1} aren't all in its {pic['h']}")
    line = pic["w"] // 8 * pic["planes"]
    pic["rows"] = pic["rows"][a.top * line:(a.top + lines) * line]
    pic["h"] = lines
    colours = pic["palette"][:1 << pic["planes"]]
    colours += [(0, 0, 0)] * ((1 << pic["planes"]) - len(colours))

    open(a.out + ".bin", "wb").write(pic["rows"])
    open(a.out + "_pal.bin", "wb").write(b"".join(struct.pack(">H", amiga_colour(*c)) for c in colours))
    with open(a.out + ".i", "w") as f:
        f.write(f"; iff2bitmap.py {a.iff}\n")
        f.write(f"{a.sym}_W = {pic['w']}\n{a.sym}_H = {pic['h']}\n{a.sym}_PLANES = {pic['planes']}\n")
    print(f"{a.out}.bin: {pic['w']}x{pic['h']}, {pic['planes']} planes, {len(pic['rows']):,} bytes")


if __name__ == "__main__":
    main()
