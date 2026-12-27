"""mkadf.py: build a bootable Amiga floppy image (.adf) for a trackloaded game.

An .adf is the floppy's 901,120 bytes in order: 80 cylinders x 2 sides x 11 sectors x 512 bytes
(1760 blocks). Our disks hold:

    blocks 0-1        the bootblock: 'DOS', a checksum, and 68000 code that Kickstart runs
                      at power-on. Ours loads the game and jumps to it.
    blocks 2-...      the game, as one piece, padded to whole blocks. No file: the bootblock
                      reads it straight off the disk.
    block 880         the root block of an empty AmigaDOS (OFS) volume, and
    block 881         its bitmap, with the game's blocks marked as used.
    blocks 882-...    data files the game loads itself, later, with its own trackloader
                      (--data NAME=file, in order, each from a whole block).

The empty volume is there because a disk that says 'DOS' is expected to have one: AROS hangs
on a disk without it, and Workbench calls it unreadable. Its name is the disk's name.

The bootblock's last long is set to the game's length (in bytes, rounded up to 512),
so the boot code knows how much to read. The game's own last long says how much cleared
memory it needs straight after itself (screens and other buffers that would only be zeros on
the disk); that goes in the long before, so the boot code can ask for both at once. Bootblock checksum: add up all 256 longs with the
carry wrapped round into bit 0, store the sum inverted (NOT) at offset 4. Root and bitmap
block checksums: add up the longs (plain 32-bit wrap) and store minus the sum.

    python mkadf.py boot.bin game.bin -o disk.adf [--name WASTEROIDS] [--data TITLE=title.bin ...]
    python mkadf.py --layout disk.i --data TITLE=title.bin ...

--layout writes only where the data files go, for the assembler, before the game is built:
DISK_<NAME>_BLOCK (first block), DISK_<NAME>_BLOCKS, DISK_<NAME>_SIZE (bytes). The same --data
list in the same order gives the same places when the disk is made.
"""
import argparse
import datetime
import struct
import sys

DISK_SIZE = 80 * 2 * 11 * 512   # 901,120 bytes
BLOCKS = DISK_SIZE // 512        # 1760
BOOT_SIZE = 1024
SECTOR = 512
ROOT = 880                       # the middle of the disk, where AmigaDOS keeps it
BITMAP = 881
DATA = BITMAP + 1                # data files from here


def boot_checksum(block: bytes) -> int:
    """The bootblock checksum: sum of longs with end-around carry, inverted."""
    total = 0
    for (value,) in struct.iter_unpack(">I", block):
        total += value
        if total > 0xFFFFFFFF:          # carry out of bit 31 goes back into bit 0
            total = (total & 0xFFFFFFFF) + 1
    return ~total & 0xFFFFFFFF


def block_checksum(block: bytearray, offset: int) -> None:
    """Root/bitmap checksum: the longs must add up to 0 (32-bit wrap)."""
    struct.pack_into(">I", block, offset, 0)
    total = sum(v for (v,) in struct.iter_unpack(">I", block)) & 0xFFFFFFFF
    struct.pack_into(">I", block, offset, -total & 0xFFFFFFFF)


def amiga_date(when: datetime.datetime):
    """AmigaDOS date: days since 1 Jan 1978, minutes since midnight, ticks (1/50 s)."""
    days = (when.date() - datetime.date(1978, 1, 1)).days
    return days, when.hour * 60 + when.minute, when.second * 50


def root_block(name: str, when: datetime.datetime) -> bytearray:
    b = bytearray(SECTOR)
    struct.pack_into(">I", b, 0, 2)              # type: T_HEADER
    struct.pack_into(">I", b, 12, 72)            # hash table size (empty: no files)
    struct.pack_into(">i", b, 312, -1)           # bitmap valid
    struct.pack_into(">I", b, 316, BITMAP)       # where the bitmap is
    date = amiga_date(when)
    for offset in (420, 472, 484):               # last changed, volume changed, created
        struct.pack_into(">III", b, offset, *date)
    raw = name.encode("ascii")[:30]
    b[432] = len(raw)                            # BCPL string: length, then the letters
    b[433:433 + len(raw)] = raw
    struct.pack_into(">I", b, 508, 1)            # secondary type: ST_ROOT
    block_checksum(b, 20)
    return b


def bitmap_block(used: set) -> bytearray:
    """One bit per block from block 2 on, 1 = free."""
    b = bytearray(SECTOR)
    for block in range(2, BLOCKS):
        if block not in used:
            bit = block - 2
            offset = 4 + bit // 32 * 4
            value = struct.unpack_from(">I", b, offset)[0] | (1 << (bit % 32))
            struct.pack_into(">I", b, offset, value)
    block_checksum(b, 0)
    return b


def layout(data):
    """[(name, bytes)] -> [(name, first block, blocks, size)], one after the other from DATA."""
    out, block = [], DATA
    for name, blob in data:
        n = max(1, (len(blob) + SECTOR - 1) // SECTOR)
        out.append((name, block, n, len(blob)))
        block += n
    if block > BLOCKS:
        sys.exit(f"the data files need blocks {DATA}-{block - 1}: the disk ends at {BLOCKS - 1}")
    return out


def read_data(args):
    data = []
    for item in args or []:
        name, sep, path = item.partition("=")
        if not sep or not name.isidentifier():
            sys.exit(f"--data {item}: NAME=file wanted")
        data.append((name.upper(), open(path, "rb").read()))
    return data


def make_adf(boot: bytes, game: bytes, name: str = "WASTEROIDS", data=()) -> bytes:
    if len(boot) > BOOT_SIZE:
        sys.exit(f"bootblock is {len(boot)} bytes, the most is {BOOT_SIZE}")
    if boot[:3] != b"DOS":
        sys.exit("bootblock must start with dc.b 'DOS',0")
    game_len = (len(game) + SECTOR - 1) // SECTOR * SECTOR
    game_blocks = range(2, 2 + game_len // SECTOR)
    if ROOT in game_blocks:
        sys.exit(f"game is {len(game):,} bytes: it would run into the root block at "
                 f"{ROOT * SECTOR:,}. Time for a loader that skips blocks {ROOT}-{BITMAP}.")

    bss = struct.unpack(">I", game[-4:])[0]
    if bss > 512 * 1024:
        sys.exit(f"the game's last long asks for {bss:,} bytes after itself: does it end with dc.l BSS_SIZE?")

    block = bytearray(boot.ljust(BOOT_SIZE, b"\0"))
    struct.pack_into(">I", block, BOOT_SIZE - 4, game_len)   # last long: how much to load
    struct.pack_into(">I", block, BOOT_SIZE - 8, bss)        # the long before: cleared memory after it
    struct.pack_into(">I", block, 4, 0)                       # checksum is summed as 0
    struct.pack_into(">I", block, 4, boot_checksum(block))

    disk = bytearray(DISK_SIZE)
    disk[:BOOT_SIZE] = block
    disk[BOOT_SIZE:BOOT_SIZE + len(game)] = game
    when = datetime.datetime.now()
    disk[ROOT * SECTOR:(ROOT + 1) * SECTOR] = root_block(name, when)
    used = set(game_blocks) | {ROOT, BITMAP}
    for (fname, first, n, size), (_, blob) in zip(layout(data), data):
        disk[first * SECTOR:first * SECTOR + size] = blob
        used |= set(range(first, first + n))
    disk[BITMAP * SECTOR:(BITMAP + 1) * SECTOR] = bitmap_block(used)
    return bytes(disk)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("boot", nargs="?", help="assembled bootblock (raw binary, at most 1024 bytes)")
    ap.add_argument("game", nargs="?", help="assembled game (raw binary, position independent)")
    ap.add_argument("-o", "--out", help="the .adf to write")
    ap.add_argument("--name", default="WASTEROIDS", help="the disk's name (default WASTEROIDS)")
    ap.add_argument("--data", action="append", metavar="NAME=FILE", help="a data file for the game's loader")
    ap.add_argument("--layout", metavar="FILE.i", help="only write where the data files go")
    a = ap.parse_args()
    data = read_data(a.data)

    if a.layout:
        with open(a.layout, "w") as f:
            f.write("; mkadf.py --layout: where the data files are on the disk\n")
            for name, first, n, size in layout(data):
                f.write(f"DISK_{name}_BLOCK = {first}\nDISK_{name}_BLOCKS = {n}\nDISK_{name}_SIZE = {size}\n")
        return
    if not (a.boot and a.game and a.out):
        ap.error("boot, game and -o are needed to make a disk")
    boot = open(a.boot, "rb").read()
    game = open(a.game, "rb").read()
    disk = make_adf(boot, game, a.name, data)
    open(a.out, "wb").write(disk)
    used = BOOT_SIZE + len(game) + sum(n * SECTOR for _, _, n, _ in layout(data))
    bss = struct.unpack(">I", game[-4:])[0]
    files = f", {len(data)} data files" if data else ""
    print(f"{a.out}: game {len(game):,} bytes + {bss:,} cleared{files}, disk {used * 100 / DISK_SIZE:.1f}% used")


if __name__ == "__main__":
    main()
