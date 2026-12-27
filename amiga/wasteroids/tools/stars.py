"""stars.py: makes art/levels/space/stars.png, open space's back picture: a strip of stars.

640x64, an indexed PNG of 8 colours (0 see-through, 1-7 dim blue-grey to white), in eight rows
of 8 lines. Row 0 is the farthest: many dim stars. Row 7 the nearest: a few bright ones, some
with a glint. The game shows the back in 32 bands of 8 lines, each band one of these rows moving
at its own speed (the band table in src/levels/space.s: row k is meant to move at (k+1)/16 of
the front's speed, so the far stars crawl and the near ones hurry). The strip loops sideways,
like any back picture.

Run it only to make the picture again (it's in git, like the sounds sfx.py makes):
    python tools/stars.py
"""
import random

from PIL import Image

W, ROWS, ROW_H = 640, 8, 8
PALETTE = [  # $0RGB steps x17: see-through, then dim to bright
    (0x00, 0x00, 0x00), (0x22, 0x22, 0x33), (0x33, 0x33, 0x55), (0x55, 0x55, 0x77),
    (0x77, 0x77, 0x99), (0x99, 0x99, 0xbb), (0xcc, 0xcc, 0xdd), (0xff, 0xff, 0xff),
]
COUNT = [18, 16, 14, 12, 11, 10, 8, 7]  # stars per row, across 640 pixels


def main():
    rnd = random.Random(1988)
    im = Image.new("P", (W, ROWS * ROW_H), 0)
    flat = [c for rgb in PALETTE for c in rgb]
    im.putpalette(flat + [0] * (768 - len(flat)))
    px = im.load()
    for row in range(ROWS):
        lo = 1 + row * 5 // (ROWS - 1)          # row 0: colours 1-2, row 7: 6-7
        for _ in range(COUNT[row]):
            x = rnd.randrange(W)
            y = row * ROW_H + rnd.randrange(1, ROW_H - 1)
            c = min(7, lo + rnd.randrange(2))
            px[x, y] = c
            if row >= 6 and rnd.random() < 0.4:  # a glint: a small cross, dimmer arms
                for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                    px[(x + dx) % W, y + dy] = max(1, c - 3)
    im.save("art/levels/space/stars.png")
    print("art/levels/space/stars.png:", W, "x", ROWS * ROW_H)


if __name__ == "__main__":
    main()
