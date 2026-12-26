# Wasteroids (Amiga)

The C64 shooter [A Pain in the Asteroids](../../c64/pain-in-the-asteroids/), made again for the
Amiga 500: horizontal, with parallax. 68000 assembly (vasm). It boots from its own floppy and
takes the machine over. The plan and the steps are in [../PLAN.md](../PLAN.md).

## Now: step 2, parallax
An asteroid belt of 16x16 tiles scrolls sideways a pixel at a time, 50 frames a second. Behind
it a painted picture (stars, distant rocks and a ridge, the Dilettante far off) scrolls at a
quarter of the speed, and behind both the copper sky shows through. That's dual playfield: the
Amiga's 6 bitplanes as two separate 3-plane pictures, each with its own scroll (see the top of
`src/main.s`). Joystick in port 2: right speeds up, left slows down and on into reverse
(up to 6 pixels a frame either way), fire brakes. In WinUAE the joystick is the cursor keys,
fire = right Ctrl (F12 -> Game ports for a real pad).

- `build.bat` converts the art, builds `build/wasteroids.adf` and starts it in WinUAE
- `build.bat norun` builds only
- `src/boot.s` the bootblock: loads the game into chip memory and jumps to it
- `src/main.s` the game; the top explains how the scrolling works
- `a500.uae` the WinUAE machine: A500, 68000, OCS, PAL, 512 KB chip + 512 KB slow RAM

## Editing the level
- `art/tiles.png`: the tiles, 16x16 each, side by side. An **indexed** PNG of 8 colours
  (Photoshop: Image -> Mode -> Indexed Color). Colour 0 is see-through: the sky shows there.
  The palette in the PNG is the game's palette (rounded to the Amiga's 16 steps per gun).
  `../tools/png2tiles.py` turns it into bitplanes.
- `art/map.txt`: 16 rows of characters, one per tile; the `tiles` line says which character is
  which tile, in the PNG's order. Any width; the level loops. `tools/map2bin.py` reads it.
- `art/back.png`: the back picture, 640x256, an indexed PNG of 8 colours; colour 0 is
  see-through (the sky). It loops sideways, so its right edge should join its left.
  Any width that's a multiple of 16 works. `../tools/png2bitmap.py` turns it into bitplanes.
- All three are converted on every build (into `src/gen/`, not in git).

The art now is placeholders made by a script.

## How the disk works
`../tools/mkadf.py` builds the 880 KB disk image:

| Blocks | What |
|---|---|
| 0-1 | the bootblock: `DOS`, a checksum, and the code Kickstart runs at power-on |
| 2-... | the game, read straight off the disk by the bootblock (no file) |
| 880-881 | an empty AmigaDOS volume called WASTEROIDS (root block + bitmap) |

The game's last long (`dc.l BSS_SIZE`) says how much cleared memory it wants straight after
itself (the 66 KB screen); the bootblock allocates it with the game, so the disk doesn't carry
zeros.

The game must be position independent (it runs wherever the memory happens to be):
every address is taken relative to the program counter, `lea label(pc),a0`.
`vasm -pic` stops the build if something isn't.

## Kickstart
With no Kickstart, WinUAE uses its built-in free AROS ROM, plus 2 MB fast RAM because AROS
hangs booting a floppy without it. The game only uses chip RAM. To use a real Kickstart
(from your own Amiga, or from Amiga Forever):

    set KICKSTART=C:\roms\kick13.rom
    build.bat

That runs a strict A500 without the fast RAM.

## Real hardware
- THEA500 Mini: copy `build/wasteroids.adf` to a FAT32 USB stick and load it from the stick.
- A real Amiga 500: write the `.adf` to a floppy, or put it on a Gotek's USB stick.

Tools (in `../tools/`, not in git; see the main README): vasm 2.0f + vlink 0.18a, WinUAE 6.1.0, Python 3.
