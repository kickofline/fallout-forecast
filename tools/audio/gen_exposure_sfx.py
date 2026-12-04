"""Render Fallout Forecast's suit-exposure cues to 16-bit WAV.

Geiger tick, acid sizzle loop, puddle bubbling loop and the suit-seal relief
hiss heard when you step back under shelter. Run from the repository root
with NumPy installed:
    python tools/audio/gen_exposure_sfx.py
"""

import numpy as np

from gen_gun_sfx import SR, bandpass, env, finish, highpass, lowpass, t_axis, write


def loop_filtered(rng, seconds, low, high):
    """Band-limited noise that wraps seamlessly (filter two copies, keep the second)."""
    n = int(SR * seconds)
    doubled = np.tile(rng.standard_normal(n), 2)
    return bandpass(doubled, low, high)[n:]


def wrap_add(dst, src, at):
    """Add src into dst starting at sample `at`, wrapping around the loop seam."""
    idx = (np.arange(src.size) + at) % dst.size
    np.add.at(dst, idx, src)


def geiger_tick():
    rng = np.random.default_rng(801)
    t = t_axis(0.045)
    # A detector click: a hard edge into a tiny damped ring from the speaker cone.
    click = highpass(rng.standard_normal(t.size), 1800) * env(t, 0.0011)
    ring = np.sin(2 * np.pi * 2350 * t) * env(t, 0.004) * 0.55
    thump = np.sin(2 * np.pi * 380 * t) * env(t, 0.006) * 0.35
    return finish(click + ring + thump, drive=1.8, fade=0.01)


def acid_sizzle():
    rng = np.random.default_rng(802)
    seconds = 2.0
    n = int(SR * seconds)
    t = np.arange(n) / SR
    hiss = loop_filtered(rng, seconds, 2600, 9000)
    body = loop_filtered(rng, seconds, 700, 2400) * 0.35
    # Slow, loop-periodic swell so the bed breathes without an audible seam.
    swell = 0.78 + 0.14 * np.sin(2 * np.pi * t / seconds) + 0.08 * np.sin(2 * np.pi * 3 * t / seconds + 1.1)
    audio = (hiss + body) * swell
    # Crackle: short bright pops where drops land on the coated fabric.
    for _ in range(64):
        length = rng.integers(60, 260)
        pt = np.arange(length) / SR
        pop = highpass(rng.standard_normal(length), 3000) * np.exp(-pt / rng.uniform(0.0008, 0.0025))
        wrap_add(audio, pop * rng.uniform(0.6, 1.8), int(rng.integers(0, n)))
    return audio * (0.8 / np.max(np.abs(audio)))


def puddle_bubble():
    rng = np.random.default_rng(803)
    seconds = 2.4
    n = int(SR * seconds)
    bed = loop_filtered(rng, seconds, 300, 1600) * 0.22
    fizz = loop_filtered(rng, seconds, 3200, 8000) * 0.16
    audio = bed + fizz
    # Bubbles: each a short upward-chirping resonance (a Minnaert bubble popping).
    for _ in range(46):
        length = int(SR * rng.uniform(0.025, 0.07))
        bt = np.arange(length) / SR
        f0 = rng.uniform(320, 900)
        phase = 2 * np.pi * (f0 * bt + f0 * 2.2 * bt * bt / (length / SR))
        bubble = np.sin(phase) * np.exp(-bt / (length / SR * 0.35)) * np.minimum(1, bt / 0.002)
        wrap_add(audio, bubble * rng.uniform(0.35, 0.9), int(rng.integers(0, n)))
    return audio * (0.8 / np.max(np.abs(audio)))


def suit_seal():
    rng = np.random.default_rng(804)
    t = t_axis(0.72)
    noise = rng.standard_normal(t.size)
    # Rubber gasket seats (soft thunk), then the scrubber vents with a falling hiss.
    thunk = lowpass(noise, 260) * env(t, 0.03) * 1.6 + np.sin(2 * np.pi * 95 * t) * env(t, 0.05) * 0.6
    vent_env = np.clip((t - 0.035) / 0.05, 0, 1) * np.exp(-np.maximum(0, t - 0.08) / 0.2)
    hiss = bandpass(noise, 1800, 7000) * vent_env * 0.55
    air = bandpass(noise, 500, 1800) * vent_env * 0.25
    return finish(thunk + hiss + air, drive=1.2, fade=0.15)


if __name__ == "__main__":
    write("geiger_tick", geiger_tick())
    write("acid_sizzle", acid_sizzle())
    write("puddle_bubble", puddle_bubble())
    write("suit_seal", suit_seal())
