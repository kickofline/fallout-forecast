"""Render the first-run training cues as mono WAVs.

- eas_siren:     a 1987 emergency-broadcast break-in. A short Civil Defense
                 wail rises into the two-tone attention signal (853 Hz +
                 960 Hz), squeezed through an AM-radio band with tape flutter.
- radio_squelch: the dispatcher's key-up click and noise tail.
- decon_hiss:    a valve clunk and pressurized hiss from the decon shower.
"""

from array import array
from math import exp, pi, sin, tau
from pathlib import Path
from random import Random
from sys import byteorder
import wave


SAMPLE_RATE = 22050
OUT_DIR = Path(__file__).resolve().parents[2] / "assets" / "audio" / "sfx"


class OnePole:
    """First-order low-pass; high-pass is input minus the low-pass."""

    def __init__(self, cutoff):
        self.a = 1.0 - exp(-tau * cutoff / SAMPLE_RATE)
        self.y = 0.0

    def low(self, x):
        self.y += self.a * (x - self.y)
        return self.y

    def high(self, x):
        return x - self.low(x)


def band(samples, low_cut, high_cut, passes=2):
    out = list(samples)
    for _ in range(passes):
        hp = OnePole(low_cut)
        lp = OnePole(high_cut)
        out = [lp.low(hp.high(x)) for x in out]
    return out


def normalize(samples, peak):
    top = max(abs(x) for x in samples) or 1.0
    return [x * peak / top for x in samples]


def write(name, samples):
    pcm = array("h", (round(32767 * max(-1.0, min(1.0, x))) for x in samples))
    if byteorder != "little":
        pcm.byteswap()
    with wave.open(str(OUT_DIR / f"{name}.wav"), "wb") as stream:
        stream.setparams((1, 2, SAMPLE_RATE, 0, "NONE", "not compressed"))
        stream.writeframes(pcm.tobytes())


def eas_siren():
    length = 3.0
    count = round(length * SAMPLE_RATE)
    noise = Random(1987)
    wail_end = 0.85
    out = []
    p_wail = p_a = p_b = 0.0
    for i in range(count):
        t = i / SAMPLE_RATE
        flutter = 1.0 + 0.004 * sin(tau * 5.3 * t) + 0.002 * sin(tau * 0.7 * t)
        if t < wail_end:
            # Rotor siren spinning up: a rounded, buzzy rise.
            u = t / wail_end
            freq = 360.0 + 560.0 * (1.0 - (1.0 - u) ** 2)
            p_wail += tau * freq * flutter / SAMPLE_RATE
            s = sin(p_wail) + 0.35 * sin(2 * p_wail) + 0.18 * sin(3 * p_wail)
            env = min(1.0, t / 0.05) * (1.0 if t < wail_end - 0.06 else (wail_end - t) / 0.06)
            x = 0.55 * s * env
        else:
            # EAS attention signal: 853 + 960 Hz together, slightly clipped.
            u = t - wail_end
            p_a += tau * 853.0 * flutter / SAMPLE_RATE
            p_b += tau * 960.0 * flutter / SAMPLE_RATE
            s = sin(p_a) + sin(p_b)
            s = max(-1.3, min(1.3, s * 0.9))
            env = min(1.0, u / 0.02) * min(1.0, (length - t) / 0.18)
            x = 0.5 * s * env
        # Carrier hiss and a little mains hum under the whole break-in.
        x += 0.035 * noise.uniform(-1.0, 1.0) + 0.02 * sin(tau * 60.0 * t)
        out.append(x)
    out = band(out, 280.0, 3400.0)
    # Gentle AM-radio saturation.
    out = [x / (1.0 + abs(x) * 0.6) for x in normalize(out, 1.0)]
    return normalize(out, 0.84)


def radio_squelch():
    length = 0.26
    count = round(length * SAMPLE_RATE)
    noise = Random(311)
    out = []
    for i in range(count):
        t = i / SAMPLE_RATE
        click = 0.9 * exp(-t / 0.0025) * (1.0 if i % 2 == 0 else -0.6)
        burst = noise.uniform(-1.0, 1.0) * (0.55 * exp(-t / 0.06) if t < 0.2 else 0.0)
        tail = 0.0
        if 0.17 < t < 0.2:
            # Key-up chirp as the carrier drops.
            tail = 0.4 * sin(tau * 1250.0 * (t - 0.17)) * (0.2 - t) / 0.03
        out.append(click + burst + tail)
    out = band(out, 450.0, 3800.0, 1)
    fade = round(0.02 * SAMPLE_RATE)
    for i in range(fade):
        out[-1 - i] *= i / fade
    return normalize(out, 0.78)


def decon_hiss():
    length = 0.9
    count = round(length * SAMPLE_RATE)
    noise = Random(5150)
    out = []
    for i in range(count):
        t = i / SAMPLE_RATE
        # Valve clunk: a damped low thump at the start.
        clunk = 0.8 * sin(tau * 95.0 * t) * exp(-t / 0.035)
        attack = min(1.0, max(0.0, t - 0.03) / 0.05)
        release = min(1.0, (length - t) / 0.45)
        hiss = noise.uniform(-1.0, 1.0) * attack * release * (0.75 + 0.25 * sin(tau * 13.0 * t))
        out.append((clunk, hiss))
    hiss_only = band([h for _, h in out], 2200.0, 9000.0, 2)
    mixed = [c + 1.6 * h for (c, _), h in zip(out, hiss_only)]
    return normalize(mixed, 0.8)


def main():
    write("eas_siren", eas_siren())
    write("radio_squelch", radio_squelch())
    write("decon_hiss", decon_hiss())


if __name__ == "__main__":
    main()
