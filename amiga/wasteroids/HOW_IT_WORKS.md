# How Wasteroids works

A tour of the Amiga game for someone who remembers the machine but doesn't read 68000
assembly. Everything here is in `src/main.s`, which explains the same things again next to
the code.

![The opening screen](docs/start.png)

## The short version

Wasteroids boots from its own floppy, like the games of 1988 did: no Workbench, no files.
The first two sectors of the disk load the game into memory and jump into it. The game then
switches the operating system off and drives the Amiga's custom chips directly.

Every fiftieth of a second, the game:

1. reads the joystick
2. moves the ship, the shots and the rocks
3. checks what hit what
4. draws the next picture into a hidden screen while you look at the other one
5. swaps the two screens at the moment the TV's beam is below the picture

Most of what you see is done by the chips, not the processor. Scrolling, parallax, the ship
and the shots cost the processor almost nothing. Only the rocks are really drawn, and the
blitter does that.

## The machine

An Amiga 500 is a 7 MHz 68000 processor sitting next to three custom chips. They share
512 KB of "chip memory":

| Chip | What it does here |
|---|---|
| **Agnus** | Reads memory for everyone (the picture, sprites, disk, sound) and owns two co-processors: the **copper** and the **blitter** |
| **Denise** | Turns bitplanes and sprites into the picture on the TV |
| **Paula** | Sound (step 5) and the floppy drive |
| **CIA chips** | The fire button, and a counter of TV frames we use to measure timing |

Everything the chips show or play must be in chip memory. On an A500 that's simply all
of it, so the whole game lives there.

The chips and the processor take turns on the same memory. The busier the picture, the less
time the processor gets. That turned out to be the most important fact of all (see "The time
budget" below).

## From power-on to the game

The disk is 880 KB, laid out by `tools/mkadf.py`:

- **The bootblock** (first 1 KB, `src/boot.s`): Kickstart finds `DOS` and a checksum there and
  runs the code. That code asks for one block of chip memory (about 360 KB: the game plus its
  screens). It reads the game straight off the disk into that block, switches the drive motor
  off, and jumps in. If it can't, the screen goes red (not enough memory) or orange (disk
  error).
- **The game** follows right after it, about 200 KB. Most of that is the back picture and the
  title picture.
- At the middle of the disk sits an empty AmigaDOS volume called WASTEROIDS. It's only there
  so the disk looks normal to Kickstart.

Because the game can land anywhere in memory, it's written so that it doesn't care where
it is. Every address is "so many bytes from here" (position-independent code), and the
assembler refuses anything else.

## The picture, in layers

From the back to the front:

```
  front   ┌──────────────────────────────────────────┐
          │ sprites: Sparrow One, 3 shots, the counter│   drawn by Denise, no memory to clear
          ├──────────────────────────────────────────┤
          │ playfield 1: tiles + rocks (8 colours)    │   scrolls at full speed
          ├──────────────────────────────────────────┤
          │ playfield 2: the painted belt (8 colours) │   scrolls at 1/4 speed: parallax (in open
          │                                           │   space: stars, 32 bands, 8 speeds)
          ├──────────────────────────────────────────┤
  back    │ the copper's sky: one colour per line     │   a gradient, costs nothing
          └──────────────────────────────────────────┘
```

**Bitplanes.** An Amiga picture isn't stored as one byte per pixel. It's stored as
*bitplanes*: one bit per pixel per plane. With 3 planes, each pixel has 3 bits, so 8
colours. The A500 can show 6 planes, and with **dual playfield** switched on those 6 become
two separate 3-plane pictures, one in front of the other. Colour 0 of each is see-through.
That's the parallax: the front picture scrolls at full speed, the back one at a quarter.

**The copper** is a tiny co-processor that runs a list of "wait for this line, then write
this register" instructions in step with the TV's beam. Here it writes a new background
colour every line, which makes the sky gradient. It also points the display at the right
memory each frame and sets the scroll.

## Scrolling

The display shows 320 pixels of each line. To scroll by whole 16-pixel steps, the copper
points the display 2 bytes further along in memory. To scroll by the pixels in between, a
register (BPLCON1) delays the picture by 0-15 pixels. Between them, the picture moves smoothly
one pixel at a time, and nothing gets redrawn to do it.

The level is 128 tiles wide and loops. The front screen holds only 22 columns of tiles, in a
**ring**, and the ring is kept twice side by side. Wherever the display starts, the next 21
columns are always there in order. As a column scrolls out of sight on one side, the blitter
copies the next one in, ready to scroll in from the other side.

The back picture is simpler. It's 640 pixels wide, followed by a copy of its own first 352
pixels, so it's never drawn at all, only pointed at.

## Sparrow One and the shots: hardware sprites

The Amiga has 8 **sprites**. Each is 16 pixels wide, as tall as you like, in 3 colours.
Denise draws them on top of the playfields wherever you say, without touching the screen's
memory. Each sprite is a list in memory: two position words, then the picture, a line at a
time.

- **The ship** is 32x16 in 15 colours. Two sprites **attached** together give one sprite with
  15 colours instead of 3, and two such pairs side by side make 32 pixels. That's sprites 0-3.
  Facing left uses a mirrored copy made when the game is built.
- **The shots** are sprites 4, 5 and 6.
- **Sprite 7** can't be used. Scrolling needs the display to fetch one extra word per line,
  and that takes sprite 7's turn on the memory.
- **The counter** at the top left reuses sprites 4-6. A sprite's list can carry on after it
  ends, with new position words further down the screen. So the same sprite shows a bit of the
  counter on lines 2-8, then a shot anywhere below line 11.

![A rock splitting](docs/hit.png)

## Rocks: blitter objects ("bobs")

There aren't enough sprites for a screen full of rocks, so the rocks are *drawn* into the
front playfield by the **blitter**. The blitter is a chip that copies and combines rectangles
of memory while the processor does something else.

Each rock has a picture and a **mask** (1 where the rock is). The blitter reads mask, picture
and screen, and writes the screen back as

    screen = (mask AND picture) OR (NOT mask AND screen)

This is the classic "cookie cut": rock where the mask says, background everywhere else.
On the way it shifts the rock 0-15 pixels to the right, so a rock can sit at any pixel even
though memory comes in 16-pixel words. The screen keeps each line's 3 planes next to each
other ("interleaved"), so one blit draws all 3 planes at once.

Before a rock is drawn, the blitter saves the patch of background under it. Next frame it
pastes the patch back, newest first, and the tiles reappear where the rock was. In open sky
there is nothing to save: the game looks at the map under the rock first, and if it's all
empty tiles, the rock is simply cleared away next frame. If no other rock overlaps it either,
the rock needn't even be cut in: a plain copy of its picture does, because the picture's
pixels outside the rock are 0, like the sky (see the time budget below).

**Double buffering.** Drawing a rock while the beam is showing that part of the screen would
flicker. So there are two front screens: you watch one while the next frame is drawn into the
other, and they swap during the vertical blank. Each screen keeps its own scroll ring and its
own list of saved patches.

## Collisions

- **Ship and terrain: pixel by pixel.** When the game is built, each of the ship's 16 lines
  gets a 32-bit mask of where the ship is. At run time the game gathers the 32 tile pixels
  under each line from the map and ANDs the two. Anything left over is a crash, so slopes,
  crates and girders all count exactly as they're drawn.
- **Ship and rocks, shots and rocks:** boxes a little smaller than the pictures, so a corner
  that just touches doesn't count.
- **A crash:** two explosions, a second with no ship, then the next one comes at the first
  clear height near the middle. It flashes for 2 seconds, and rocks can't hurt it while it
  does. There are three ships; after the last, GAME OVER shows for 5 seconds and the title
  comes back.

## Waves and the counter

`art/waves.txt` is the level designer's file. Each line is a wave: how many big rocks it has,
how many can be about at once, and how fast they may drift:

```
; rocks at_once speed
   4      2      4
   6      2      6
```

A wave's first rocks appear in sight ahead of the ship, and the rest drift in from off the
edge. When every rock and every half is gone, the Dilettante comes for the ship (below), and
WAVE and the next number show in the middle of the screen while it brings the ship back.
After the last line, it repeats. The counter shows a ship and the **ships left**, then a rock
and the **hits left**: 3 for each big rock (the rock itself, then its two halves) and 1 for
each small one.

The counter and the messages are drawn into sprites 4 and 5, the same sprites as two of the
shots: the counter on their top lines, a shot further down. A sprite can be used again lower
down the screen once it has finished higher up. Sprite 6 can't show them: the extra word the
scrolling fetches each line takes the time it would need.

## The Dilettante: launching and docking

The mothership brings Sparrow One into each wave and takes it back aboard at the end, as on
the C64, but side on. It is a blitter object like the rocks, 160x40 pixels, drawn into the front
playfield before them, so rocks fly in front of it. Its position is on the screen, not in the
level: it flies along with the ship while the belt scrolls past them both.

- **Docking:** it comes in from the right and slows to a stop ahead of the ship. The ship flies
  itself now: it turns right, cruises, and climbs or dives to the bay's line. Then it slides
  forward into the bay in the stern, and the Dilettante speeds away with it.
- **Launching:** WAVE n shows, the Dilettante comes in from behind and slows, the ship slides
  out of the tube under its nose, and the player has it. The Dilettante falls back and is gone,
  and the wave starts.

Nothing can hurt the ship while it's flying itself.

**How the ship goes inside.** Sprites are drawn in front of the playfields, so normally the
ship would slide over the hull, not into it. But the Amiga can put sprites behind a playfield
(BPLCON2, the priority register), and the copper can change that register partway down the
screen. Each line of the copper list has a spare instruction. On the Dilettante's 40 lines it
sets BPLCON2, and below them it sets it back. While the ship is in the bay or the tube, those
lines say "front playfield in front of all sprites". The hull covers the ship, and it shows
only where the Dilettante's picture is see-through. Above those lines nothing changes, so the
counter at the top stays in front of the terrain.

![Sparrow One flying into the bay](docs/dock.png) ![Launching from the tube](docs/launch.png)

The Dilettante here is a placeholder drawn by a script (`tools/dilettante.py`), until the
studio draws it side on from the Library.

## The captain's memos

Once the ship is aboard, Captain Josef has a word: a picture on the top 192 lines in 32 colours,
and below it a panel where his memo types out, a letter every other frame. Fire shows it all at
once, fire again and the game carries on. A briefing comes before wave 1 too.

It is a screen of its own, like the title: its own copper list, the game's screens left as they
are underneath. The copper list does a trick halfway down. At the end of the picture's last line
it switches the display from five bitplanes to one and points that one at the text panel, a
plain 320x64 bitmap the game draws letters into. Then it changes colour 1 from amber to pale
after the heading's row. So the panel costs 2.5 KB, not the 12 KB five planes would.

The memos are a text file anyone can edit (`art/memos.txt`), written in the voice of the Waste
of Space stories: a bombastic captain and a flat last line. The font is our own 8x8 one from the
Game Boy game, turned into bytes by the same converter that checks every letter is in it.

![The captain's memo, with the Dilettante standing in for Josef](docs/memo.png)

### The ending

Clear wave 8 and the Dilettante takes the ship aboard one last time. Instead of a memo, the crew
meets at the coffee machine: John, Jimmie and Josef over the top half of the screen, their words
typing out under it, and then the title. It's the memo screen again with two numbers changed:
the picture is 128 lines instead of 192, so the panel below it is 128 lines and holds a heading
and ten lines of talk. The two places in the copper list where the picture ends (switch to one
plane, then the ink colour after the heading) are written by the game just before it shows a
page, from the picture's height.

The panel moved too. It used to be its own 2.5 KB in the game; now it is the memory straight
after the picture, in the screen the picture borrows anyway (nothing on that screen matters
while a picture is up). The game got 2 KB smaller with the ending in it. The half-size picture is
also half the disk: 25 KB.

![The ending](docs/ending.png)

![Wave 5](docs/wave.png)

## The time budget

A PAL frame is 20 ms, and everything has to fit in it, every frame. Miss and the game stutters.

The emulator's "FPS: 49.9" turned out to mean nothing here. It counts the emulated TV, which
always runs at 50. So the game got a test build (`SHOW_LATE`) that uses the CIA's frame
counter to count the frames its own loop missed. With the emulator set to exact A500 timing,
busy waves were missing up to 51 frames in 128: the game was running at about 30 frames a
second, not 50.

The cause is the shared memory. Six bitplanes take most of the memory's time while the
picture is being drawn, and the 68000 has to wait for its turns. The processor had been
copying every new column of tiles itself, about 1,500 words per column, nearly once a frame
at full speed. Three changes fixed it:

1. The blitter copies the columns instead, one tile (16 lines x 3 planes) per blit.
2. **Blitter priority** (BLTPRI): the blitter takes every free memory turn, since the
   processor only waits for it anyway.
3. The view's place in the level is worked out once a frame, instead of once for every
   rock in every test. That's a division, which is slow on a 68000.

After that: 0 frames missed, right through wave 12.

### The planet's big waves (step 7e)

Five steps later the planet's waves (four big rocks at once) were missing up to 25 frames in
128. A frame-missed count says *that* it's too slow, not *where*, so the game got a second test
build, `SHOW_LOAD`: when a frame's work is done it reads which line the beam is on, and the
counter shows the busiest frame of the last 128 as a share of the frame. Markers (`PROBE`)
between the main loop's calls show the share used up to that point, one test build per marker.
They found the frame split like this, at the busiest moments:

| part | share of the frame |
| --- | --- |
| the copper list, the 32 bands' positions | 7% |
| the ship's sprites and the counter | 5% |
| the music player | 5% |
| moving the ship, shots and rocks; shots against rocks | 8% |
| the ship against the terrain and the rocks | 10% |
| pasting backgrounds back | 9% |
| new columns of tiles | 13% |
| cutting in the rocks | 38% |

Four changes, each measured:

1. **The ship against the terrain** worked out the tiles' addresses with two multiplications
   on each of the ship's 16 lines. Now it looks the three tiles up once per row of tiles, and
   skips a row where all three are empty (most of the sky).
2. **Rocks in open sky** need no saved background: cleared away next frame instead (the
   blitter writing zeros, without reading anything). A rock alone in the sky is copied, not
   cut: 3 of the blitter's cycles per word instead of 4.
3. **Each rock's place on the display** is worked out once a frame, when it moves, instead of
   again for every shot and every test.
4. **New columns** only draw the tiles that differ from what that part of the ring held
   before. The ring has 22 columns, so a new column lands where the column 22 back was; over
   open sky that was empty too, and nothing needs drawing at all. Each screen remembers which
   map column each part of its ring holds.

The last one is the surprise. Most of the planet's columns are sky, and clearing 11 empty tiles
cost more than copying the 5 of ground. Not drawing them at all took the columns from 13% of a
frame to almost nothing. After the four: the busiest wave 5 and wave 9 frames dropped from
97-99% to 60-85%, and 0 frames missed. The worst moment left is the ship exploding with every
rock slot full: about 96%, still inside the frame.

## Sound: Paula

Paula is the chip that plays sound: four channels, each playing **8-bit samples** (a
recording, a number from -128 to 127 for each moment) straight out of chip memory by itself.
The game only tells a channel four things: where the sample is, how long it is, how fast to
play it (the *period*: how many ticks of the Amiga's 3.5 MHz clock each sample lasts) and how
loud (0-64). Then it switches that channel on and gets back to the game.

Channels 0 and 3 come out of the left speaker, 1 and 2 out of the right. The shot is on
channel 0; the rocks' crunches and booms take turns on 1 and 3, so a busy wave bounces between
the speakers; the crash and the captain's radio squelch share channel 2.

Two quirks, both handled:

- **A channel loops.** When it reaches the end of a sample it starts again. So once a sound has
  started, the game points the channel at a single silent word: the sound plays once, then the
  channel "loops" silence, and when the sound's time is up its channel is switched off.
- **Restarting needs a pause.** A channel switched off has to stay off a moment (until its next
  sample tick) before it's switched on again, or it carries on with the old sound. The game sets
  new sounds up early in the frame and switches them on after the frame's work, so the pause
  costs nothing.

The sounds start as ordinary WAV files (`art/sounds/`). `wav2sample.py` mixes each to mono,
resamples it (11 kHz for the shot and the radio, 7-8 kHz for the explosions: low sounds don't
need more) and turns it into signed bytes. All five together are 17 KB. These ones are made by
a little synthesiser script: the shot is a square wave falling in pitch; the explosions are
random levels held for longer and longer, so the noise falls in pitch as it dies, the old arcade
boom.

### Music: our own MOD player

The music is a **MOD**: the Amiga's own music file, made in a tracker (ProTracker back then,
OpenMPT today). It holds the instruments as short samples, and *patterns*: 64 rows of 4
channels, each cell saying which note, which instrument and which *effect* (slide, vibrato,
fade...). The game carries the file as it is, and `src/modplay.s` plays it: 50 times a second
it takes a step (a *tick*); every 6 ticks comes a new row, where the notes start; on the ticks
between, the effects bend them. The player only says what each channel should sound like;
the same sound code as the effects hands it to Paula.

When an effect fires it borrows a channel and the music carries on underneath, heard there
again from its next note. Effects only take channels 3 and 4, so a tune keeps its melody and
bass on 1 and 2 and they never drop out.

We wrote the player ourselves rather than use a well-known one, so it can be read like the
rest of the game, and so anyone (and any AI) is welcome to use it. `art/music/test.mod` is a
tune made by a script (`tools/testtune.py`) to try each effect; `../tools/modfile.py` reads and
writes MOD files from Python.

Real tunes come from NinjaMusicStudio, the tracker where the C64 tunes are written: a song with
the line `machine: amiga` exports as a `.mod` (its four tracks become Paula's four channels, its
instruments short drawn samples, its chords arpeggios). The game's own tune, `art/music/theme.mod`, is
the Waste of Space theme arranged that way (the style "amiga action"). It arrives through
NinjaGameStudio: the game's `theme` slot names the song, and `tools/ninja_sync.py` fetches its
latest `.mod` from the music studio, so a re-arranged theme is one sync and one build away.
`art/music/bearer.mod` is The Standard Bearer, the C64 demo tune: `set MUSIC=bearer` before
`build.bat` plays it. Keep the tune and the bass on the first two tracks: the sound effects
borrow channels 3 and 4.

Sound isn't quite free: while a channel plays, Paula takes 4 memory slots on every line that
the blitter would otherwise use, about 2% of its time. In the stress test (rocks held in the
line of fire, firing nonstop) the busiest moment of wave 9 now misses 2 frames in 128; normal
play misses none.

## The title screen

The game opens on a picture: John in the hangar in front of Sparrow One, 320x256 in 32
colours. It's an IFF file (`art/title.iff`), the Amiga's own picture format, the one Deluxe
Paint saved. `../tools/iff2bitmap.py` unpacks it into five bitplanes and a palette.

The title has its own copper list: five planes instead of the game's two three-plane
playfields, its own 32 colours, no sprites. It goes on show first, the game builds its screens
behind it, and the theme starts. Fire starts wave 1: the copper switches to the game's list at
the top of a frame, and the tune plays on without a break.

## Loading from the disk, without the OS

The game is meant for a bare 512 KB Amiga 500, and it's already a tight fit. The two screens
alone are 155 KB, the back picture 95 KB. The title (51 KB) and the memo's picture (38 KB) are
only looked at for seconds, so they don't live in memory. They stay on the disk and are read
when needed, straight into the game's own screen memory: while a picture shows, the game's
screens aren't on show anyway. Afterwards the game draws its screens again from the map, which
takes a moment. That alone took the game from 254 KB to 165 KB.

The bootblock could load the game with the OS's floppy driver. After the takeover there is no
OS, so the game has its own **trackloader** (`src/trackload.s`), as Amiga games did:

1. **Motor on.** One of the CIA chips drives the floppy's control lines. The motor is switched
   when the drive is selected, so set "motor" first, then select drive 0, then wait for the
   drive to say it's up to speed.
2. **Seek.** Each pulse on the step line moves the heads one cylinder. The first time, the game
   doesn't know where they are, so it steps outwards until the drive reports track 0, and
   counts from there. A side is picked by choosing the upper or lower head.
3. **Read a track.** Paula's disk DMA does the reading by itself: it waits for the sync mark
   ($4489, a pattern of bits real data can never make) and copies a little more than one turn
   of the disk into memory. A turn takes a fifth of a second.
4. **Decode.** On the disk every data bit has a clock bit in front of it (MFM), and AmigaDOS
   stores each piece as its odd bits and then its even bits. Two ANDs, a shift and an OR give
   the bytes back. Each sector says which track and sector it is and carries two checksums.
   A bad sector means reading the track again.

While it waits for the drive, the loader plays the next bit of the tune every frame, so the
music doesn't stop for loading. Measured: about 18 KB a second, with each track read once.

## Levels

Waves 1 and 2 are in open space, 3 and 4 in the asteroid belt, and from wave 5 the big ones
come low over a planet. Each level is its own file on
the disk with everything that makes it look the way it does: the tiles, the map, the back
picture, their colours and the copper sky. Only one level is in memory at a time, so more levels
cost disk space, not memory.

A level file is made by the assembler, like the game, but on its own (`src/levels/belt.s`). It
starts with a small table, the **header**, saying where in the file each part is and how wide the
map and the back picture are (`src/level.i`). The game can't know in advance where the file will
be in memory, so the header holds distances from the file's start. Once the file is loaded the
game copies the header into its own table and adds the file's address to each distance. From
then on, everything that used to say "the belt's map" says "the map in the table": drawing the
columns, scrolling the back picture, wrapping the rocks round the loop, checking the ship
against the terrain.

When the next wave belongs to another level, it loads while the captain's memo is on show. The
loader calls the memo every frame while it waits for the drive, so the text keeps typing out and
the tune keeps playing: about 5 seconds for the belt (100 KB), hidden behind a memo you are
reading anyway. The first level loads behind the title.

Back from a picture, both screens have to be drawn again, which takes a few frames. Drawing the
one on show would let you see old memory for a moment, so the game draws the hidden one first
while the picture is still up, switches to it, and then draws the other out of sight.

### Stars in bands

Open space has no terrain, so the depth has to come from the stars. The back playfield isn't
pointed at once a frame any more but 32 times, once for each band of 8 lines. Before each band
starts, at the end of the line above (when the chips have finished fetching that line), the
copper writes the back's three bitplane pointers and its scroll delay again. So every band can
show any 8 lines of the back picture, scrolled to its own position.

Open space's back picture is a strip of stars only 64 lines tall (`art/levels/space/stars.png`,
drawn by `tools/stars.py`): eight rows, from many dim stars to a few bright ones with a glint.
Each band shows one of those rows, at a speed to match: the dimmest at 1/16 of the front's speed,
the brightest at 8/16. Each row shows in four bands, each starting at a different place along
the strip, so you don't notice they are the same. 24 KB of stars instead of a 95 KB picture, and
the level loads in about 1.5 seconds.

![Open space: stars at eight speeds, and rocks](docs/space.png)

The belt uses the same machinery the plain way: every band at a quarter of the speed, showing
its picture's lines in order. One copy of the code does both, and a level only says how its
bands move. Working out 32 positions costs a little time each frame; the game still never misses
a frame (checked with `-DSHOW_LATE`, rocks flying).

Proving it took a test frame. With every band pointed at the same row of stars and no offsets,
the only difference between bands is their speed, so bands of the same speed should line up and
the others fan out. They do: eight columns of stars, one per speed.

### Over a planet

The planet (`src/levels/planet.s`) puts the bands to a third use: mountain ranges. Its back
picture is 120 lines (`art/levels/planet/back.png`, drawn by `tools/planet.py`): a strip of
stars, then a far range with snow on the peaks, a middle range lit along its rims, near hills,
and 8 lines of solid ground colour. Each range has its own bands, all at its speed and starting
at the same place, so it moves as one piece: the far range at 2/16 of the front's speed, the
middle at 4/16, the hills at 6/16, and the bands below them show the solid strip. Each strip is
painted on the colour of the range behind it, so the joins between bands don't show. The sky
fades from night at the top to a warm dusk behind the far peaks.

![Over the planet](docs/planet.png)

In front, the ground rolls along the bottom: flat, slopes, craters, boulders, crystals and the
odd beacon, in the belt's colours (the rocks and the Dilettante share that palette). The ridges
are sums of waves that fit a whole number of times across the picture, so it loops without a
seam. Bands that share a speed and a start are worked out once: the belt's 32 bands cost one
sum, the planet's eleven.

## How it's built

```
art/*.png, *.txt, sounds/*.wav ──> Python converters ──> src/gen/*.bin   (music/*.mod as it is)
                                   (tools/, ../tools/)        │
src/main.s + src/boot.s ──> vasm (assembler) ──> game.bin, boot.bin
                                                     │
                     tools/mkadf.py ──> build/wasteroids.adf ──> WinUAE / A500 Mini / floppy
```

The art is plain **indexed PNGs**: tiles, the back picture, the ship, the rocks, the
explosion. The converters turn them into bitplanes, sprite lists and masks. Anything that
can save an indexed PNG can make art for the game: a paint program, a script, or
NinjaGameStudio. All the art now is placeholders made by script.

`build.bat` does all of it and starts the game in WinUAE.

## First art from the studio (26 Dec, a lab test)

The ship you fly is no longer a placeholder. It's John's Sparrow, drawn from the Waste of
Space world in the Library: the same words and trained look the films and comics use. Here's
how a 1344x768 picture became 32x16 Amiga pixels:

1. **Words from the Library.** The prop *Sparrow Sleek*, version *john* ("painted gunmetal grey
   with red stripes"), and its trained look. The studio asks for a dead-straight side view
   on plain grey, like a technical drawing.
2. **Drawn on the big PC, cut out.** The background is removed, leaving the ship alone.
3. **Squeezed.** It's made brighter and punchier first (a dark grey ship turns to mud at
   32 pixels), then shrunk to 32x12 and put on 15 colours from the Amiga's 4096, plus
   see-through. Two of the colours are placed where the game wants them: the lightest in the
   slots the shots and digits use, the reddest in the slots the shot tips and counter icons use.
4. **The game's normal build** turns that PNG into sprite words, like any hand-drawn sprite.

![The studio's picture, and the sprite made from it](docs/studio-ship-from.png)

![John's Sparrow in the game](docs/studio-ship.png)

The same Library can make the cutscenes. These are 320x256, 32-colour Amiga pictures (IFF
files in `art/cutscenes/`, not in the game yet):

![John in his cockpit](docs/studio-john-cockpit.png) ![John in the hangar](docs/studio-john-hangar.png)

![The Dilettante](docs/studio-dilettante.png)

## What's next

- **Art from NinjaGameStudio, properly:** the test above, made into buttons in the studio:
  ships from the Library at exact Amiga sizes, then rocks and the explosion, all on one
  palette, then frames from a 3D model so the ship can bank.
- **Step 6, the rest:** a picture of Josef for the memos, the Dilettante drawn
  by the studio, and Jimmie calling in when a ship is lost (a comms box over the game).
- **Step 7, release:** the `.adf` on GitHub, and tests on THEA500 Mini and a real Kickstart.
