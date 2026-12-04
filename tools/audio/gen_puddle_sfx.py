"""Render the acid-puddle hiss loop as a mono WAV.

A seamless 3 s loop: band-limited fizz (white noise through a gentle
high-pass/low-pass pair), slow surges in the fizz level, and small bubble
pops (short rising sine blips). The first and last 0.25 s are crossfaded so
it loops without a click. Writes assets/audio/sfx/puddle_hiss.wav.
"""

from array import array
from math import cos, exp, pi, sin, tau
from pathlib import Path
from random import Random
from sys import byteorder
import wave

SAMPLE_RATE = 22050
LENGTH = 3.0
FADE = 0.25
OUT = Path(__file__).resolve().parents[2] / "assets" / "audio" / "sfx" / "puddle_hiss.wav"


def render():
    rng = Random(4511)
    total = round((LENGTH + FADE) * SAMPLE_RATE)
    out = [0.0] * total
    # Fizz: one-pole low-pass at ~6 kHz minus a one-pole low-pass at ~900 Hz.
    lp_hi = lp_lo = 0.0
    a_hi = 1.0 - exp(-tau * 6000.0 / SAMPLE_RATE)
    a_lo = 1.0 - exp(-tau * 900.0 / SAMPLE_RATE)
    for i in range(total):
        t = i / SAMPLE_RATE
        n = rng.uniform(-1.0, 1.0)
        lp_hi += a_hi * (n - lp_hi)
        lp_lo += a_lo * (n - lp_lo)
        fizz = lp_hi - lp_lo
        # Surges with a period that fits the loop (1.5 s and 0.75 s).
        surge = 0.62 + 0.22 * sin(tau * t / 1.5) + 0.16 * sin(tau * t / 0.75 + 1.3)
        crackle = 1.0 + (2.2 if rng.random() < 0.0016 else 0.0)
        out[i] = 0.30 * fizz * surge * crackle
    # Bubble pops.
    for _ in range(26):
        start = rng.uniform(0.0, LENGTH)
        length = rng.uniform(0.018, 0.05)
        f0 = rng.uniform(380.0, 900.0)
        f1 = f0 * rng.uniform(1.6, 2.6)
        gain = rng.uniform(0.10, 0.24)
        phase = 0.0
        offset = round(start * SAMPLE_RATE)
        for j in range(round(length * SAMPLE_RATE)):
            t = j / SAMPLE_RATE
            phase += tau * (f0 + (f1 - f0) * t / length) / SAMPLE_RATE
            env = min(t / 0.002, 1.0) * exp(-t / (length * 0.35))
            k = offset + j
            if k < total:
                out[k] += gain * env * sin(phase)
    # Fold the tail over the head so the loop is seamless.
    loop = round(LENGTH * SAMPLE_RATE)
    fade = round(FADE * SAMPLE_RATE)
    for j in range(fade):
        w = 0.5 - 0.5 * cos(pi * j / fade)
        out[j] = out[j] * w + out[loop + j] * (1.0 - w)
    out = out[:loop]
    peak = max(abs(v) for v in out) or 1.0
    scale = 0.7 / peak
    pcm = array("h", (round(32767 * max(-1.0, min(1.0, v * scale))) for v in out))
    if byteorder != "little":
        pcm.byteswap()
    return pcm.tobytes()


def main():
    with wave.open(str(OUT), "wb") as stream:
        stream.setparams((1, 2, SAMPLE_RATE, 0, "NONE", "not compressed"))
        stream.writeframes(render())


if __name__ == "__main__":
    main()
