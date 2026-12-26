"""png2bob.py: an indexed PNG strip of frames -> blitter objects ("bobs") with their masks.

A bob is a picture the blitter pastes into a playfield's bitmap. It is cut out with a MASK
(1 where the picture is, 0 where it is see-through), so the background shows around it:
    screen = (mask AND picture) OR (NOT mask AND screen)
To put a bob at any pixel, the blitter shifts it right by 0-15 pixels as it copies, so each
line gets one extra word, left empty, for the shifted-out pixels to land in.

The PNG holds the frames side by side, all the same width (--frame, a multiple of 16) and
the PNG's full height, colours 0 to 2^planes - 1, colour 0 see-through. The colours are the
playfield's: the PNG's own palette isn't used.

Output, ready to incbin, per frame: the picture, then the mask. Both are interleaved like the
screen, line by line, a plane at a time, (frame width / 16 + 1) words per plane line; the
mask's lines are repeated for every plane, so one blit covers all planes.
    <out>.bin
    <out>.i      <SYM>_W, <SYM>_H, <SYM>_FRAMES, <SYM>_WORDS (per plane line, with the spare),
                 <SYM>_BYTES (one frame: picture + mask)

    python png2bob.py rock_big.png -o gen/rock_big --sym BIG --frame 32 [--planes 3]
"""
import argparse
import struct
import sys

from PIL import Image


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("png")
    ap.add_argument("-o", "--out", required=True, help="output path without extension")
    ap.add_argument("--sym", required=True, help="name for the assembler symbols, e.g. BIG")
    ap.add_argument("--frame", type=int, required=True, help="frame width in pixels, a multiple of 16")
    ap.add_argument("--planes", type=int, default=3)
    a = ap.parse_args()

    im = Image.open(a.png)
    if im.mode != "P":
        sys.exit(f"{a.png}: must be an indexed (palette) PNG, it is {im.mode}")
    if a.frame % 16 or im.width % a.frame:
        sys.exit(f"{a.png}: {im.width} wide is not whole frames of {a.frame} (a multiple of 16)")
    top = max(im.tobytes())
    if top >= 1 << a.planes:
        sys.exit(f"{a.png}: uses colour {top}, {a.planes} planes hold colours 0-{(1 << a.planes) - 1}")

    px = im.load()
    words_per = a.frame // 16 + 1
    out = []
    frames = im.width // a.frame
    for f in range(frames):
        x0 = f * a.frame
        picture, mask = [], []
        for y in range(im.height):
            m_line = []
            for w in range(words_per):
                m = 0
                for bit in range(16):
                    x = w * 16 + bit
                    if x < a.frame and px[x0 + x, y]:
                        m |= 0x8000 >> bit
                m_line.append(m)
            for p in range(a.planes):
                for w in range(words_per):
                    word = 0
                    for bit in range(16):
                        x = w * 16 + bit
                        if x < a.frame and px[x0 + x, y] >> p & 1:
                            word |= 0x8000 >> bit
                    picture.append(word)
                mask += m_line
        out += picture + mask
    open(a.out + ".bin", "wb").write(struct.pack(f">{len(out)}H", *out))
    nbytes = len(out) * 2 // frames
    open(a.out + ".i", "w").write(f"{a.sym}_W = {a.frame}\n{a.sym}_H = {im.height}\n{a.sym}_FRAMES = {frames}\n"
                                  f"{a.sym}_WORDS = {words_per}\n{a.sym}_BYTES = {nbytes}\n")
    print(f"{a.png}: {frames} frame(s) of {a.frame}x{im.height}, {len(out) * 2:,} bytes")


if __name__ == "__main__":
    main()
