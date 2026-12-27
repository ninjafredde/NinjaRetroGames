# Wasteroids (Amiga)

The C64 shooter [A Pain in the Asteroids](../../c64/pain-in-the-asteroids/), made again for the
Amiga 500: horizontal, with parallax. 68000 assembly (vasm). It boots from its own floppy and
takes the machine over. The plan and the steps are in [../PLAN.md](../PLAN.md); how it all
works, without needing to read 68000 assembly, is in [HOW_IT_WORKS.md](HOW_IT_WORKS.md).

![Wave 5: rocks coming in, the Dilettante behind](docs/wave.png)

## Now: step 7, levels
The game has three levels, each a file on the disk that loads while the captain's memo types
out: waves 1-2 in open space, 3-4 in the asteroid belt, and from wave 5 the big ones, low over a
planet. Clear wave 8 and the game ends where every Waste of Space story does: the crew at the
coffee machine, their words typing out under the picture, then the title. Each level brings its
own tiles, map, back picture, colours, sky and **bands**: the back
is shown in 32 bands of 8 lines, each at its own speed. Open space has no terrain, only rocks in
front of stars in bands from 1/16 to 8/16 of the front's speed. The planet has rolling ground
in front, and behind it a dusk sky and three mountain ranges at 2/16, 4/16 and 6/16.

![Open space: stars at eight speeds](docs/space.png) ![Over the planet: three ranges behind the ground](docs/planet.png)

![The ending: the crew at the coffee machine](docs/ending.png)

Every frame fits in a fiftieth of a second, the busiest planet waves included: the game's
logic takes about 30% of a frame, the drawing the rest of what's used, and the worst frame
(every rock slot full, the ship exploding) tops out just under 100%. How it got there is in
[HOW_IT_WORKS.md](HOW_IT_WORKS.md#the-time-budget).

## Step 6, the game around it
The game opens on the title picture with the theme playing; fire starts a game. The mothership
*Dilettante* flies in and launches Sparrow One from the tube under its nose, then falls back
behind. When a wave is cleared it comes back ahead, the ship lines up behind it and flies into
the bay in its stern, and it carries the ship off to the next wave. Aboard, the captain's memo
types out (fire shows it all, fire again goes on): a briefing before wave 1, a word after each
wave. Three ships: the counter
shows the ships left, then the hits left in the wave. With the last one gone, GAME OVER, then
the title again.

![Sparrow One flying into the Dilettante's bay, and launching from its nose](docs/dock.png) ![](docs/launch.png)

Sparrow One flies over a two-layer parallax asteroid belt: 16x16 tiles in front, a painted
picture behind at a quarter of the speed (dual playfield), the copper sky behind both.
The ship is made of hardware sprites (two attached pairs: 32x16 in 15 colours), the shots
are three more sprites. Rocks drift through the belt, drawn by the blitter into a double
buffered screen: shoot a big one and it splits in two small ones, shoot a small one and it
explodes. The rocks come in waves (`art/waves.txt`); WAVE and its number show before each, and
the counter shows the hits left in it (a big rock takes 3: itself and its two halves). Touch
the terrain (pixel exact) or a rock and the ship explodes; the next one comes a second later,
flashing, and rocks can't hurt it until it stops. Sound effects and the music on Paula's four
channels. No score yet.

Joystick in port 2:
- left / right: turn that way and thrust; with nothing held it coasts to a stop. Facing right
  the ship glides to the left third of the screen, facing left to the right third.
- up / down: climb and dive
- fire: shoot (up to 3 shots at once)

In WinUAE the joystick is W A S D, fire = left Alt (laptops often have no right Ctrl; F12 -> Game ports for a real pad or the cursor keys).

- `build.bat` converts the art, builds `build/wasteroids.adf` and starts it in WinUAE
- `build.bat norun` builds only
- test builds: `set DEFS=` one or more of these, then `build.bat` (`set DEFS=` to go back):
  - `-DTEST_ROCKS` rocks held on the ship's line of fire
  - `-DAUTOPLAY` the game holds right and fire by itself
  - `-DSHOW_LATE` the counter shows frames the game missed in the last 128 instead of hits
    (WinUAE's FPS is the emulated screen's, always 50: this is the game's own)
  - `-DSHOW_LOAD` the counter shows, for the busiest of the last 128 frames, how much of the
    frame its work took (99 = all of it), and the ships counter how much the logic took. With
    `-DLOAD_AT=n` the ships counter measures up to marker n instead: 1-10 follow the main
    loop's calls (`PROBE` in `main.s`), 11 after the backgrounds go back, 12 after the new columns
  - `-DDEBUG_TRAPS` a crash stops the game and draws what and where as stripes
  - `-DNO_SOUND` silent, everything else the same (to measure what sound costs)
  - `-DNO_MUSIC` the sound effects without the tune
  - `-DNO_TITLE` straight into the game (AUTOPLAY builds skip the title too, unless
    `-DTITLE_AUTO`: it leaves by itself after 3 seconds)
  - `-DONE_LIFE` game over at the first crash
  - `-DSTART_WAVE=n` the game starts at wave n (its level loads at its memo), e.g. `-DSTART_WAVE=3`
  - `-DTEST_END` the ending shows first, before the game
  - `-DWIN_AT=n` the ending comes after wave n instead of 8 (`-DAUTOPLAY -DWIN_AT=1` plays to it)
  - `-DSLOW_DOCK` the ship slides in and out of the Dilettante 16 times slower, to watch it
  - `-DLOAD_STATS` the first memo's heading shows the loads so far: frames waiting for the motor,
    track reads, frames in all
- `src/boot.s` the bootblock: loads the game into chip memory and jumps to it
- `src/main.s` the game; the top explains how the scrolling works
- `a500.uae` the WinUAE machine: A500, 68000, OCS, PAL, 512 KB chip + 512 KB slow RAM, cycle exact (timing as a real A500)

## Editing the levels
Each level is a source file, `src/levels/<level>.s`, and a folder of art, `art/levels/<level>/`.
build.bat converts the art, assembles each level file on its own (a header, then the data:
`src/level.i` says what's in it) and puts it on the disk. Which waves each level lasts is the
`levels` table in `src/main.s`. Now: `space` (waves 1-2) and `belt` (wave 3 on).
- The back's bands: each level's `.s` file has a table of 32 (speed in sixteenths of the front's,
  where along the picture it starts, which line of the picture it shows). `PLAIN_BANDS 4` is the
  whole picture at a quarter of the speed, like the belt.
- `art/levels/space/stars.png`: open space's back, a 640x64 strip of stars in eight 8-line rows,
  far to near; `tools/stars.py` draws it (run it only to draw it again).
- `art/levels/belt/tiles.png`: the tiles, 16x16 each, side by side. An **indexed** PNG of 8
  colours (Photoshop: Image -> Mode -> Indexed Color). Colour 0 is see-through: the sky shows
  there. The palette in the PNG is the game's palette (rounded to the Amiga's 16 steps per gun).
  The rocks and the Dilettante are drawn in these same colours, so keep them in a new level's.
  `../tools/png2tiles.py` turns it into bitplanes.
- `art/levels/<level>/map.txt`: 16 rows of characters, one per tile; the `tiles` line says which
  character is which tile, in the PNG's order. 64 to 2047 columns; the level loops. Keep rows
  8-9 clear: the Dilettante flies there. `tools/map2bin.py` reads it. Open space's is all empty.
- `art/levels/belt/back.png`: the back picture, 640x256, an indexed PNG of 8 colours; colour 0 is
  see-through (the sky). It loops sideways, so its right edge should join its left.
  Any width that's a multiple of 16 works. `../tools/png2bitmap.py` turns it into bitplanes.
  Open space borrows it for now.
- The sky (32 colours, one per band, top to bottom) is in the level's `.s` file.
- `art/title.iff`: the title picture, an IFF ILBM of 320x256 in 32 colours (5 planes), as
  Deluxe Paint or NinjaGameStudio's Amiga pictures save it. `../tools/iff2bitmap.py` unpacks it.
  It also comes from NinjaGameStudio (my own studio, on my network): its Platform pictures
  page makes the picture, the game's title slot picks it, and `python tools\ninja_sync.py`
  (`--dry`: only say what it would do) brings it here. `ninja.json` names the game and the
  studio; `ninja.lock.json` records what the sync put there, and it only ever overwrites those.
- `art/music/theme.mod`: the tune, a ProTracker MOD. It comes from the game's `theme` slot in
  NinjaGameStudio (a song from the music studio, `machine: amiga`) through the same sync.
  Other `.mod` files in `art/music/` play with `set MUSIC=name` before `build.bat`.
- `art/ship.png`: Sparrow One facing right, 32x16, an indexed PNG of 16 colours (0 see-through).
  The build makes the left-facing copy and a collision mask. Keep it 32 wide: one attached
  sprite pair per 16 pixels, and the collision code reads one long per line. Its colours 9-11
  and 13-15 are also the shots' colours (sprites 4-6 share them), so keep 11 and 15 bright.
  `../tools/png2sprite.py` turns it into sprite lists.
  Now drawn by NinjaGameStudio from the Waste of Space Library (John's Sparrow Sleek; see
  HOW_IT_WORKS.md, "First art from the studio"); the hand-drawn placeholder is in git history.
- `art/cutscenes/*.iff`: 320x256, 32-colour cutscene pictures from the studio (John in the
  cockpit and the hangar, the Dilettante). Not used by the game yet.
- `art/memos.txt`: the captain's memos, one per wave, a heading and up to 4 lines of 38
  characters (capitals, digits, `. , ! ? ' - :`), and the ending's words (`@ end`: a heading and
  up to 10 lines). `tools/memos2bin.py` checks and converts them with `art/font.txt`, an 8x8 font
  (the Game Boy game's).
- `art/memo.iff`: the memo's picture, a 320x256 32-colour IFF of which lines 40-231 show (the
  text panel takes the bottom 64). For now the Dilettante cutscene picture, until there's one of
  Captain Josef on the bridge.
- `art/ending.iff`: the ending's picture, a 320x256 32-colour IFF of which lines 64-191 show (the
  top half of the screen; the words take the bottom half). John, Jimmie and Josef with their
  coffee, a still from NinjaStudio's Stills, put on 32 colours by `../tools/img2amiga.py --mode
  cluster --dither fs`.
- `art/dilettante.png`: the Dilettante side on, facing right, 160x40 in the **tiles' palette**
  (it's a bob in the front playfield, like the rocks). A placeholder drawn by
  `tools/dilettante.py` until the studio draws it. The bay in its stern and the tube under its
  nose are at fixed places in the picture: `DIL_BAY_*` and `DIL_TUBE_*` in `src/main.s`.
- `art/waves.txt`: the waves, a line each: big rocks in it, how many about at once (1-4), how
  fast they may drift. After the last line, it repeats. `tools/waves2bin.py` reads it.
- `art/rock_big.png` (32x32), `art/rock_small.png` (16x16), `art/boom.png` (4 frames of 16x16
  side by side): the rocks and the explosion, indexed PNGs in the **tiles' palette** (they are
  drawn into the same playfield), colour 0 see-through. `../tools/png2bob.py` turns them into
  bobs (picture + mask).
- `art/sounds/*.wav`: the sound effects (shot, split, boom, crash, squelch). Any WAV works
  (mono or stereo, any rate); `../tools/wav2sample.py` makes each a Paula sample at the rate
  build.bat gives it. These ones are made by `tools/sfx.py` (run it only to make them again).
  Volumes and channels are in `sfx_table` in `src/main.s`.
- `art/music/*.mod`: the music, a ProTracker MOD (4 channels), played by `src/modplay.s`
  (effects 0-6, 9, A-F and E1/E2/EA/EB/EC; not finetune, tremolo or the other E effects yet).
  `set MUSIC=name` before build.bat plays `name.mod` (default `test`, made by
  `tools/testtune.py`). Keep the melody and bass on channels 1 and 2: sound effects borrow 3
  and 4.
- All of them are converted on every build (into `src/gen/`, not in git).

The art now is placeholders made by a script.

## How the disk works
`../tools/mkadf.py` builds the 880 KB disk image:

| Blocks | What |
|---|---|
| 0-1 | the bootblock: `DOS`, a checksum, and the code Kickstart runs at power-on |
| 2-... | the game, read straight off the disk by the bootblock (no file) |
| 880-881 | an empty AmigaDOS volume called WASTEROIDS (root block + bitmap) |
| 882-... | data the game loads itself later with `src/trackload.s`: the title, the memo's picture, the levels |

The game's last long (`dc.l BSS_SIZE`) says how much cleared memory it wants straight after
itself (248 KB: two screens, the backgrounds saved under the rocks, and the level); the bootblock allocates
it with the game, so the disk doesn't carry zeros.

The data files are listed once in build.bat (`DATA`): `mkadf.py --layout` writes where they will
be (`src/gen/disk.i`, block numbers for the assembler) before the game is built, and the same
list makes the disk after. The target is a bare 512 KB A500: whatever isn't needed all the time
stays on the disk until it is.

The game must be position independent (it runs wherever the memory happens to be):
every address is taken relative to the program counter, `lea label(pc),a0`.
`vasm -pic` stops the build if something isn't.

If the bootblock can't start the game the screen goes one colour: red, not enough chip memory;
orange, the disk couldn't be read.

## Kickstart
With no Kickstart, WinUAE uses its built-in free AROS ROM, plus 2 MB fast RAM because AROS
hangs booting a floppy without it. The game only uses chip RAM. AROS sometimes takes half a
minute to boot the floppy, or doesn't (grey screen): wait, or start WinUAE again. To use a real Kickstart
(from your own Amiga, or from Amiga Forever):

    set KICKSTART=C:\roms\kick13.rom
    build.bat

That runs a strict A500 without the fast RAM.

## Real hardware
- THEA500 Mini: copy `build/wasteroids.adf` to a FAT32 USB stick and load it from the stick.
- A real Amiga 500: write the `.adf` to a floppy, or put it on a Gotek's USB stick.

Tools (in `../tools/`, not in git; see the main README): vasm 2.0f + vlink 0.18a, WinUAE 6.1.0, Python 3.
