"""png2sprite.py: an indexed PNG -> Amiga hardware sprite data + its palette.

A hardware sprite is 16 pixels wide and as tall as you like, 3 colours + see-through. Two
sprites can be ATTACHED (sprite 0 with 1, 2 with 3, ...): the pair then shows one 16-pixel
sprite in 15 colours + see-through. Wider pictures are cut into 16-pixel strips, one sprite
(or pair) each, which the game places side by side.

The PNG must be in palette mode, a multiple of 16 pixels wide, and use colours 0-3
(plain) or 0-15 (--attached). Colour 0 is see-through.

Each sprite's data, as the sprite DMA reads it:
    SPRxPOS, SPRxCTL        position words, left 0: the game fills them in every frame
    DATA, DATB              one pair per line: DATA holds bit 0 of each pixel's colour, DATB bit 1
    ...
    0, 0                    the end
In an attached pair the even sprite holds colour bits 0-1, the odd sprite bits 2-3; the game
sets the ATTACH bit in the odd sprite's SPRxCTL. Attached sprites show COLOR16-31.

Output, ready to incbin:
    <out>.bin       the sprites in channel order: strip 0 (even, odd if attached), strip 1, ...
                    With --mirror, then the same again for the picture flipped left-right.
    <out>_pal.bin   the palette, $0RGB words: 16 (attached) or 4
    <out>_mask.bin  with --mask: per line, width/16 words, 1 where the picture isn't see-through
                    (bit 15 = the leftmost pixel); with --mirror the flipped picture's after.
                    For collisions: AND it with what's under the sprite.
    <out>.i         <SYM>_W, <SYM>_H, <SYM>_SPRITES (per picture), <SYM>_BYTES (per sprite)

    python png2sprite.py ship.png -o gen/ship --sym SHIP --attached --mirror [--mask]
"""
import argparse
import struct
import sys

from PIL import Image


def amiga_colour(r, g, b):
    return (round(r / 17) << 8) | (round(g / 17) << 4) | round(b / 17)


def sprite(px, x0, h, shift):
    """One sprite's words for the strip at x0, using colour bits shift and shift+1."""
    words = [0, 0]                                   # SPRxPOS, SPRxCTL
    for y in range(h):
        data = datb = 0
        for bit in range(16):
            c = px(x0 + bit, y) >> shift
            if c & 1:
                data |= 0x8000 >> bit
            if c & 2:
                datb |= 0x8000 >> bit
        words += [data, datb]
    return words + [0, 0]                            # the end


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("png")
    ap.add_argument("-o", "--out", required=True, help="output path without extension")
    ap.add_argument("--sym", required=True, help="name for the assembler symbols, e.g. SHIP")
    ap.add_argument("--attached", action="store_true", help="15 colours: a pair of sprites per strip")
    ap.add_argument("--mirror", action="store_true", help="also the picture flipped left-right")
    ap.add_argument("--mask", action="store_true", help="also <out>_mask.bin, for collisions")
    a = ap.parse_args()

    im = Image.open(a.png)
    if im.mode != "P":
        sys.exit(f"{a.png}: must be an indexed (palette) PNG, it is {im.mode}")
    if im.width % 16:
        sys.exit(f"{a.png}: {im.width} pixels wide, must be a multiple of 16")
    colours = 16 if a.attached else 4
    top = max(im.tobytes())
    if top >= colours:
        sys.exit(f"{a.png}: uses colour {top}, {'attached' if a.attached else 'plain'} sprites hold 0-{colours - 1}")

    raw = im.load()
    pictures = [lambda x, y: raw[x, y]]
    if a.mirror:
        pictures.append(lambda x, y: raw[im.width - 1 - x, y])
    words = []
    for px in pictures:
        for x0 in range(0, im.width, 16):
            words += sprite(px, x0, im.height, 0)
            if a.attached:
                words += sprite(px, x0, im.height, 2)
    open(a.out + ".bin", "wb").write(struct.pack(f">{len(words)}H", *words))
    if a.mask:
        mask = []
        for px in pictures:
            for y in range(im.height):
                for x0 in range(0, im.width, 16):
                    mask.append(sum(0x8000 >> i for i in range(16) if px(x0 + i, y)))
        open(a.out + "_mask.bin", "wb").write(struct.pack(f">{len(mask)}H", *mask))

    pal = im.getpalette()[:3 * colours]
    pal += [0] * (3 * colours - len(pal))
    cw = [amiga_colour(*pal[i:i + 3]) for i in range(0, len(pal), 3)]
    open(a.out + "_pal.bin", "wb").write(struct.pack(f">{len(cw)}H", *cw))
    per = im.width // 16 * (2 if a.attached else 1)
    nbytes = (2 + im.height * 2 + 2) * 2
    open(a.out + ".i", "w").write(f"{a.sym}_W = {im.width}\n{a.sym}_H = {im.height}\n"
                                  f"{a.sym}_SPRITES = {per}\n{a.sym}_BYTES = {nbytes}\n")
    print(f"{a.png}: {im.width}x{im.height}, {per} sprites{' x2 (mirrored)' if a.mirror else ''}, "
          f"{len(words) * 2:,} bytes, palette " + " ".join(f"{c:03x}" for c in cw))


if __name__ == "__main__":
    main()
