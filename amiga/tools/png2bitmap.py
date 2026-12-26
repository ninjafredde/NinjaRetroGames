"""png2bitmap.py: an indexed PNG picture -> an Amiga interleaved bitmap + its palette.

The PNG must be in palette mode (Photoshop: Image -> Mode -> Indexed Color), using no more
colours than the planes allow (3 planes = 8 colours), and a multiple of 16 pixels wide.

Output, ready to incbin:
    <out>.bin       the bitmap, interleaved: for each line, plane 0's words, then plane 1's, ...
    <out>_pal.bin   the palette as Amiga colour words, $0RGB, 2^planes of them
    <out>.i         <SYM>_W, <SYM>_H, <SYM>_REPEAT for the assembler

--repeat N appends a copy of the picture's first N pixels at its right edge. That makes a
picture that loops sideways: the display can start anywhere in the first <width> pixels and
still find a whole screen's worth (320 + 16 for the scroll delay = 336, rounded to 352) in order.

    python png2bitmap.py back.png -o gen/back --sym BACK [--planes 3] [--repeat 352]
"""
import argparse
import struct
import sys

from PIL import Image


def amiga_colour(r, g, b):
    """8-bit RGB -> $0RGB, rounding each gun to the nearest of 16 steps (x17)."""
    return (round(r / 17) << 8) | (round(g / 17) << 4) | round(b / 17)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("png")
    ap.add_argument("-o", "--out", required=True, help="output path without extension")
    ap.add_argument("--sym", required=True, help="name for the assembler symbols, e.g. BACK")
    ap.add_argument("--planes", type=int, default=3)
    ap.add_argument("--repeat", type=int, default=0, help="pixels of the left edge to repeat on the right")
    a = ap.parse_args()

    im = Image.open(a.png)
    if im.mode != "P":
        sys.exit(f"{a.png}: must be an indexed (palette) PNG, it is {im.mode}")
    if im.width % 16 or a.repeat % 16 or a.repeat > im.width:
        sys.exit(f"{a.png}: width ({im.width}) and --repeat ({a.repeat}) must be multiples of 16, repeat <= width")
    top = max(im.tobytes())
    if top >= 1 << a.planes:
        sys.exit(f"{a.png}: uses colour {top}, {a.planes} planes hold colours 0-{(1 << a.planes) - 1}")

    px = im.load()
    width = im.width + a.repeat
    words = []
    for y in range(im.height):
        for p in range(a.planes):
            for wx in range(0, width, 16):
                word = 0
                for bit in range(16):
                    if px[(wx + bit) % im.width, y] >> p & 1:
                        word |= 0x8000 >> bit
                words.append(word)
    open(a.out + ".bin", "wb").write(struct.pack(f">{len(words)}H", *words))

    pal = im.getpalette()[:3 * (1 << a.planes)]
    pal += [0] * (3 * (1 << a.planes) - len(pal))
    colours = [amiga_colour(*pal[i:i + 3]) for i in range(0, len(pal), 3)]
    open(a.out + "_pal.bin", "wb").write(struct.pack(f">{len(colours)}H", *colours))
    open(a.out + ".i", "w").write(f"{a.sym}_W = {im.width}\n{a.sym}_H = {im.height}\n{a.sym}_REPEAT = {a.repeat}\n")
    print(f"{a.png}: {im.width}x{im.height} (+{a.repeat} repeated), {len(words) * 2:,} bytes, palette "
          + " ".join(f"{c:03x}" for c in colours))


if __name__ == "__main__":
    main()
