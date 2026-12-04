#!/usr/bin/env python3
"""Re-master the recorded thunder so it reads on every speaker.

The source (CC0, see assets/audio/CREDITS.md) is mostly sub-200 Hz rumble, which
phone and laptop speakers can't reproduce, so strikes vanished under rain and
music. This keeps the rumble but adds a broadband crack to the onset, lifts the
200 Hz-3 kHz body, compresses the decay so the roll stays present, and
normalises loudness.

  python tools/audio/master_thunder.py            # rewrites thunder.wav + thunder_web.wav in place
  python tools/audio/master_thunder.py --source X  # re-master from an original recording

Idempotent only from the original recording: keep a copy of the untouched
source outside the repo and pass it with --source when re-running.
"""

import argparse
import wave
from pathlib import Path

import numpy as np
from scipy import signal

SFX = Path(__file__).resolve().parents[2] / "assets/audio/sfx"


def read(path: Path) -> tuple[np.ndarray, int]:
    with wave.open(str(path)) as w:
        sr, ch, n = w.getframerate(), w.getnchannels(), w.getnframes()
        data = np.frombuffer(w.readframes(n), dtype=np.int16).astype(np.float64) / 32768.0
    return data.reshape(-1, ch), sr


def write(path: Path, x: np.ndarray, sr: int) -> None:
    x = np.clip(x, -1.0, 1.0)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(x.shape[1])
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes((x * 32767.0).astype("<i2").tobytes())


def sos(kind: str, freq, sr: int, order: int = 2):
    return signal.butter(order, freq, btype=kind, fs=sr, output="sos")


def peaking(x: np.ndarray, sr: int, f0: float, gain_db: float, q: float) -> np.ndarray:
    a = 10 ** (gain_db / 40.0)
    w0 = 2 * np.pi * f0 / sr
    alpha = np.sin(w0) / (2 * q)
    b = [1 + alpha * a, -2 * np.cos(w0), 1 - alpha * a]
    den = [1 + alpha / a, -2 * np.cos(w0), 1 - alpha / a]
    return signal.lfilter(b, den, x, axis=0)


def envelope(x: np.ndarray, sr: int, attack: float, release: float) -> np.ndarray:
    level = np.abs(x).max(axis=1)
    out = np.empty_like(level)
    a_att = np.exp(-1.0 / (attack * sr))
    a_rel = np.exp(-1.0 / (release * sr))
    e = 0.0
    for i, v in enumerate(level):
        coef = a_att if v > e else a_rel
        e = coef * e + (1 - coef) * v
        out[i] = e
    return out


def compress(x: np.ndarray, sr: int, threshold_db: float, ratio: float, attack=0.01, release=0.35) -> np.ndarray:
    env_db = 20 * np.log10(envelope(x, sr, attack, release) + 1e-9)
    over = np.maximum(env_db - threshold_db, 0.0)
    gain = 10 ** (-(over - over / ratio) / 20.0)
    return x * gain[:, None]


def crack(n: int, sr: int, seed: int) -> np.ndarray:
    """A short broadband lightning crack: filtered noise bursts with a sharp onset."""
    rng = np.random.default_rng(seed)
    t = np.arange(n) / sr
    noise = rng.standard_normal(n)
    # Two quick tearing bursts, then a crackle that thins out.
    env = np.exp(-t / 0.045) + 0.55 * np.exp(-np.maximum(t - 0.07, 0) / 0.12) * (t > 0.07)
    crackle = (rng.random(n) < 0.012 * np.exp(-t / 0.5)).astype(float) * rng.standard_normal(n) * 2.5
    x = noise * env + crackle
    x = signal.sosfilt(sos("bandpass", [700, 6500], sr, 2), x)
    return x / (np.abs(x).max() + 1e-9)


def loudness_db(x: np.ndarray, sr: int, seconds: float) -> float:
    """RMS of the first `seconds` with a rough K-style weighting (HP 120 Hz + presence)."""
    seg = x[: int(seconds * sr)]
    w = signal.sosfilt(sos("highpass", 120, sr, 2), seg, axis=0)
    w = peaking(w, sr, 2500, 3.0, 0.7)
    return 20 * np.log10(np.sqrt((w ** 2).mean()) + 1e-9)


def master(x: np.ndarray, sr: int, web: bool) -> np.ndarray:
    x = x - x.mean(axis=0)
    # Find the strike on the untouched recording (first point within 12 dB of the peak).
    env0 = envelope(x, sr, 0.002, 0.08)
    onset = int(np.argmax(env0 > 0.25 * env0.max()))
    # Body: keep the rumble but stop it dominating; lift what small speakers play.
    x = signal.sosfilt(sos("highpass", 45 if not web else 90, sr, 2), x, axis=0)
    x = peaking(x, sr, 120, -2.0 if not web else -5.0, 0.8)
    x = peaking(x, sr, 450, 4.0 if not web else 6.0, 0.9)
    x = peaking(x, sr, 1800, 2.5 if not web else 4.0, 0.8)
    # Mild harmonic saturation of the loud part only, blended in parallel, so the
    # roll gains audible overtones without lifting the noise floor.
    peak = np.abs(x).max()
    drive = 2.0
    sat = np.tanh(x / peak * drive) / np.tanh(drive) * peak
    x = 0.7 * x + 0.3 * sat
    # Parallel compression: a squashed copy under the dry signal holds the roll up
    # a few dB, while a gate keeps the pre-strike hiss and far tail quiet.
    squashed = compress(x, sr, threshold_db=20 * np.log10(peak) - 14.0, ratio=4.0, attack=0.005, release=0.4)
    x = x + 0.6 * squashed
    # Upward compression of the roll: in game the raw decay fell ~20 dB in 2.5 s
    # and sank under rain and score, so strikes read as a short pop. Halve the
    # decay (in dB) after the strike so the roll rumbles on for several seconds.
    env = envelope(x, sr, 0.02, 0.6)
    rel = np.clip(env / env.max(), 10 ** (-48 / 20.0), 1.0)
    lift = np.minimum(rel ** -0.5, 10 ** (12.0 / 20.0))
    lift[: max(0, onset)] = 1.0
    x *= lift[:, None]
    env = envelope(x, sr, 0.003, 0.25)
    floor = 10 ** (-40.0 / 20.0) * env.max()
    gate = np.clip((env - floor) / (3.0 * floor), 0.0, 1.0) ** 0.5
    x *= gate[:, None]
    # Crack on the strike: a broadband tear just ahead of the recording's transient.
    c = crack(int(0.9 * sr), sr, 87)
    start = max(0, onset - int(0.02 * sr))
    end = min(len(x), start + len(c))
    x[start:end] += (c[: end - start] * 0.5 * np.abs(x[start:end]).max())[:, None]
    # Loudness: the 3 s from the strike (crack + main roll) lands near -13 dB weighted.
    seg = x[start:]
    x *= 10 ** ((-13.0 - loudness_db(seg, sr, 3.0)) / 20.0)
    # True-ish peak ceiling at -1 dBFS with a soft limiter.
    ceiling = 10 ** (-1.0 / 20.0)
    x = np.tanh(x / ceiling) * ceiling
    # Short fade-out so the tail never clicks.
    fade = int(0.25 * sr)
    x[-fade:] *= np.linspace(1.0, 0.0, fade)[:, None]
    return x


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--source", type=Path, default=SFX / "thunder.wav")
    args = ap.parse_args()
    src, sr = read(args.source)
    stereo = src if src.shape[1] == 2 else np.repeat(src, 2, axis=1)
    write(SFX / "thunder.wav", master(stereo, sr, web=False), sr)
    mono = stereo.mean(axis=1, keepdims=True)
    write(SFX / "thunder_web.wav", master(mono, sr, web=True), sr)
    print("wrote thunder.wav and thunder_web.wav")


if __name__ == "__main__":
    main()
