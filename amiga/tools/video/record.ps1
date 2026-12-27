# record.ps1 -Seconds n -Out <path prefix> [-Adf build\game.adf] : run an .adf in WinUAE (cwd = the game's folder, with
# its a500.uae) and record only its window (Windows Graphics Capture, through ffmpeg 8's gfxcapture) and only its sound
# (proccap.exe: Windows process loopback, nothing else you're playing ends up in it).
# Writes <Out>_v.mkv (lossless) and <Out>.raw (48 kHz s16 stereo); video timestamps are wall clock minus the first audio
# sample. Then: python render.py <Out> out.mp4. Needs ffmpeg 8 (FFMPEG=path, or on PATH). Stops only what it started.
param([int]$Seconds = 20, [Parameter(Mandatory)][string]$Out, [string]$Adf = 'build\wasteroids.adf')
$T = Split-Path $MyInvocation.MyCommand.Path
$ff = if ($env:FFMPEG) { $env:FFMPEG } else { 'ffmpeg' }
if (-not (Test-Path "$T\proccap.exe")) {
  Add-Type -TypeDefinition (Get-Content "$T\proccap.cs" -Raw) -OutputAssembly "$T\proccap.exe" -OutputType ConsoleApplication
}
Remove-Item "$Out.raw", "$Out.raw.t", "$Out.raw.stop", "$Out`_v.mkv" -ErrorAction SilentlyContinue
$p = Start-Process -PassThru -FilePath "$T\..\winuae\winuae64.exe" -ArgumentList "-config=`"$PWD\a500.uae`" -s kickstart_rom_file=:AROS -s `"floppy0=$PWD\$Adf`""
$h = 0
for ($i = 0; $i -lt 50 -and $h -eq 0; $i++) { Start-Sleep -Milliseconds 200; $p.Refresh(); $h = [int64]$p.MainWindowHandle }
$a = Start-Process -PassThru -NoNewWindow -FilePath "$T\proccap.exe" -ArgumentList $p.Id, "`"$Out.raw`""
for ($i = 0; $i -lt 100 -and -not (Test-Path "$Out.raw.t"); $i++) { Start-Sleep -Milliseconds 100 }
$t0 = [int64](Get-Content "$Out.raw.t")
# max_framerate above the display's refresh: at 50 the cap drops frames against a 60/120 Hz desktop
$vf = "gfxcapture=hwnd=$($h):max_framerate=120:capture_cursor=0,hwdownload,format=bgra,setpts=(RTCTIME-$t0)/(TB*1000000)"
$v = Start-Process -PassThru -NoNewWindow -FilePath $ff -RedirectStandardError "$Out`_ff.log" -ArgumentList "-hide_banner -y -filter_complex `"$vf`" -t $Seconds -fps_mode passthrough -c:v libx264 -preset ultrafast -qp 0 -pix_fmt yuv444p `"$Out`_v.mkv`""
$v.WaitForExit()
New-Item -ItemType File "$Out.raw.stop" | Out-Null
$a.WaitForExit(5000) | Out-Null
Stop-Process -Id $p.Id -ErrorAction SilentlyContinue
"recorded $Seconds s: $Out`_v.mkv + $Out.raw"
