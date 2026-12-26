"""waves2bin.py: art/waves.txt -> waves.bin (3 words per wave: rocks, at_once, speed) + waves.i.

    python tools/waves2bin.py art/waves.txt -o src/gen/waves
"""
import argparse
import struct
import sys


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("txt")
    ap.add_argument("-o", "--out", required=True, help="output path without extension")
    a = ap.parse_args()

    waves = []
    for n, line in enumerate(open(a.txt, encoding="utf-8"), 1):
        line = line.split(";")[0].strip()
        if not line:
            continue
        try:
            rocks, at_once, speed = (int(v) for v in line.split())
        except ValueError:
            sys.exit(f"{a.txt}:{n}: want three numbers: rocks at_once speed")
        if not 1 <= rocks <= 33:
            sys.exit(f"{a.txt}:{n}: rocks {rocks}: 1-33 (the counter shows up to 99 hits)")
        if not 1 <= at_once <= 4:
            sys.exit(f"{a.txt}:{n}: at_once {at_once}: 1-4")
        if not 0 <= speed <= 24:
            sys.exit(f"{a.txt}:{n}: speed {speed}: 0-24")
        waves.append((rocks, at_once, speed))
    if not waves:
        sys.exit(f"{a.txt}: no waves")
    words = [v for w in waves for v in w]
    open(a.out + ".bin", "wb").write(struct.pack(f">{len(words)}H", *words))
    open(a.out + ".i", "w").write(f"WAVES = {len(waves)}\n")
    print(f"{a.txt}: {len(waves)} waves, {sum(w[0] for w in waves)} rocks")


if __name__ == "__main__":
    main()
