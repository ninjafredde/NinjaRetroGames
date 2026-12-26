"""png2tiles.py: an indexed PNG of square tiles -> Amiga bitplane tiles + the palette.

The PNG must be in palette mode (Photoshop: Image -> Mode -> Indexed Color), using no more
colours than the planes allow (3 planes = 8 colours). Tiles are read left to right, top to bottom.

Output, ready to incbin:
    <out>.bin       per tile, per line, one word per plane (plane 0 first):
                    16x16 at 3 planes = 16 lines x 3 words = 96 bytes a tile.
                    That is the order the screen is laid out in ("interleaved": each display line
                    holds plane 0, then plane 1, then plane 2), so a tile copies line by line.
    <out>_pal.bin   the palette as Amiga colour words, $0RGB (4 bits per gun), 2^planes of them.

A pixel's colour number n is spread over the planes: bit 0 of n goes to plane 0, bit 1 to
plane 1, and so on. Leftmost pixel = the highest bit of each word.

    python png2tiles.py tiles.png -o gen/tiles [--planes 3] [--size 16]
"""
import argparse
import struct
import sys

from PIL import Image


def amiga_colour(r, g, b):
    """8-bit RGB -> $0RGB, rounding each gun to the nearest of 16 steps (x17)."""
    return (round(r / 17) << 8) | (round(g / 17) << 4) | round(b / 17)


def tile_words(px, x0, y0, size, planes):
    out = []
    for y in range(y0, y0 + size):
        for p in range(planes):
            for wx in range(x0, x0 + size, 16):
                word = 0
                for bit in range(16):
                    if px[wx + bit, y] >> p & 1:
                        word |= 0x8000 >> bit
                out.append(word)
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("png")
    ap.add_argument("-o", "--out", required=True, help="output path without extension")
    ap.add_argument("--planes", type=int, default=3)
    ap.add_argument("--size", type=int, default=16, help="tile width and height, a multiple of 16")
    a = ap.parse_args()

    im = Image.open(a.png)
    if im.mode != "P":
        sys.exit(f"{a.png}: must be an indexed (palette) PNG, it is {im.mode}")
    if im.width % a.size or im.height % a.size or a.size % 16:
        sys.exit(f"{a.png}: {im.width}x{im.height} is not whole {a.size}x{a.size} tiles")
    px = im.load()
    top = max(im.tobytes())  # palette mode: one byte per pixel, the colour number
    if top >= 1 << a.planes:
        sys.exit(f"{a.png}: uses colour {top}, {a.planes} planes hold colours 0-{(1 << a.planes) - 1}")

    words = []
    count = 0
    for ty in range(0, im.height, a.size):
        for tx in range(0, im.width, a.size):
            words += tile_words(px, tx, ty, a.size, a.planes)
            count += 1
    open(a.out + ".bin", "wb").write(struct.pack(f">{len(words)}H", *words))

    pal = im.getpalette()[:3 * (1 << a.planes)]
    pal += [0] * (3 * (1 << a.planes) - len(pal))
    colours = [amiga_colour(*pal[i:i + 3]) for i in range(0, len(pal), 3)]
    open(a.out + "_pal.bin", "wb").write(struct.pack(f">{len(colours)}H", *colours))
    print(f"{a.png}: {count} tiles, {len(words) * 2:,} bytes, palette " + " ".join(f"{c:03x}" for c in colours))


if __name__ == "__main__":
    main()
