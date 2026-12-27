# render.py <prefix> <out.mp4> : a run recorded by record.ps1 (prefix_v.mkv + prefix.raw) as a clean 49.92 fps video:
# distinct frames only (the desktop repeats them), each held for as many PAL frames as it was on screen (by the gaps,
# with error feedback: the capture's stamps jitter, so the picture keeps time with the sound without trusting any one),
# from the title's first frame to the ending's last, 2x sharp pixels on 1920x1080.
# The cut points and crop suit Wasteroids' -DDEMO run in WinUAE's default window; change them for anything else.
import os, re, subprocess, sys, numpy as np
FF = os.environ.get('FFMPEG', 'ffmpeg')
pre, out = sys.argv[1], sys.argv[2]
AV = 0.20                       # the capture stamps frames this late (memo squelch vs its first frame)
RATE = 49.92
P = 1 / RATE
W, H = 640, 512
DEDUP = 'crop=640:512:60:34,mpdecimate=hi=0:lo=0:frac=0'   # the game's 320x256 at 2x in the window; exact repeats out
log = subprocess.run([FF, '-hide_banner', '-i', pre + '_v.mkv', '-vf', DEDUP + ',showinfo', '-f', 'null', '-'],
                     capture_output=True, text=True).stderr
t = np.array([float(m) for m in re.findall(r'pts_time:([\d.]+)', log)])

dec = subprocess.Popen([FF, '-v', 'error', '-i', pre + '_v.mkv', '-vf', DEDUP,
                        '-fps_mode', 'passthrough', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'], stdout=subprocess.PIPE)
def frames():
    while True:
        b = dec.stdout.read(W * H * 3)
        if len(b) < W * H * 3: return
        yield b

# cut points: the title's first frame (first bright frame after 5 s) and the ending's last (last frame before
# the black after the cafeteria): found on a cheap pass over the brightness
small = subprocess.run([FF, '-v', 'error', '-i', pre + '_v.mkv', '-vf', DEDUP + ',scale=64:51:flags=area',
                        '-fps_mode', 'passthrough', '-f', 'rawvideo', '-pix_fmt', 'gray', '-'], capture_output=True).stdout
g = np.frombuffer(small, np.uint8).reshape(-1, 51, 64).astype(float)
bright = g.mean((1, 2))
i0 = next(i for i in range(len(t)) if t[i] > 5 and bright[i] > 20)
top = g[:, 2:20].mean((1, 2)); pan = g[:, 30:50].mean((1, 2))
# the ending: picture on top (bright), panel with text; it's the last such page before 290 s
end_pages = [i for i in range(len(t)) if top[i] > 25 and 14 < pan[i] < 40 and t[i] > 200]
i1 = end_pages[-1] if end_pages else len(t) - 1
# step past the ending until the screen goes black
while i1 + 1 < len(t) and bright[i1 + 1] > 5: i1 += 1
T0, T1 = t[i0], t[i1] + 1.0      # hold the last picture a second
print('cut %.3f .. %.3f (frames %d..%d)' % (T0, T1, i0, i1))

dur_guess = T1 - T0
enc = subprocess.Popen([FF, '-v', 'error', '-y',
    '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-s', '%dx%d' % (W, H), '-r', '1248/25', '-i', '-',
    '-f', 's16le', '-ar', '48000', '-ac', '2', '-ss', '%.4f' % (T0 - AV), '-t', '%.4f' % dur_guess, '-i', pre + '.raw',
    '-filter_complex', '[0:v]scale=1280:1024:flags=neighbor,pad=1920:1080:320:28:black,fade=in:st=0:d=0.6,fade=out:st=%.3f:d=1.2,format=yuv420p[v];'
                       '[1:a]afade=in:st=0:d=0.3,afade=out:st=%.3f:d=1.2[a]' % (dur_guess - 1.2, dur_guess - 1.2),
    '-map', '[v]', '-map', '[a]', '-c:v', 'libx264', '-preset', 'slow', '-crf', '16', '-tune', 'animation',
    '-c:a', 'aac', '-b:a', '192k', '-shortest', '-movflags', '+faststart', out], stdin=subprocess.PIPE)

err = 0.0; slots = 0; prev = None; prev_t = None; hist = {}
for i, b in enumerate(frames()):
    if i < i0: continue
    ti = t[i] if i <= i1 else None
    if prev is not None:
        if ti is None:                            # past the cut: the last picture fills to T1
            k = max(1, round((T1 - prev_t) / P))
        else:
            gap = (ti - prev_t) / P
            k = max(1, round(gap + err)); err += gap - k
        hist[k] = hist.get(k, 0) + 1
        for _ in range(k): enc.stdin.write(prev)
        slots += k
    if ti is None: break
    prev, prev_t = b, ti
dec.kill()
enc.stdin.close(); enc.wait()
print('slots %d = %.2f s (cut %.2f s), err %.2f, holds %s' % (slots, slots * P, T1 - T0, err, dict(sorted(hist.items())[:8])))
