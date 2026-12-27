"""planet.py: draws level 3's art, the flight over a planet (placeholders, like stars.py's stars):

  art/levels/planet/tiles.png  the ground, 16x16 tiles in the belt's palette (the rocks and the
                               Dilettante are drawn in the same colours, so they must stay)
  art/levels/planet/map.txt    128 columns: open sky, the ground rolling along rows 11-13
  art/levels/planet/back.png   640x120, the back: a row of stars, then three mountain ranges

The back is shown in bands (src/levels/planet.s): the stars at the top crawl, the far range moves
at 2/16 of the front's speed, the middle one at 4/16, the near hills at 6/16. Bands can't overlap,
so each range's strip is painted on the colour of the range behind it: where one strip ends and
the next begins, the colours already match.

Run it only to draw them again (they're in git):
    python tools/planet.py
"""
import math
import random

from PIL import Image

OUT = "art/levels/planet/"
W = 640


def rgb(c):
    return ((c >> 8) & 15) * 17, ((c >> 4) & 15) * 17, (c & 15) * 17


def palette_image(size, colours):
    im = Image.new("P", size, 0)
    flat = [v for c in colours for v in c]
    im.putpalette(flat + [0] * (768 - len(flat)))
    return im


# ---------------------------------------------------------------------------
# The ground. The belt's colours: 1 $212 darkest, 2 $434, 3 $656, 4 $a87 tan, 5 $345 blue-grey,
# 6 $89a light blue-grey, 7 $fa2 amber.
TILES = ".#=/\\okiA"  # empty, fill, flat top, slope up, slope down, crater, boulder, crystal, beacon


def ground(rnd):
    return 1 if rnd.random() < 0.6 else (2 if rnd.random() < 0.85 else 5)


def surface_tile(px, ox, top, rnd):
    """Ground below top(x) (the surface line per column), a tan edge on it, darker below."""
    for x in range(16):
        t = top(x)
        for y in range(16):
            if y < t:
                continue
            d = y - t
            px[ox + x, y] = 4 if d == 0 else (3 if d == 1 else ground(rnd))


def draw_tiles():
    belt = Image.open("art/levels/belt/tiles.png")
    pal = belt.getpalette()[:24]
    im = Image.new("P", (16 * len(TILES), 16), 0)
    im.putpalette(pal + [0] * (768 - len(pal)))
    px = im.load()
    rnd = random.Random(5)
    for n, ch in enumerate(TILES):
        ox = n * 16
        if ch == "#":
            surface_tile(px, ox, lambda x: -2, rnd)
        elif ch == "=":
            surface_tile(px, ox, lambda x: 1 if x in (5, 6, 12) else 0, rnd)
        elif ch == "/":
            surface_tile(px, ox, lambda x: 15 - x, rnd)
        elif ch == "\\":
            surface_tile(px, ox, lambda x: x, rnd)
        elif ch == "o":                     # a crater: a bowl with a lit far rim
            surface_tile(px, ox, lambda x: round(4 * math.sin(math.pi * (x - 2) / 11)) if 2 <= x <= 13 else 0, rnd)
            for x in (12, 13):
                px[ox + x, 1] = 6
        elif ch == "k":                     # a boulder sitting on the ground below it
            for y in range(16):
                for x in range(16):
                    dx, dy = (x - 8) / 6.5, (y - 11.5) / 4.5
                    if dx * dx + dy * dy <= 1:
                        px[ox + x, y] = 6 if dx + dy < -0.9 else (3 if dx + dy < 0.4 else 2)
        elif ch == "i":                     # amber crystals
            for base, h, w in ((4, 10, 3), (8, 6, 2), (11, 8, 2)):
                for y in range(16 - h, 16):
                    half = w * (y - (16 - h)) / h
                    for x in range(round(base - half), round(base + half) + 1):
                        px[ox + x, y] = 7 if x <= base else 4
        elif ch == "A":                     # a beacon: a mast with a light on top
            for y in range(4, 16):
                px[ox + 7, y] = 6
                px[ox + 8, y] = 5
            for x in range(5, 11):
                px[ox + x, 15] = 5
                px[ox + x, 14] = 6 if x < 8 else 5
            for x, y in ((7, 2), (8, 2), (7, 3), (8, 3)):
                px[ox + x, y] = 7
    im.save(OUT + "tiles.png")


def draw_map():
    rnd = random.Random(3)
    cols, start = 128, 12
    rows = [["."] * cols for _ in range(16)]
    h = start                               # the surface row
    for c in range(cols):
        left = cols - c
        step = 0
        if left <= abs(h - start) + 1:      # head back to the start height, so it loops
            step = (start > h) - (start < h)
        elif rnd.random() < 0.18:
            step = rnd.choice((-1, 1))
            if not 11 <= h + step <= 13:
                step = -step
        if step < 0:                        # rising: a slope up at the new height
            rows[h - 1][c] = "/"
            for r in range(h, 16):
                rows[r][c] = "#"
            h -= 1
            continue
        if step > 0:                        # falling: a slope down, the ground one lower after
            rows[h][c] = "\\"
            for r in range(h + 1, 16):
                rows[r][c] = "#"
            h += 1
            continue
        rows[h][c] = "o" if rnd.random() < 0.08 else "="
        for r in range(h + 1, 16):
            rows[r][c] = "#"
        if rows[h][c] == "=" and c not in (0, cols - 1):
            r = rnd.random()
            if r < 0.07:
                rows[h - 1][c] = "k"
            elif r < 0.12:
                rows[h - 1][c] = "i"
            elif r < 0.14:
                rows[h - 1][c] = "A"
    with open(OUT + "map.txt", "w", newline="\n") as f:
        f.write("; Wasteroids level 3, over a planet: open sky, the ground rolling along rows 11-13.\n")
        f.write("; Drawn by tools/planet.py. (map2bin.py: 16 rows, one character per 16x16 tile; it loops.)\n")
        f.write("tiles " + TILES + "\n")
        for row in rows:
            f.write("".join(row) + "\n")


# ---------------------------------------------------------------------------
# The back: 0 see-through (the sky), 1-2 stars, 3 far range, 4 its snow, 5 middle range,
# 6 its lit rims, 7 near hills.
BACK_PAL = [0x000, 0x546, 0xddf, 0x97a, 0xdce, 0x638, 0x95a, 0x314]
STARS, FAR, MID, NEAR, SOLID = 0, 8, 48, 80, 112     # each strip's first line
H = 120


def ridge(waves, hi, lo, sharp):
    """Each column's top line, looping round W: a sum of sines with whole numbers of waves across
    W, scaled to run from hi (the highest peak) to lo, and raised to a power so peaks come out
    sharp and valleys broad."""
    h = [sum(a * math.sin(2 * math.pi * k * x / W + p) for k, a, p in waves) for x in range(W)]
    top, bottom = max(h), min(h)
    return [round(lo - (lo - hi) * ((v - bottom) / (top - bottom)) ** sharp) for v in h]


def waves(rnd, ks, amp, fall):
    return [(k, amp / (k ** fall), rnd.uniform(0, 6.3)) for k in ks]


def draw_back():
    im = palette_image((W, H), [rgb(c) for c in BACK_PAL])
    px = im.load()
    rnd = random.Random(11)
    for _ in range(14):                     # a few faint stars
        px[rnd.randrange(W), rnd.randrange(1, 7)] = 1 if rnd.random() < 0.7 else 2
    far = ridge(waves(rnd, range(2, 48), 1, 0.9), 2, 36, 1.8)
    mid = ridge(waves(rnd, range(1, 30), 1, 1.0), 3, 28, 1.4)
    near = ridge(waves(rnd, range(1, 14), 1, 1.1), 6, 28, 1.2)
    for x in range(W):
        for y in range(far[x], 40):
            px[x, FAR + y] = 4 if (y - far[x] < 3 and far[x] < 12) else 3
        rise = mid[(x + 1) % W] < mid[x - 1]                  # facing the light (from the right)
        for y in range(32):
            px[x, MID + y] = 3 if y < mid[x] else (6 if (y - mid[x] < 2 and rise) else 5)
        for y in range(32):
            px[x, NEAR + y] = 5 if y < near[x] else 7
        for y in range(8):
            px[x, SOLID + y] = 7
    im.save(OUT + "back.png")


def main():
    draw_tiles()
    draw_map()
    draw_back()
    print(OUT + ": tiles.png, map.txt, back.png")


if __name__ == "__main__":
    main()
