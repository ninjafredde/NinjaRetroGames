"""sfx.py: the game's first sound effects, made by a few lines of maths -> art/sounds/*.wav.

Placeholders, like the hand-drawn art was: any WAV can replace one (a recording, a library
sound, one from NinjaCrew's Sounds) and the build turns it into a Paula sample the same way
(../tools/wav2sample.py). Run this only to make them again; the build doesn't.

    shot.wav     a falling square-wave "pew"
    split.wav    a big rock cracking in two: a short crunch
    boom.wav     a small rock blowing up
    crash.wav    the ship exploding: long and low
    squelch.wav  a radio click and hiss: the captain's channel opening (each new wave)

The explosions are sample-and-hold noise: a new random level every so often, held until the
next. The hold grows as the sound dies, so the noise falls in pitch, the old arcade boom.

    python tools/sfx.py [--out art/sounds]
"""
import argparse
import wave
from pathlib import Path

import numpy as np

RATE = 22050
rng = np.random.default_rng(1985)


def t_of(seconds):
    return np.arange(int(RATE * seconds)) / RATE


def held_noise(seconds, hz_from, hz_to):
    """Sample-and-hold noise whose new-level rate slides from hz_from to hz_to (exponentially)."""
    t = t_of(seconds)
    hz = hz_from * (hz_to / hz_from) ** (t / seconds)
    steps = np.floor(np.cumsum(hz / RATE)).astype(int)
    levels = rng.uniform(-1, 1, steps[-1] + 1)
    return levels[steps]


def decay(seconds, power=1.0, attack=0.004):
    t = t_of(seconds)
    env = (1 - t / seconds) ** power
    return env * np.clip(t / attack, 0, 1)


def shot():
    s = 0.11
    t = t_of(s)
    hz = 1700 * (260 / 1700) ** (t / s)                  # 1700 Hz falling to 260 Hz
    phase = np.cumsum(hz / RATE)
    square = np.where(phase % 1 < 0.5, 1.0, -1.0)
    return square * decay(s, 1.6) * 0.9


def split():
    s = 0.22
    return held_noise(s, 5000, 700) * decay(s, 1.8)


def boom():
    s = 0.40
    return held_noise(s, 3000, 260) * decay(s, 1.4)


def crash():
    s = 1.10
    t = t_of(s)
    rumble = np.sin(2 * np.pi * 55 * (1 - 0.4 * t / s) * t) * 0.35
    return (held_noise(s, 1800, 110) * 0.8 + rumble) * decay(s, 1.2)


def squelch():
    click = np.zeros(int(RATE * 0.01))
    click[:30] = np.linspace(1, -1, 30)                  # the key going down
    s = 0.24
    hiss = rng.uniform(-1, 1, int(RATE * s))
    hiss = hiss - np.convolve(hiss, np.ones(6) / 6, mode="same")   # thin and hissy: lows taken out
    env = np.ones(len(hiss)) * 0.7
    tail = int(RATE * 0.06)
    env[-tail:] *= np.linspace(1, 0, tail)
    return np.concatenate([click, hiss * env])


def write(path, x):
    x = np.clip(x, -1, 1)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes((x * 32767).astype("<i2").tobytes())
    print(f"{path}: {len(x) / RATE:.2f} s")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", default=str(Path(__file__).resolve().parents[1] / "art" / "sounds"))
    a = ap.parse_args()
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    for make in (shot, split, boom, crash, squelch):
        write(out / f"{make.__name__}.wav", make())


if __name__ == "__main__":
    main()
