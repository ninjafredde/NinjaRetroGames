# NinjaRetroGames

Small games for real retro machines, written in **assembly language** and built
to run on the original hardware (and in emulators). These are not modern games
with a retro look: each one is a native `.prg` / `.d64` / `.gb` file for the
actual machine.

Made for learning, mine and anyone else's. The code is meant to be read: art,
maps and music are kept as plain text or PNGs and converted at build time, so
you can change things and rebuild.

Most of the games take place in the same small universe, *Waste of Space*: the
mothership *Dilettante* and its crew.

## Games

<a href="c64/pain-in-the-asteroids/"><img src="c64/pain-in-the-asteroids/screenshots/1-title.png" width="24%" alt="A Pain in the Asteroids"></a> <a href="c64/derelict/"><img src="c64/derelict/screenshots/1-title.png" width="24%" alt="Derelict"></a> <a href="c64/mushroom/"><img src="c64/mushroom/screenshots/1-title.png" width="24%" alt="Mushroom for Improvement"></a> <a href="gameboy/out-of-coffee/"><img src="gameboy/out-of-coffee/screenshots/1-title.png" width="24%" alt="Out of Coffee"></a>

| Game | Machine | Language | What it is |
|---|---|---|---|
| [A Pain in the Asteroids](c64/pain-in-the-asteroids/) | Commodore 64 | 6502, KickAssembler | Top-down scrolling shooter: launch from the mothership, clear the rocks, dock again |
| [Derelict](c64/derelict/) | Commodore 64 | 6502, KickAssembler | First-person dungeon crawl |
| [Mushroom for Improvement](c64/mushroom/) | Commodore 64 | 6502, KickAssembler | Flick-screen platformer: clear the fungus room by room |
| [Out of Coffee](gameboy/out-of-coffee/) | Game Boy (DMG) | SM83, RGBDS | Adventure game |
| [Wasteroids](amiga/wasteroids/) | Amiga 500 | 68000, vasm | A Pain in the Asteroids again, horizontal and with parallax. In progress: scrolling, ship, rocks to shoot |

Tested on: the C64 games run in VICE and on TheC64 Mini. They have not yet been
tested on an original breadbox C64. Out of Coffee runs in SameBoy.

Ready-to-play disk images and ROMs are on the
[Releases](../../releases) page.

## Layout

```
c64/
  tools/        shared C64 tools: img2c64.py, C64 palettes, toolchain (not in git)
  <game>/       src/, art/, build.bat, README.md
gameboy/
  tools/        toolchain (not in git)
  <game>/
amiga/
  tools/        img2amiga.py: pictures to IFF ILBM (32-colour ramps, clustered, or HAM6);
                mkadf.py: bootable floppy images; png2tiles/png2bitmap/png2sprite/png2bob.py:
                indexed PNGs to tiles, bitplanes, sprites, bobs; iff2bitmap.py: IFF pictures
                (Deluxe Paint's) to bitplanes; wav2sample.py, modfile.py: sound and MOD
                music; toolchain (not in git)
  wasteroids/   src/, build.bat, a500.uae (the WinUAE machine), README.md
  PLAN.md       the Amiga game's plan and steps
```

Each game is self-contained apart from the toolchain in its machine's `tools/`
folder. Some code, such as the C64 music player, is copied between games on
purpose so that each game can be read on its own.

## Building (Windows)

The toolchains are not in the repo. Download them and unpack them here:

**C64**: needs Java (8 or newer) and Python 3 with `pillow` and `numpy`
- [KickAssembler](http://theweb.dk/KickAssembler/) 5.25 to `c64/tools/KickAssembler/` (so `KickAss.jar` is in that folder)
- [VICE](https://vice-emu.sourceforge.io/) 3.10 GTK3 win64 to `c64/tools/GTK3VICE-3.10-win64/`

**Game Boy**: needs Python 3 (and `pyboy` for the headless test scripts)
- [RGBDS](https://rgbds.gbdev.io/) 1.0.4 to `gameboy/tools/rgbds/` (`rgbasm.exe` etc.)
- [SameBoy](https://sameboy.github.io/) 1.0.5 to `gameboy/tools/sameboy/`

**Amiga**: needs Python 3
- [vasm](http://sun.hasenbraten.de/vasm/) 2.0f (`vasmm68k_mot_win64.zip`) and [vlink](http://sun.hasenbraten.de/vlink/) 0.18a to `amiga/tools/vasm/`
- [WinUAE](https://www.winuae.net/) 6.1.0 x64 to `amiga/tools/winuae/`, plus an empty `winuae.ini` there (portable mode)
- No Kickstart needed to start: WinUAE's built-in AROS ROM boots the disk. See the game's README.

Then run `build.bat` in a game's folder. C64 games build and start in VICE
(`build.bat norun` only builds). Out of Coffee: `run.bat` builds and plays it,
`build.bat` only builds.

Each game's README covers its own details: controls, how to edit sprites, maps
and music, test builds, and how to run it on real hardware.

## Licence

[MIT](LICENSE): code, art and music. Use it, learn from it, build on it.

That includes AI. Feed it to a language model, train on it, let an AI assistant read it and
help you build your own retro game from it: all welcome. Much of this repo was itself written
together with one. If something here ends up in your project, made by you, by a machine or by
both, that's the best thing it could do.
