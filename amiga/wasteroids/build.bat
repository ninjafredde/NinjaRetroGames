@echo off
rem build.bat        assemble Wasteroids, make build\wasteroids.adf and start it in WinUAE
rem build.bat norun  only build
rem
rem WinUAE runs as an Amiga 500 (a500.uae). With no Kickstart it uses WinUAE's built-in
rem AROS ROM, plus 2 MB fast RAM: AROS hangs booting a floppy without it (the game itself
rem only uses chip RAM). Set KICKSTART to a real ROM file to run a strict A500 instead:
rem   set KICKSTART=C:\roms\kick13.rom
rem Test builds: set DEFS= any of these before build.bat (set DEFS= to go back):
rem   -DTEST_ROCKS   rocks held on the ship's line of fire
rem   -DAUTOPLAY     the game holds right and fire itself
rem   -DDEBUG_TRAPS  a crash shows its kind and address as stripes
rem   -DNO_TITLE     straight into the game (AUTOPLAY builds skip the title too, unless -DTITLE_AUTO: it leaves after 3 s)
rem   -DONE_LIFE     game over at the first crash
rem   -DSLOW_DOCK    the ship slides in and out of the Dilettante 16 times slower
rem   -DNO_SOUND     silent (no effects, no tune);  -DNO_MUSIC  effects only
rem   set MUSIC=name  plays art\music\name.mod (default theme: the theme slot, synced from the music studio; test tries each effect)
rem   -DSHOW_LATE    the counter shows frames missed per 128 (should stay 0) instead of hits
setlocal
cd /d "%~dp0"
set T=..\tools
if not exist build mkdir build
if not exist src\gen mkdir src\gen

rem art -> data the game includes (src\gen, not in git)
python "%T%\png2tiles.py" art\tiles.png -o src\gen\tiles --planes 3 || exit /b 1
python tools\map2bin.py art\map.txt -o src\gen\map || exit /b 1
python tools\waves2bin.py art\waves.txt -o src\gen\waves || exit /b 1
python "%T%\png2bitmap.py" art\back.png -o src\gen\back --sym BACK --planes 3 --repeat 352 || exit /b 1
python "%T%\png2sprite.py" art\ship.png -o src\gen\ship --sym SHIP --attached --mirror --mask || exit /b 1
python "%T%\png2bob.py" art\rock_big.png -o src\gen\rock_big --sym BIG --frame 32 || exit /b 1
python "%T%\png2bob.py" art\rock_small.png -o src\gen\rock_small --sym SMALL --frame 16 || exit /b 1
python "%T%\png2bob.py" art\boom.png -o src\gen\boom --sym BOOM --frame 16 || exit /b 1
python "%T%\png2bob.py" art\dilettante.png -o src\gen\dilettante --sym DIL --frame 160 || exit /b 1
python "%T%\iff2bitmap.py" art\title.iff -o src\gen\title --sym TITLE --planes 5 || exit /b 1
python "%T%\iff2bitmap.py" art\memo.iff -o src\gen\memo --sym MEMO --planes 5 --top 40 --lines 192 || exit /b 1
python tools\memos2bin.py art\memos.txt art\font.txt -o src\gen\memos || exit /b 1
if not defined MUSIC set MUSIC=theme
copy /y art\music\%MUSIC%.mod src\gen\music.mod >nul || exit /b 1
python "%T%\wav2sample.py" art\sounds\shot.wav -o src\gen\snd_shot --sym SND_SHOT --rate 11025 --normalise || exit /b 1
python "%T%\wav2sample.py" art\sounds\split.wav -o src\gen\snd_split --sym SND_SPLIT --rate 8000 --normalise || exit /b 1
python "%T%\wav2sample.py" art\sounds\boom.wav -o src\gen\snd_boom --sym SND_BOOM --rate 8000 --normalise || exit /b 1
python "%T%\wav2sample.py" art\sounds\crash.wav -o src\gen\snd_crash --sym SND_CRASH --rate 7000 --normalise || exit /b 1
python "%T%\wav2sample.py" art\sounds\squelch.wav -o src\gen\snd_squelch --sym SND_SQUELCH --rate 11025 --normalise || exit /b 1

rem the data files on the disk, after the game: the game loads them itself (trackload.s)
set DATA=--data TITLE=src\gen\title.bin --data MEMO=src\gen\memo.bin
python "%T%\mkadf.py" --layout src\gen\disk.i %DATA% || exit /b 1
"%T%\vasm\vasmm68k_mot.exe" -quiet -m68000 -Fbin -pic -o build\boot.bin src\boot.s || exit /b 1
"%T%\vasm\vasmm68k_mot.exe" -quiet -m68000 -Fbin -pic -Isrc %DEFS% -o build\game.bin src\main.s || exit /b 1
python "%T%\mkadf.py" build\boot.bin build\game.bin -o build\wasteroids.adf %DATA% || exit /b 1

if /i "%1"=="norun" exit /b 0
set KICK=-s kickstart_rom_file=:AROS
if defined KICKSTART set KICK=-s "kickstart_rom_file=%KICKSTART%" -s fastmem_size=0
start "" "%T%\winuae\winuae64.exe" -config="%CD%\a500.uae" %KICK% -s "floppy0=%CD%\build\wasteroids.adf"
