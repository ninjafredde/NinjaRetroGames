# Recording a video of an Amiga game

How the Wasteroids video was made, on Windows with WinUAE, without screen recording (nothing else on the desktop
can get in) and without the WinUAE menu:

1. Build the self-playing demo: `set DEFS=-DDEMO` then `build.bat norun` (the autopilot aims at the rocks, keeps its
   ships and plays the whole game, about 4.5 minutes).
2. From the game's folder: `powershell -File ..\tools\video\record.ps1 -Seconds 300 -Out C:\temp\run`
   - the picture: ffmpeg 8's `gfxcapture` filter (Windows Graphics Capture) on WinUAE's window only
   - the sound: `proccap.exe` (built from `proccap.cs` on first use), Windows process loopback on WinUAE's process only
3. `python ..\tools\video\render.py C:\temp\run wasteroids.mp4`: repeats out, each frame back in its own 1/49.92 s
   slot, picture and sound lined up, trimmed from the title to the ending, 1920x1080.

Notes from getting it right:
- Capture faster than the game: with a 50 fps cap against a 120 Hz desktop every fifth frame went missing (a jumpy
  scroll). At 120 every frame arrives, some twice; `mpdecimate=hi=0:lo=0:frac=0` takes out exact repeats only.
- The capture's timestamps wobble and run about 0.2 s late (measured: the memo's squelch against its first frame),
  so render.py places frames by the gaps between them, with error feedback, and shifts the sound by 0.2 s.
- ffmpeg 8 or newer (for `gfxcapture`): set `FFMPEG` to its path if it isn't on PATH.
