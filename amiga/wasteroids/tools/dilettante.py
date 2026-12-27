"""dilettante.py: a placeholder Dilettante, the mothership, side on and facing right, drawn by script.

160x40 in the front playfield's colours (the tiles' palette: the blitter cuts it into the same
bitplanes), colour 0 see-through. Sparrow One docks into the bay in its stern and launches from
the tube under its nose; main.s's DIL_BAY_* and DIL_TUBE_* say where those are, so keep them in
step if the picture changes. Until the studio draws the real one (the Library's Dilettante, side
on), this stands in for it.

    python tools/dilettante.py            -> art/dilettante.png
"""
from pathlib import Path

from PIL import Image, ImageDraw

W, H = 160, 40
# the tiles' palette (art/levels/belt/tiles.png): 1 dark purple, 2 dusk, 3 grey-violet, 4 tan,
# 5 dark steel, 6 light steel, 7 amber
PAL = [0x00, 0x00, 0x00, 0x22, 0x11, 0x22, 0x44, 0x33, 0x44, 0x66, 0x55, 0x66,
       0xaa, 0x88, 0x77, 0x33, 0x44, 0x55, 0x88, 0x99, 0xaa, 0xff, 0xaa, 0x22]


def main():
    im = Image.new("P", (W, H), 0)
    im.putpalette(PAL + [0] * (768 - len(PAL)))
    d = ImageDraw.Draw(im)
    # the hull: a long wedge, deck sloping down to the nose
    hull = [(10, 14), (118, 14), (159, 24), (150, 31), (14, 33), (6, 28), (6, 17)]
    d.polygon(hull, fill=6)
    d.polygon([(6, 24), (154, 27), (150, 31), (14, 33), (6, 28)], fill=5)   # the keel in shadow
    d.line([(10, 14), (118, 14), (159, 24)], fill=3)                         # the deck's edge
    # camouflage panels along the side
    for x0, w in ((22, 14), (44, 22), (74, 10), (92, 18), (116, 12)):
        d.rectangle([x0, 18, x0 + w, 22], fill=4)
        d.line([(x0, 23), (x0 + w, 23)], fill=1)
    for x in range(20, 140, 12):                                             # hull seams
        d.line([(x, 15), (x, 24)], fill=3)
    # the bridge: a block on the deck aft, a dish and a mast
    d.rectangle([26, 6, 50, 13], fill=6)
    d.rectangle([28, 8, 48, 9], fill=1)                                      # windows
    d.point([(30, 8), (34, 8), (38, 8), (42, 8), (46, 8)], fill=7)
    d.rectangle([32, 3, 42, 5], fill=3)
    d.line([(37, 0), (37, 3)], fill=3)
    d.ellipse([52, 8, 58, 13], fill=3)
    # the stern: the docking bay (dark, lit at its rim) and the engines' glow
    d.rectangle([6, 17, 22, 26], fill=1)
    d.line([(6, 16), (22, 16)], fill=7)
    d.line([(6, 27), (22, 27)], fill=7)
    for y in (18, 21, 24):
        d.line([(0, y), (5, y)], fill=7)
        d.point((0, y + 1), fill=7)
    # the launch tube under the nose
    d.rectangle([128, 25, 150, 29], fill=1)
    d.point([(131, 27), (137, 27), (143, 27)], fill=7)
    out = Path(__file__).resolve().parent.parent / "art" / "dilettante.png"
    im.save(out)
    print(f"{out}: {W}x{H}")


if __name__ == "__main__":
    main()
