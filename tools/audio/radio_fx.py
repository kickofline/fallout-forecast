"""Master dispatcher WAVs offline into the game's 22.05 kHz mono Vorbis bank.

Requires numpy, scipy, soundfile and pyloudnorm. Run with --reports <outside
repo> to save the listening reel, A/B pairs and decoded loudness measurements.
"""
from __future__ import annotations

import argparse
import csv
import math
import re
import shutil
import zlib
from pathlib import Path

import numpy as np
import pyloudnorm as pyln
import soundfile as sf
from scipy import signal

ROOT = Path(__file__).resolve().parents[2]
RATE = 22050
METER = pyln.Meter(RATE)
TARGET_LUFS = -16
TRUE_PEAK_DB = -1.4  # headroom for Vorbis reconstruction
REEL = (
    "run_intro_1", "wave1_advisory_2", "seek_cover_1", "cover_ok_1",
    "puddle_hint_2", "district_flavor_5", "district_flavor_7",
    "wave4_leak_1", "cumulus_spawn_2", "signal_lost_1", "signal_restored_1",
)


def samples(seconds: float) -> int:
    return round(seconds * RATE)


def db(value: float) -> float:
    return 10 ** (value / 20)


def band(audio: np.ndarray, low: float, high: float, order: int = 3) -> np.ndarray:
    sos = signal.butter(order, (low, high), btype="bandpass", fs=RATE, output="sos")
    return signal.sosfilt(sos, audio)


def rms_envelope(audio: np.ndarray, seconds: float) -> np.ndarray:
    weight = 1 - math.exp(-1 / samples(seconds))
    return np.sqrt(np.maximum(signal.lfilter([weight], [1, weight - 1], audio**2), 1e-10))


def fade(audio: np.ndarray, start: float, end: float) -> np.ndarray:
    if start:
        size = min(len(audio), samples(start))
        audio[:size] *= np.linspace(0, 1, size)
    if end:
        size = min(len(audio), samples(end))
        audio[-size:] *= np.linspace(1, 0, size)
    return audio


def clean_take(path: Path) -> np.ndarray:
    audio, rate = sf.read(path)
    if audio.ndim != 1:
        raise ValueError(f"Expected mono WAV: {path}")
    divisor = math.gcd(RATE, rate)
    audio = signal.resample_poly(audio, RATE // divisor, rate // divisor)
    active = np.flatnonzero(np.abs(audio) > np.max(np.abs(audio)) * db(-43))
    if not active.size:
        raise ValueError(f"Empty take: {path}")
    start = max(0, active[0] - samples(0.027))
    end = min(len(audio), active[-1] + samples(0.043))
    audio = fade(audio[start:end], 0.008, 0.014)

    # Duck the sibilant band only when it dominates the local speech energy.
    sibilants = band(audio, 3900, 8200)
    ratio = rms_envelope(sibilants, 0.012) / (0.005 + rms_envelope(audio, 0.025))
    audio -= sibilants * np.clip((ratio - 0.32) * 1.3, 0, 0.48)
    envelope = rms_envelope(audio, 0.048)
    return audio * (np.maximum(envelope, db(-20)) / db(-20)) ** -0.28


def noise(rng: np.random.Generator, duration: float, low=420, high=4300) -> np.ndarray:
    audio = band(rng.normal(size=samples(duration)), low, high, 2)
    return audio / np.sqrt(np.mean(audio**2))


def squelch(rng: np.random.Generator, opening: bool) -> np.ndarray:
    duration = 0.115 if opening else 0.162
    t = np.arange(samples(duration)) / RATE
    # Relay transient and a broadband hiss which dies as the receiver closes.
    hiss = noise(rng, duration) * np.exp(-t / (0.043 if opening else 0.050))
    relay = np.sin(2 * np.pi * 790 * t) * np.exp(-t / 0.004)
    if opening:
        delayed = np.maximum(t - 0.039, 0)
        relay += 0.66 * (t >= 0.039) * np.sin(2 * np.pi * 470 * delayed) * np.exp(-delayed / 0.007)
    return fade(0.052 * hiss + 0.16 * relay, 0.0015, 0.020)


def lightning(rng: np.random.Generator) -> np.ndarray:
    duration = 0.29
    t = np.arange(samples(duration)) / RATE
    bursts = np.exp(-t / 0.037)
    for center, width, gain in ((0.038, 0.016, 0.85), (0.105, 0.026, 0.56), (0.186, 0.032, 0.27)):
        bursts += gain * np.exp(-0.5 * ((t - center) / width) ** 2)
    return fade(np.tanh(0.21 * noise(rng, duration, 560, 4700) * bursts), 0.002, 0.04)


def master(clean: np.ndarray, row: dict, rng: np.random.Generator) -> np.ndarray:
    voice = band(clean, 300, 3400, 4)
    voice += 0.30 * band(voice, 1450, 2370, 1)
    envelope = rms_envelope(voice, 0.105)
    # Soft AGC caps makeup gain during pauses. Round/blend a little 9-bit grit
    # after soft clipping to mimic a narrow, slightly overloaded receiver.
    voice *= np.clip((0.073 / (envelope + 0.019)) ** 0.42, 0.53, 1.42)
    voice = np.tanh(2.1 * voice) / 1.63
    voice = 0.76 * voice + 0.24 * (np.round(voice * 255) / 255)

    bed = noise(rng, len(voice) / RATE) * rng.uniform(0.0034, 0.0057)
    t = np.arange(len(voice)) / RATE
    bed += 0.00115 * np.sin(2 * np.pi * 60 * t + rng.uniform(0, 2 * np.pi))
    if row["priority"] in ("story", "chatter") and len(t) > samples(2.4) and rng.random() < 0.48:
        start = rng.integers(samples(0.5), len(t) - samples(0.4))
        width = samples(rng.uniform(0.016, 0.038))
        voice[start:start + width] *= 1 - 0.64 * signal.windows.hann(width)
        bed[start:start + width] *= 6.0
    elif row["priority"] == "teaching" and rng.random() < 0.12:
        start = len(t) // 2
        width = samples(0.014)
        voice[start:start + width] *= 1 - 0.22 * signal.windows.hann(width)

    tail = squelch(rng, False)
    cut = re.search(r"\[cut ([0-9.]+)\]", row["actor_note"])
    if cut:
        end = round(len(voice) * float(cut[1]))
        voice = voice[:end]
        bed = bed[:end]
        width = samples(0.43)
        burst = noise(rng, 0.43)
        swell = np.linspace(0.005, 0.105, width)
        voice[-width:] *= np.linspace(1, 0.36, width)
        bed[-width:] += burst * swell
        # Open carrier takes over mid-word, then drops out completely.
        burst = noise(rng, 0.68)
        arc = np.exp(-np.arange(len(burst)) / samples(0.31))
        tail = fade(0.14 * burst * arc, 0.003, 0.037)
        fade(voice, 0, 0.0025)
    else:
        fade(voice, 0.012, 0.033)
    return np.concatenate((squelch(rng, True), voice + bed, tail))


def true_peak(audio: np.ndarray) -> float:
    return float(np.max(np.abs(signal.resample_poly(audio, 4, 1))))


def limit(audio: np.ndarray, ceiling: float) -> np.ndarray:
    # Soft knee leaves the relay and speech transients intact below the knee.
    knee = ceiling * 0.82
    excess = np.maximum(np.abs(audio) - knee, 0)
    return np.sign(audio) * (
        np.minimum(np.abs(audio), knee)
        + (ceiling - knee) * np.tanh(excess / (ceiling - knee))
    )


def write_ogg(path: Path, audio: np.ndarray, compression=0.76) -> None:
    with sf.SoundFile(path, "w", RATE, 1, format="OGG", subtype="VORBIS", compression_level=compression) as file:
        for start in range(0, len(audio), RATE):
            file.write(audio[start:start + RATE])


def normalize(audio: np.ndarray) -> np.ndarray:
    gain = db(TARGET_LUFS - METER.integrated_loudness(audio))
    ceiling = db(TRUE_PEAK_DB)
    for _ in range(3):
        mastered = limit(audio * gain, ceiling)
        gain *= db(TARGET_LUFS - METER.integrated_loudness(mastered))
    return mastered * min(1, ceiling / true_peak(mastered))


def render_take(path: Path, audio: np.ndarray) -> dict:
    mastered = normalize(audio)
    write_ogg(path, mastered)
    decoded, _ = sf.read(path)
    peak = true_peak(decoded)
    if peak > db(-1):
        write_ogg(path, mastered * db(-1.20) / peak)
        decoded, _ = sf.read(path)
        peak = true_peak(decoded)
    return {
        "file": path.name,
        "seconds": round(len(decoded) / RATE, 3),
        "lufs": round(METER.integrated_loudness(decoded), 2),
        "dbtp": round(20 * math.log10(peak), 2),
        "crest_db": round(20 * math.log10(peak / np.sqrt(np.mean(decoded**2))), 2),
        "bytes": path.stat().st_size,
    }


def render_effects(out: Path) -> None:
    rng = np.random.default_rng(5603)
    write_ogg(out / "squelch_in.ogg", squelch(rng, True))
    write_ogg(out / "squelch_out.ogg", squelch(rng, False))
    write_ogg(out / "lightning_crackle.ogg", lightning(rng))
    # Filter repeated noise and keep the middle period to avoid a loop seam.
    period = rng.normal(size=samples(1.2))
    bed = band(np.tile(period, 3), 510, 3800, 2)[len(period):2 * len(period)]
    t = np.arange(len(period)) / RATE
    write_ogg(out / "static_bed.ogg", 0.052 * bed + 0.003 * np.sin(2 * np.pi * 60 * t))


def reports(bank: Path, raw: Path, out: Path, metrics: list[dict]) -> None:
    out.mkdir(parents=True, exist_ok=True)
    with (out / "radio_metrics.csv").open("w", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=list(metrics[0]))
        writer.writeheader()
        writer.writerows(metrics)
    reel = []
    for name in REEL:
        radio, _ = sf.read(bank / f"{name}.ogg")
        clean = clean_take(raw / f"{name}.wav")
        sf.write(out / f"{name}_clean.wav", normalize(clean), RATE)
        shutil.copyfile(bank / f"{name}.ogg", out / f"{name}_radio.ogg")
        bed, _ = sf.read(bank / "static_bed.ogg")
        radio += np.resize(bed, len(radio)) * db(-11 if name.startswith("cumulus") else -20)
        if name == "cumulus_spawn_2":
            crack, _ = sf.read(bank / "lightning_crackle.ogg")
            channel = radio[samples(2.3):samples(2.3) + len(crack)]
            strength = np.exp(-np.arange(len(crack)) / samples(0.145))
            channel *= db(-23) + (1 - db(-23)) * (1 - strength)**2
            channel += crack * db(-3)
        reel.extend((radio, np.zeros(samples(0.56))))
    write_ogg(out / "sample_reel.ogg", np.concatenate(reel), compression=0.38)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--raw", required=True, type=Path)
    parser.add_argument("--out", default=ROOT / "assets/audio/dispatch", type=Path)
    parser.add_argument("--reports", type=Path)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    metrics = []
    with (ROOT / "tools/dispatch/script.csv").open(newline="", encoding="utf-8") as file:
        for row in csv.DictReader(file):
            name = f"{row['cue']}_{row['take']}"
            clean = clean_take(args.raw / f"{name}.wav")
            rng = np.random.default_rng(zlib.crc32(name.encode()))
            metrics.append(render_take(args.out / f"{name}.ogg", master(clean, row, rng)))
    render_effects(args.out)
    if args.reports:
        reports(args.out, args.raw, args.reports, metrics)
    size = sum(file.stat().st_size for file in args.out.glob("*.ogg"))
    print(f"{len(metrics)} takes, {sum(row['seconds'] for row in metrics):.1f}s, {size:,} bytes")


if __name__ == "__main__":
    main()
