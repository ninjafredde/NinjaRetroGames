# Amiga game plan: Wasteroids

**Wasteroids** (the site's name for A Pain in the Asteroids) made again for the Amiga: the same
game, horizontal and with parallax. Sparrow One launches from the mothership *Dilettante*,
clears the rocks (big ones split in two), and docks again, while the captain barks orders over
the radio. Code in `wasteroids/`.

## Target

- **Amiga 500, OCS, PAL 50 Hz, a bare 512 KB** (decided 27 Dec: no trapdoor RAM needed, ever.
  The point is to learn to fit it all: what doesn't fit is loaded from the disk, or simplified).
- Boots from its own disk (trackloader, no AmigaDOS) and takes over the hardware.
  Kickstart barely matters: it boots on the free AROS ROM that WinUAE ships with.
  **Found in step 0:** AROS on a 68000 hangs (grey screen) with *any* floppy inserted unless the
  machine has some fast RAM, so the AROS setup in `a500.uae` gets 2 MB fast RAM. The game never
  uses it; with a real Kickstart, build.bat drops it again.
- One `.adf` floppy image. Joystick in port 2.

## Test machines

| Where | Kickstart | When |
|---|---|---|
| WinUAE | built-in AROS | every build, from step 0 |
| WinUAE | real 1.3 (when the disks / a ROM dump turn up, or Amiga Forever) | before each release |
| THEA500 Mini | its own built-in Kickstart | `.adf` on a USB stick, from step 0 |
| Real A500 (broken) | 1.3 ROM | someday: repair it, Gotek or a written floppy |
| ninjafredde.com play page | the emulator's AROS fallback, if it has one | step 7: check which Amiga core EmulatorJS uses |

## Toolchain (Windows, not in git, like c64/tools)

- `amiga/tools/vasm/`: vasm 2.0f (m68k, Motorola syntax) + vlink 0.18a. The C64 games used plain assembly too, so this matches.
- `amiga/tools/winuae/`: WinUAE 6.1.0, portable (an empty `winuae.ini` beside the exe keeps its settings there, out of the registry).
- Python 3 + pillow + numpy, already used by `img2amiga.py`.
- Our own small tools, written for reading:
  - `mkadf.py` (have it): builds the 880 KB `.adf`: bootblock with its checksum, the game from block 2,
    and an empty AmigaDOS volume (root + bitmap at 880-881) so AROS and Workbench accept the disk.
  - `img2amiga.py` (have it): title pictures (32 colours or HAM), and tiles/sprites with a fixed palette.
  - `png2tiles.py` (have it): indexed PNG -> bitplane tiles (line-interleaved) + palette words.
  - `png2bitmap.py` (have it): indexed PNG picture -> interleaved bitmap, optionally looping (`--repeat`).
  - `png2sprite.py` (have it): indexed PNG -> hardware sprite lists, plain or attached, optionally mirrored.
  - `wav2pcm.py`: WAV to 8-bit signed samples for Paula.

## How the screen works (the Amiga bits worth learning)

- **Dual playfield**: two 3-bitplane layers, 7 colours + transparent each. Back layer = stars and the
  Dilettante's hull far away, front layer = the level. Each scrolls at its own speed (BPLCON1 fine
  scroll + bitplane pointers), and that's the parallax.
- **Copper**: changes colours on given lines for the space/nebula gradient behind everything, and
  splits off the HUD at the bottom.
- **Hardware sprites**: Sparrow One and the bullets (8 sprites, 3 colours each, or 15 in attached pairs).
- **Blitter**: enemies and rocks as bobs, cut out with a mask and drawn onto the front layer;
  the background is restored after each frame.
- **Paula**: 4 channels of 8-bit samples. Music on 2-3, sound effects on the rest.

## Steps (prove each one before the next)

0. **Boot.** `mkadf.py` + a bootblock that loads a tiny program, kills the OS, shows a copper
   gradient and waits for fire. Runs in WinUAE (AROS) **and** on the A500 Mini from USB.
   *This proves the whole toolchain.*
   **Done 2026-12-26 in WinUAE (AROS):** copper sky, 3 bouncing bars, 50 fps, 4 KB.
   Still to try: fire, the A500 Mini, a real Kickstart 1.3.
1. **Scroll.** One playfield scrolling sideways at a steady 50 fps, tiles from a PNG + a text map.
   **Done 2026-12-26:** 3 planes, 16x16 tiles (`art/tiles.png` via `png2tiles.py`), 128-column
   looping map (`art/map.txt`), a ring of 22 columns held twice, interleaved screen, BPLCON1 +
   pointers from the copper; joystick speed both ways up to 6 px/frame. Columns were drawn by
   the CPU; since step 4d the blitter copies them, a tile (16 lines x 3 planes) per blit. Note: DDFSTRT $30 costs
   sprite 7's DMA, so step 3 has 7 sprites.
2. **Parallax.** Dual playfield: back layer at 1/4 speed, copper gradient behind both.
   **Done 2026-12-26:** 6 planes, DBLPF; front = step 1's tiles (odd planes), back = `art/back.png`
   640x256 looping picture (even planes, `png2bitmap.py --repeat 352`, never drawn, only pointed at).
   49.9 fps. The 95 KB picture sits last in the program (pc-relative reach is 32 KB); its and the
   screen's addresses are worked out once at start. Disk: 102 KB game + 66 KB cleared.
   Note: 6 lowres planes take CPU cycles during the display, so heavy work stays in the blank.
3. **Ship.** Sparrow One as hardware sprites, joystick, bullets, screen edges.
   **Done 2026-12-26:** `art/ship.png` 32x16 in 15 colours = two attached pairs (sprites 0-3),
   mirrored copy for facing left (`png2sprite.py --attached --mirror`); Defender-style flight
   (left/right turns and thrusts, coasts to a stop, the ship glides to the third of the screen
   behind it); 3 shots on sprites 4-6 (they share ship colours 9-11 / 13-15). BPLCON2 $24:
   sprites in front.
4. **Enemies.** Blitter bobs in waves read from a text file (like `things.txt`), collisions, explosions.
   **4a+4b done 2026-12-26:** rocks as blitter bobs (`png2bob.py`: picture + mask, a spare word
   for the shift) cookie-cut (minterm $CA) into the front playfield, one blit for all 3 planes
   (interleaved); background saved (A->D) and pasted back newest first. Double buffered: two
   front screens, each with its own scroll ring, view and list of saved backgrounds; the copper
   shows last frame's. 3 big rocks drift and bounce, new ones come in ahead of the ship;
   a shot splits a big one into 2 small ones (along the shot, up and down), a small one explodes
   (4 frames). 49.9 fps in WinUAE. `set DEFS=-DTEST_ROCKS` builds with still rocks on the line of
   fire. Disk: 109 KB game + 150 KB cleared.
   **4c done 2026-12-26:** the ship against the terrain pixel by pixel (`png2sprite.py --mask`:
   a long per ship line, ANDed with the tile pixels under it, any colour but 0 solid) and
   against rocks (squares 3 px inside the pictures). A hit: two bursts, no ship for 1 s, back at
   the first clear height near the middle, flashing for 2 s while rocks can't hurt it (the
   terrain always can). No lives yet (step 6).
   **4d done 2026-12-26:** waves from `art/waves.txt` (`tools/waves2bin.py`: big rocks, how many
   at once, top drift speed; after the last the last repeats). A wave's first rocks appear in
   sight ahead of the ship, the rest come in off the edge; when all of them and their halves are
   gone, a 2 s pause and the next. The counter (top left: W + wave, rock + hits left, 3 per big
   rock, 1 per small) is drawn into sprites 4-6 *above* the shots: a sprite list can go on
   after its first use ends, so the same sprite shows the counter on lines 2-8 and a shot below.
   **Timing, learnt the hard way:** WinUAE's FPS is the emulated display's (always 50), not
   the game loop's. A `SHOW_LATE` test build counts frames the loop missed (CIA-A's TOD counts
   frames): with `cycle_exact=true` it missed up to 51 in 128 in busy waves. Fixed by having the
   blitter draw the scroll columns (the CPU was copying ~1,500 words a column while 6 planes
   take most of the bus), BLTPRI on, and the view's place in the level worked out once a frame
   instead of a division per rock test. Now 0 missed through wave 12.
   Test builds (`set DEFS=...` before `build.bat`): `-DTEST_ROCKS`, `-DAUTOPLAY` (holds right +
   fire: no key presses needed), `-DSHOW_LATE`, `-DDEBUG_TRAPS` (a crash draws its kind and
   address as stripes). AROS sometimes takes 30 s or more to boot the floppy (or needs a
   restart): grey for a while is AROS, not the game. The bootblock now shows red (not enough
   chip memory) or orange (disk read failed) instead of handing back to Kickstart.
   **Step 4 done.** Next: NinjaGameStudio art (below), then step 5.
5. **Sound.** Paula sound effects first (shot, boom, the captain's radio squelch), then a music player.
   **5a done (27 Dec):** `../tools/wav2sample.py` (any WAV -> signed 8-bit at the rate whose
   period is exact, `.i` with LEN/PER), `tools/sfx.py` synthesises shot/split/boom/crash/squelch
   into `art/sounds/`. `play_sfx` queues (channel masks), `sound_frame` sets up after vblank,
   `sound_start` turns DMA on after the frame's work (Paula needs the channel off for a sample
   period), the channel then loops a silent word and is turned off when its frames are up
   (`sfx_table` holds the frame count). Measured: normal autoplay 0 missed; stress
   (TEST_ROCKS+AUTOPLAY) 2/128 at its busiest point in wave 9, 0 with `-DNO_SOUND` at the same
   size: audio DMA's 4 slots a line cost the blitter ~2%. A small speed-up in drawing would win
   it back. NGS side: a sound slot (NinjaCrew Sounds -> `art/sounds/<slot>.wav` by sync); the
   converter stays here.
   **5b (27 Dec, uncommitted):** our own MOD player `src/modplay.s` (ptplayer's header now forbids
   use with LLM AI, so we wrote one, MIT, and say AI use is welcome). It leaves per-channel
   state in mod_ch; sound_frame mixes: effects (channels 2-3 now) hold a channel, music resumes
   at its next note. `../tools/modfile.py` (MOD read/write), `tools/testtune.py` -> test.mod
   (checked by openmpt123 --info/--render: sounds the same as the game, user 27 Dec). Samples
   and the tune sit after the back picture (pc-relative reach). Bug found: the player used d3,
   whose leftover bits went to DMACON and blanked the picture on every note: DMACON writes
   are masked to 15 now. Stress measure with music: 4/128 at one point (wave 5), else 0; normal
   play smooth.
   **5c NinjaMusicStudio export** (27 Dec): `machine: amiga` songs (nms/amiga.py, its own copy of
   modfile.py, tested to match) export as .mod: tracks -> channels (tune and bass on 1-2), the C64's
   instrument names as drawn samples (looped wave cycles, drums one-shot), chords -> 0xy, slides ->
   3xx, held leads -> 4xy, a row a step, speed 24/steps, tempo = BPM. Amiga sheets use the C64
   arranger. `art/music/bearer.mod` = The Standard Bearer (Hubbard style), `set MUSIC=bearer`.
   Next: the game's own tune; finetune and tremolo in the player.
6. **The game around it.** Title picture through `img2amiga.py` (+ `ninja.json` / NinjaGameStudio
   sync like A Pain in the Asteroids), launch from and dock with the Dilettante, the captain's
   memos between waves, an end screen.
   **6a title** (27 Dec): the user's picture (John + Sparrow in the hangar, 320x256x32, IFF) as
   `art/title.iff` (the NGS amiga title slot's path) -> `tools/iff2bitmap.py` (new, any ILBM,
   ByteRun1) -> its own 5-plane copper list; the game sets up behind it, the theme
   (`art/music/theme.mod`, the default now) plays from the title on, fire starts wave 1.
   **NGS** (27 Dec): game `wasteroids-amiga`; `ninja.json` + `tools/ninja_sync.py`; slots `title`
   (picture -> art/title.iff) and `theme` (music: a NinjaMusicStudio Amiga song, fetched from its
   `/api/sync/mod/<song>` -> art/music/theme.mod).
   `-DNO_TITLE`, AUTOPLAY builds skip it.
   **6b lives** (27 Dec): 3 ships (`-DONE_LIFE` test build); the counter shows ships left and hits
   left (sprites 4-5: sprite 6 loses its DMA time to the scroll's early fetch); the last crash ->
   GAME OVER mid-screen for 5 s -> the title, theme from the top, fire = a new game. WAVE n shows
   before each wave (sprites 4-5, two rows of letters).
   **6c the Dilettante** (27 Dec): a placeholder side view (`tools/dilettante.py` ->
   `art/dilettante.png`, 160x40, the tiles' palette) drawn as a bob in screen coordinates. A
   `dock` state: wave cleared -> it comes in ahead, the ship autopilots (cruise, faces right,
   lines up, can't be hurt) and slides into the stern bay -> it speeds off -> WAVE n -> it comes
   in from behind -> the ship slides out of the nose tube -> the player flies, it falls back. The
   ship goes behind the hull by BPLCON2 = $0020 set in the copper's spare slot on the
   Dilettante's lines only. A new game starts with the launch. `-DSLOW_DOCK` to watch.
   **6d memos** (27 Dec): `art/memos.txt` (one per wave, wave 1 = briefing; Josef's voice from
   the NinjaStory voice sheet) + `art/font.txt` (the Game Boy font) -> `tools/memos2bin.py`; the
   memo screen = `art/memo.iff` lines 40-231 (iff2bitmap `--top/--lines`) + a 1-plane text panel
   switched in by the copper at line 192; shown in DK_PAUSE, types out, fire = all / close; the
   squelch moved here. Stand-in picture: the Dilettante cutscene.
   Next: Josef on the bridge (NGS picture slot `memo` -> art/memo.iff), Jimmie's comms box on a
   lost ship ("Nooooo!", StarFox style), an end screen, the studio's Dilettante.
7. **Levels, in 512 KB.** Each level its own scenery: tiles + map, back picture, colours, copper
   sky, waves. Level 1 open space (no terrain, stars in copper bands at several speeds), level 2
   the belt we have, level 3 cruising over a planet (ground only, mountains in bands, maybe a
   line-scrolled floor). Too much for memory at once: loaded from the disk between levels,
   while the memo shows.
   **7a trackloader** (27 Dec): `src/trackload.s`: CIA-B drives the drive (motor latched on select,
   step/dir, side), Paula's disk DMA reads $1900 words after the $4489 sync, MFM odd/even decode
   with both checksums, retries; calls tl_hook once a frame while it waits (the tune plays on).
   `mkadf.py --data NAME=file` puts data files from block 882 on, `--layout` writes
   `gen/disk.i` (DISK_<NAME>_BLOCK/_BLOCKS) before the game is assembled. The title and the
   memo's picture now come off the disk into the game's screen memory (not on show then; the
   screens are drawn again after): game.bin 254 KB -> 165 KB. Measured (`-DLOAD_STATS`): every
   track read once, ~13 frames a track (a turn is 10), ~0.4 s motor spin-up a load: ~18 KB/s.
   Faster later if needed: decode one track while the next is read.
   **7b level table** (27 Dec): a level is one file on the disk, `src/levels/<level>.s` assembled
   on its own: a header of offsets (`src/level.i`: tiles, palette, map, back, back palette, sky,
   map width, back columns, back line width), then the data. It loads into the level memory at
   the end of the cleared memory (as big as the biggest level), and `level_setup` copies the header
   into `lv` with the offsets made addresses; everything that used MAP_W, LEVEL_W, BACK_*,
   `map(pc)`, `tiles(pc)`, `sky` reads `lv` now, and `level_copper` writes the colours, the sky and
   the back's modulo. `levels` in main.s: block, blocks, waves each lasts (0 = the rest). The memo
   loads the next wave's level while it types (the loader's hook is the memo's frame); the title
   loads wave 1's. Level 1 `space` = an empty map + the belt's back for now; level 2 `belt`. The
   belt's art moved to `art/levels/belt/`. game.bin 165 KB -> 67 KB, the cleared memory
   155 -> 248 KB: the same 313 KB in all, more levels cost disk, not memory.
   Found on the way: back from a picture, the screens were drawn again while one was on show, so
   for a few frames old memory showed through (the track buffer, the last level). `game_back`
   draws screen 1 first while the picture is still up, switches, then draws screen 0 out of sight.
   **7c star bands** (27 Dec): the back is always shown in 32 bands of 8 lines: before each, at
   the end of the line above (hpos $de, after DDFSTOP's last fetch), a 32-byte copper block writes
   BPLCON1 and BPL2/4/6PT. Each level has a band table (speed in 1/16ths, x start, line in its back
   picture; level_setup turns the line into an address). scroll_copper: x mod 16 back widths, then
   per band pos = x * speed / 16 + start, delay and column as for the front. The belt =
   `PLAIN_BANDS 4`; open space = a 640x64 star strip (tools/stars.py, 8 rows far to near, 24 KB)
   in 32 bands at 1/16-8/16, each row in 4 bands at different starts. Space level 99 KB -> 28 KB.
   SHOW_LATE: 0 missed frames with rocks about. Proved with a one-row test frame (all bands on the
   same row: same speeds line up, eight columns).
   Found on the way: since 6c the rocks weren't drawn at all (render called draw_dil, which never
   went on into draw_rocks); they flew, hit and were hit unseen, and the belt's painted distant rocks
   hid it. Fixed: draw_dil falls through into draw_rocks.
   **7d planet level** (27 Dec, ca25175): level 3, waves 5 on ("the big ones"). Ground tiles in
   the belt's palette (flat, slopes, crater, boulder, crystal, beacon) on a 128-column map that
   rolls along rows 11-13; behind, a 640x120 back: stars, far range (snow), middle range (lit
   rims), near hills, solid strip, in bands at 1/16, 2/16, 4/16, 6/16; dusk sky. All drawn by
   tools/planet.py (placeholders). Levels: space 1-2, belt 3-4, planet 5 on; memos 5 and 8.
   Bands sharing speed and start are worked out once.
   **7e frame budget** (27 Dec): the planet's busy waves missed up to 25 frames in 128. New test
   build SHOW_LOAD (busiest frame's share; ships counter = share up to PROBE n, LOAD_AT=n). Found:
   copper 7%, sprites 5%, music 5%, moves + shots 8%, ship tests 10%, restores 9%, columns 13%,
   cuts 38%. Fixed: ship_terrain looks tiles up once per row and skips empty rows; bobs over
   empty tiles (wholly on show) save nothing and are cleared (D only) next frame, and if no
   earlier bob overlaps, copied (B -> D) instead of cut; ROCK_DX kept from move_rocks; columns
   only draw tiles that differ from what the ring slot holds (SCR_RING per screen, reset by
   fill_ring). Rule added: tile 0 is empty. Wave 5/9 busiest frames 97-99% -> 60-85%, crash with
   all slots full ~96%; SHOW_LATE: 0 missed on waves 3, 5, 9.
   **7f the ending** (27 Dec): clear wave 8 (WIN_WAVE) and the Dilettante's last pause shows the
   ending instead of a memo, then the title (won flag in the main loop -> game_over). The memo
   screen became a picture page (page_open: memo_page / end_page = disk block, blocks, height,
   palette); the copper's two waits are written from the picture's height; the text panel is
   screen 0's memory after the picture, not a 2.5 KB buffer (game -2 KB). art/ending.iff: the
   crew with their coffee (a NinjaStudio still, 320x128 of a 320x256 IFF, img2amiga cluster + fs);
   memos.txt `@ end` (heading + 10 lines; memos2bin writes its offset after the waves'). Tests:
   TEST_END, WIN_AT=n (AUTOPLAY WIN_AT=1 played memo, wave, dock, ending, new game twice).
8. **Release.** `.adf` on GitHub Releases, screenshots in the README, the NGS game card, and a play page
   on the site if the emulator boots it without a Kickstart.

## Art from NinjaGameStudio (after steps 1-4)

Steps 1-4 use art drawn by hand or by a script, so the game first learns what it really needs
(sizes, colours per layer, frame counts). Then NinjaGameStudio gets built to that spec.

- **Works today:** the title picture. Platform pictures has an Amiga platform and Amiga games
  get a `title` slot (`art/title.iff`); the game needs a `ninja.json` + `tools/ninja_sync.py`
  like A Pain in the Asteroids.
- **The split:** NinjaGameStudio delivers plain indexed PNGs (+ a small JSON: frame size, count,
  palette). The game's build turns PNGs into bitplanes / sprite words, so hand-drawn PNGs work
  the same way.
- **To build in NinjaGameStudio:**
  1. A shared game palette: one palette made for a whole set (the front layer + bobs share 7
     colours, each hardware sprite pair 3), then every sprite drawn with it. `img2amiga.py`'s
     ramps are most of the palette part.
  2. Exact pixel sizes (width too: a hardware sprite is 16 px wide), not only a height.
  3. Frames rendered from a mesh in Blender for things that turn: the ship banking, rocks
     tumbling (16 frames of one rotation). Consistent frames, like the pre-rendered 3D of
     Amiga-era games; NGS already makes ship/prop meshes from turnaround sheets.
  4. Amiga sprite slots on the game page (`ship`, `rock-big`, `rock-small`, `boom` ->
     `art/sprites/<slot>.png`). Prove it on Sparrow One first.
- **Proven (26 Dec, lab, uncommitted in NGS):** `art/ship.png` is now John's Sparrow Sleek from
  the Library (world `wasteofspace`, prop SPARROW SLEEK, version `john`, its fghtr LoRA), drawn
  side-on by NGS's still workflow + cut-out, shrunk to 32x12 and put on 15 Amiga colours by
  `NinjaGameStudio/lab/library_craft.py` (3/3 renders were true profiles; brighten 1.5,
  contrast 1.4, colour 1.8 before shrinking or gunmetal goes to mud). Colours 11/15 get the
  two lightest, 9/13 the two most colourful, so shots and the counter stay readable. Cutscene
  pictures of John (cockpit, hangar) and the Dilettante in `art/cutscenes/*.iff`
  (`lab/library_cutscene.py` + Platform pictures' converter). NGS got `crew.thing()` (a
  Library prop's words: version paint, state, LoRA) and a fix: `@flight-overall` outfits were
  drawn as the text itself.
- **Next in NGS, smallest first:** a sprite kind `craft` (side view, facing right, the lab's
  CAMERA) whose "Of" can be a Library prop + version; exact W x H for pixel art; an
  "Amiga sprite" palette option (15 + see-through, 12-bit, slot rules from the game's
  `ninja.json`); then the slots on the game page and sync. Rocks after: a prop with no
  Library entry yet (add ROCK to the world's props first).

## Open questions

- Same rules as the C64 game (3 big rocks at a time, splits, launch and dock), or more on screen
  now that the blitter can draw them?
- Music: write our own small MOD-style player (readable, matches the C64 games) or use a known
  public-domain ProTracker replay routine (check its licence)? Where do tunes come from: a tracker,
  or a NinjaMusicStudio export later?
- Does the A500 Mini need any filename tags for a bootblock disk? Check in step 0.
