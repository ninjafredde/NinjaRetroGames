"""map2bin.py: a level's map.txt (art/levels/<level>/map.txt) -> the map the game reads.

map.txt: lines starting with ';' are comments. The line `tiles <chars>` names the tiles of
tiles.png in order: the first character is tile 0, the next tile 1 and so on. Then 16 rows,
all the same length, one character per tile. The level loops: the right edge joins the left.

Output:
    <out>.bin   one byte per tile, column by column (16 bytes a column, top row first), because
                the game draws a whole column at a time as the screen scrolls.
    <out>.i     MAP_W = the number of columns, for the assembler.

    python map2bin.py art/levels/belt/map.txt -o src/gen/belt_map
"""
import argparse
import sys

ROWS = 16


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("map")
    ap.add_argument("-o", "--out", required=True, help="output path without extension")
    a = ap.parse_args()

    legend, rows = None, []
    for n, line in enumerate(open(a.map, encoding="utf-8"), 1):
        line = line.rstrip("\r\n")
        if not line or line.startswith(";"):
            continue
        if line.startswith("tiles "):
            legend = line[6:]
            continue
        rows.append((n, line))
    if legend is None:
        sys.exit(f"{a.map}: no 'tiles' line")
    if len(rows) != ROWS:
        sys.exit(f"{a.map}: {len(rows)} rows, needs {ROWS}")
    width = len(rows[0][1])
    for n, row in rows:
        if len(row) != width:
            sys.exit(f"{a.map} line {n}: {len(row)} characters, the first row has {width}")
        for col, ch in enumerate(row):
            if ch not in legend:
                sys.exit(f"{a.map} line {n} column {col + 1}: '{ch}' is not on the tiles line")

    data = bytes(legend.index(rows[r][1][c]) for c in range(width) for r in range(ROWS))
    open(a.out + ".bin", "wb").write(data)
    open(a.out + ".i", "w").write(f"MAP_W = {width}\n")
    print(f"{a.map}: {width} columns ({width * 16} pixels)")


if __name__ == "__main__":
    main()
