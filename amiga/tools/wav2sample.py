"""wav2sample.py: a WAV file -> a Paula sound sample (signed 8-bit), ready to incbin.

Paula, the Amiga's sound chip, plays four channels of 8-bit samples straight from chip RAM by
DMA. A channel is given where the sample starts, its length in words (two samples a word), a
volume (0-64) and a PERIOD: how many colour clocks each sample lasts. On a PAL Amiga the colour
clock is 3,546,895 Hz, so a sample rate of R needs a period of 3546895 / R. The period can't go
under 124 (about 28,600 samples a second): DMA can't fetch faster.

The WAV can be anything Python's wave module reads (8/16/24/32-bit PCM, mono or stereo, any
rate). It is mixed to mono, resampled to the rate the period gives exactly, optionally
normalised so its loudest point uses the whole 8 bits, turned into signed bytes and padded to
an even length (a whole number of words).

Output:
    <out>.bin    the sample: signed bytes, even length
    <out>.i      <SYM>_LEN (the length in words, for AUDxLEN), <SYM>_PER (the period, for
                 AUDxPER), <SYM>_RATE (samples a second, for information)

    python wav2sample.py shot.wav -o gen/shot --sym SHOT [--rate 11025] [--normalise]
"""
import argparse
import sys
import wave

import numpy as np

PAL_CLOCK = 3546895
MIN_PERIOD = 124


def read_wav(path):
    """(samples as floats -1..1, mono, rate)."""
    with wave.open(path, "rb") as w:
        ch, width, rate, n = w.getnchannels(), w.getsampwidth(), w.getframerate(), w.getnframes()
        raw = w.readframes(n)
    if width == 1:                                   # 8-bit WAVs are unsigned
        x = (np.frombuffer(raw, np.uint8).astype(np.float64) - 128) / 128
    elif width == 2:
        x = np.frombuffer(raw, "<i2").astype(np.float64) / 32768
    elif width == 3:
        b = np.frombuffer(raw, np.uint8).reshape(-1, 3).astype(np.int32)
        v = b[:, 0] | (b[:, 1] << 8) | (b[:, 2] << 16)
        x = np.where(v >= 1 << 23, v - (1 << 24), v).astype(np.float64) / (1 << 23)
    elif width == 4:
        x = np.frombuffer(raw, "<i4").astype(np.float64) / (1 << 31)
    else:
        sys.exit(f"{path}: {width * 8}-bit samples aren't PCM this tool reads")
    return x.reshape(-1, ch).mean(axis=1), rate


def resample(x, src, dst):
    """Linear interpolation, after a simple low-pass when going down (so highs don't fold back
    as whistles: a box filter as wide as one output sample)."""
    if src == dst or len(x) == 0:
        return x
    if dst < src:
        k = max(1, int(round(src / dst)))
        x = np.convolve(x, np.ones(k) / k, mode="same")
    n = max(1, int(round(len(x) * dst / src)))
    return np.interp(np.arange(n) * (src / dst), np.arange(len(x)), x)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("wav")
    ap.add_argument("-o", "--out", required=True, help="output path without extension")
    ap.add_argument("--sym", required=True, help="name for the assembler symbols, e.g. SHOT")
    ap.add_argument("--rate", type=float, default=11025, help="samples a second to aim for (default 11025)")
    ap.add_argument("--normalise", action="store_true", help="make the loudest point full scale")
    a = ap.parse_args()

    period = int(round(PAL_CLOCK / a.rate))
    if period < MIN_PERIOD:
        sys.exit(f"--rate {a.rate:g} is too fast: the period would be {period}, under {MIN_PERIOD}")
    rate = PAL_CLOCK / period                        # the rate Paula will really play at
    x, src = read_wav(a.wav)
    x = resample(x, src, rate)
    if a.normalise and np.abs(x).max() > 0:
        x = x / np.abs(x).max()
    s = np.clip(np.round(x * 127), -128, 127).astype(np.int8)
    if len(s) % 2:
        s = np.append(s, np.int8(0))
    if len(s) < 2:
        sys.exit(f"{a.wav}: no sound in it")
    words = len(s) // 2
    if words > 65535:
        sys.exit(f"{a.wav}: {words} words is longer than one AUDxLEN (65535) can play")

    with open(a.out + ".bin", "wb") as f:
        f.write(s.tobytes())
    with open(a.out + ".i", "w") as f:
        f.write(f"; made by wav2sample.py from {a.wav}\n")
        f.write(f"{a.sym}_LEN = {words}\n{a.sym}_PER = {period}\n{a.sym}_RATE = {int(round(rate))}\n")
    print(f"{a.wav}: {len(s):,} bytes, {len(s) / rate:.2f} s at {rate:.0f} Hz (period {period})")


if __name__ == "__main__":
    main()
