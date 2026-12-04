"""Master dispatcher WAVs offline into the game's 16 kHz mono Vorbis bank.

The chain is band-limited to ~380-2850 Hz, so 16 kHz loses nothing audible and
keeps the web download small.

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
RATE = 16000
METER = pyln.Meter(RATE)
TARGET_LUFS = -16.2
TRUE_PEAK_DB = -1.6  # headroom for Vorbis reconstruction
# Listening reel (~75 s): (take, storm 0-1, lightning breakup at seconds or None, gap after).
REEL = (
    ("run_intro_8", 0.0, None, 0.55),
    ("district_flavor_14", 0.0, None, 0.55),
    ("enemy_sleet_1", 0.45, None, 0.50),
    ("mut_swarm_1", 0.35, None, 0.55),
    ("low_health_1", 0.65, None, 0.45),
    ("calm_chatter_3", 0.0, None, 0.55),
    ("wave4_leak_1", 0.55, None, 0.60),
    ("acid_storm_1", 0.90, 1.80, 0.50),
    ("signal_lost_1", 1.0, None, 1.25),
    ("signal_restored_1", 0.0, None, 0.65),
    ("run_lost_1", 0.15, None, 0.0),
)


def samples(seconds: float) -> int:
    return round(seconds * RATE)


def db(value: float) -> float:
    return 10 ** (value / 20)


def band(audio: np.ndarray, low: float, high: float, order: int = 3) -> np.ndarray:
    sos = signal.butter(order, (low, high), btype="bandpass", fs=RATE, output="sos")
    return signal.sosfilt(sos, audio)


def peak_eq(audio: np.ndarray, freq: float, gain_db: float, q: float) -> np.ndarray:
    """RBJ peaking biquad EQ at RATE."""
    a = 10 ** (gain_db / 40.0)
    w0 = 2.0 * math.pi * freq / RATE
    alpha = math.sin(w0) / (2.0 * q)
    b0 = 1.0 + alpha * a
    b1 = -2.0 * math.cos(w0)
    b2 = 1.0 - alpha * a
    a0 = 1.0 + alpha / a
    a1 = -2.0 * math.cos(w0)
    a2 = 1.0 - alpha / a
    sos = np.array([[b0 / a0, b1 / a0, b2 / a0, 1.0, a1 / a0, a2 / a0]])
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
    sibilants = band(audio, 3900, 7600)
    ratio = rms_envelope(sibilants, 0.012) / (0.005 + rms_envelope(audio, 0.025))
    audio -= sibilants * np.clip((ratio - 0.32) * 1.3, 0, 0.48)
    envelope = rms_envelope(audio, 0.048)
    return audio * (np.maximum(envelope, db(-20)) / db(-20)) ** -0.28


def noise(rng: np.random.Generator, duration: float, low=340, high=3450, order=3) -> np.ndarray:
    audio = band(rng.normal(size=samples(duration)), low, high, order)
    return audio / np.sqrt(np.mean(audio**2))


def squelch(rng: np.random.Generator, opening: bool) -> np.ndarray:
    if opening:
        # Unmistakable 1987 Civil Defense desk-mic PTT kerchunk: tactile switch click,
        # punchy VHF carrier-open hiss rush, and repeater relay thump.
        duration = 0.135
        t = np.arange(samples(duration)) / RATE
        hiss = noise(rng, duration, 420, 2950, 4) * (0.28 + 0.72 * np.exp(-t / 0.044))
        click = (
            np.sin(2 * np.pi * 1850 * t) * np.exp(-t / 0.0028)
            + 0.85 * np.sin(2 * np.pi * 640 * t) * np.exp(-t / 0.0042)
        )
        delayed = np.maximum(t - 0.034, 0.0)
        settle = (t >= 0.034) * (
            0.78 * np.sin(2 * np.pi * 490 * delayed) * np.exp(-delayed / 0.0068)
            + 0.52 * np.sin(2 * np.pi * 1180 * delayed) * np.exp(-delayed / 0.0040)
        )
        return fade(0.145 * hiss + 0.24 * (click + settle), 0.001, 0.014)

    # Classic VHF FM squelch tail: brief open-carrier crash before receiver gate clamps shut.
    duration = 0.185
    t = np.arange(samples(duration)) / RATE
    gate = np.where(t < 0.096, 0.78 + 0.42 * (t / 0.096), np.exp(-(t - 0.096) / 0.0048))
    hiss = noise(rng, duration, 420, 2950, 4) * gate
    snap_t = np.maximum(t - 0.096, 0.0)
    snap = (t >= 0.096) * (
        1.05 * np.sin(2 * np.pi * 1140 * snap_t) * np.exp(-snap_t / 0.0032)
        + 0.80 * np.sin(2 * np.pi * 440 * snap_t) * np.exp(-snap_t / 0.0050)
    )
    return fade(0.155 * hiss + 0.21 * snap, 0.002, 0.012)


def lightning(rng: np.random.Generator) -> np.ndarray:
    duration = 0.29
    t = np.arange(samples(duration)) / RATE
    bursts = np.exp(-t / 0.035)
    for center, width, gain in ((0.036, 0.014, 0.90), (0.102, 0.024, 0.60), (0.184, 0.030, 0.30)):
        bursts += gain * np.exp(-0.5 * ((t - center) / width) ** 2)
    raw = np.tanh(0.28 * noise(rng, duration, 420, 3100, 3) * bursts)
    return fade(band(raw, 400, 3000, 4), 0.002, 0.038)


def master(clean: np.ndarray, row: dict, rng: np.random.Generator) -> np.ndarray:
    # Steep 1987 VHF/CB handset bandpass (380-2850 Hz) + carbon-mic nasal midrange resonance.
    voice = band(clean, 380, 2850, 5)
    voice = peak_eq(voice, 480.0, -3.5, 1.0)
    voice = peak_eq(voice, 1450.0, 5.5, 1.55)
    voice = peak_eq(voice, 2150.0, 4.5, 1.35)

    # Stronger transceiver AGC/compander pumping keeps consonants hot and radio-forward.
    envelope = rms_envelope(voice, 0.032)
    agc_gain = np.clip((0.092 / (envelope + 0.011)) ** 0.72, 0.35, 2.55)
    voice = voice * agc_gain

    # Gritty asymmetric transistor/RF overdrive + subtle receiver grit & stormy-air flutter,
    # then steep 6th-order post-IF bandpass (400-2800 Hz) so all harmonics stay strictly in-band.
    voice = np.tanh(3.4 * voice + 0.18 * voice * voice) / 1.55
    voice = 0.76 * voice + 0.24 * (np.round(voice * 150) / 150)
    t = np.arange(len(voice)) / RATE
    flutter = 1.0 + 0.04 * np.sin(2 * np.pi * rng.uniform(3.8, 7.5) * t + rng.uniform(0, 2 * np.pi))
    voice = band(voice * flutter, 400, 2800, 6)
    voice = peak_eq(voice, 1750.0, 1.8, 1.6)

    # Audible band-limited static floor. It pumps up in pauses as the AGC opens and
    # fades slowly like a weak carrier, never loud enough to mask a consonant.
    pause_lift = 0.55 + 0.45 * np.clip(agc_gain / 2.2, 0.0, 1.0)
    fading = signal.sosfiltfilt(signal.butter(2, 1.6, fs=RATE, output="sos"), rng.normal(size=len(t)))
    fading = 1.0 + 0.2 * fading / max(float(np.std(fading)), 1e-9)
    bed = noise(rng, len(voice) / RATE, 420, 2950, 4) * rng.uniform(0.019, 0.025)
    bed *= pause_lift * np.clip(fading, 0.55, 1.45)
    phase = rng.uniform(0, 2 * np.pi)
    bed += 0.0016 * np.sin(2 * np.pi * 60 * t + phase) + 0.0012 * np.sin(2 * np.pi * 180 * t + 3 * phase)
    # Carrier texture: a drifting heterodyne whine plus sparse receiver crackle ticks.
    carrier_hz = rng.uniform(1680.0, 2060.0)
    drift = 1.6 * np.sin(2 * np.pi * rng.uniform(0.4, 1.2) * t)
    carrier_level = 0.0024 if row["priority"] in ("story", "chatter") else 0.0016
    bed += carrier_level * np.sin(2 * np.pi * carrier_hz * t + drift + phase)
    ticks = np.zeros(len(t))
    count = rng.poisson(7.0 * len(t) / RATE)
    ticks[rng.integers(0, len(t), count)] = rng.choice((-1.0, 1.0), count) * rng.uniform(0.05, 0.16, count)
    bed += band(ticks, 600, 2900, 2)

    # Occasional atmospheric squelch chatter / static pops without sacrificing intelligibility.
    if row["priority"] in ("story", "chatter") and len(t) > samples(2.0) and rng.random() < 0.68:
        hits = 2 if len(t) > samples(5.5) and rng.random() < 0.45 else 1
        for _ in range(hits):
            start = rng.integers(samples(0.45), len(t) - samples(0.45))
            width = samples(rng.uniform(0.016, 0.034))
            voice[start:start + width] *= 1 - rng.uniform(0.45, 0.68) * signal.windows.hann(width)
            bed[start:start + width] *= rng.uniform(4.2, 6.2)
    elif row["priority"] == "critical" and len(t) > samples(2.0) and rng.random() < 0.45:
        start = rng.integers(samples(0.5), len(t) - samples(0.4))
        width = samples(rng.uniform(0.014, 0.022))
        voice[start:start + width] *= 1 - 0.25 * signal.windows.hann(width)
        bed[start:start + width] *= 3.8
    elif row["priority"] == "teaching" and len(t) > samples(1.8) and rng.random() < 0.25:
        start = len(t) // 2
        width = samples(0.014)
        voice[start:start + width] *= 1 - 0.18 * signal.windows.hann(width)
        bed[start:start + width] *= 3.0

    tail = squelch(rng, False)
    # [cut] means gen_tts already stopped the take mid-word; [cut 0.84] is a fraction.
    cut = re.search(r"\[cut(?: ([0-9.]+))?\]", row["actor_note"])
    if cut:
        end = round(len(voice) * float(cut[1] or 1.0))
        voice = voice[:end]
        bed = bed[:end]
        width = min(len(voice), samples(0.46))
        burst = noise(rng, (width + 4) / RATE, 420, 2950, 4)[:width]
        swell = np.linspace(0.012, 0.165, width)
        voice[-width:] *= np.linspace(1, 0.28, width)
        bed[-width:] += burst * swell
        # Open VHF carrier takes over mid-word, then snaps out cleanly.
        burst = noise(rng, 0.72, 420, 2950, 4)
        arc = np.exp(-np.arange(len(burst)) / samples(0.32))
        tail = fade(0.19 * burst * arc, 0.002, 0.030)
        fade(voice, 0, 0.0025)
    else:
        fade(voice, 0.008, 0.024)
    return np.concatenate((squelch(rng, True), voice + bed, tail))


def true_peak(audio: np.ndarray) -> float:
    return float(np.max(np.abs(signal.resample_poly(audio, 4, 1))))


def limit(audio: np.ndarray, ceiling: float) -> np.ndarray:
    # Soft knee leaves the relay and speech transients intact below the knee.
    knee = ceiling * 0.78
    excess = np.maximum(np.abs(audio) - knee, 0)
    return np.sign(audio) * (
        np.minimum(np.abs(audio), knee)
        + (ceiling - knee) * np.tanh(excess / (ceiling - knee))
    )


def write_ogg(path: Path, audio: np.ndarray, compression=0.89) -> None:
    with sf.SoundFile(path, "w", RATE, 1, format="OGG", subtype="VORBIS", compression_level=compression) as file:
        for start in range(0, len(audio), RATE):
            file.write(audio[start:start + RATE])


def normalize(audio: np.ndarray) -> np.ndarray:
    gain = db(TARGET_LUFS - METER.integrated_loudness(audio))
    ceiling = db(TRUE_PEAK_DB)
    mastered = audio
    for _ in range(6):
        mastered = limit(audio * gain, ceiling * 0.94)
        tp = max(true_peak(mastered), 1e-12)
        if tp > ceiling:
            mastered = mastered * (ceiling / tp)
        lufs_err = TARGET_LUFS - METER.integrated_loudness(mastered)
        gain *= db(lufs_err)
    tp = max(true_peak(mastered), 1e-12)
    return mastered * min(1.0, ceiling / tp)


def render_take(path: Path, audio: np.ndarray, compression: float = 0.89) -> dict:
    mastered = normalize(audio)
    write_ogg(path, mastered, compression=compression)
    decoded, _ = sf.read(path)
    peak = true_peak(decoded)
    for _ in range(4):
        if peak <= db(-1.05):
            break
        mastered = mastered * (db(-1.25) / peak)
        write_ogg(path, mastered, compression=compression)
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
    bed = band(np.tile(period, 3), 420, 2950, 4)[len(period):2 * len(period)]
    bed /= np.sqrt(np.mean(bed**2))
    t = np.arange(len(period)) / RATE
    write_ogg(out / "static_bed.ogg", 0.062 * bed + 0.0028 * np.sin(2 * np.pi * 60 * t))


def breakup(audio: np.ndarray, crack: np.ndarray, at: float) -> np.ndarray:
    """Mirror Dispatch._on_lightning: duck the voice to -23 dB, recover over 0.29 s."""
    begin = samples(at)
    channel = audio[begin:begin + len(crack)]
    recover = 1 - np.exp(-np.arange(len(channel)) / samples(0.145))
    channel *= db(-23) + (1 - db(-23)) * recover**2
    channel += crack[:len(channel)] * db(-3)
    return audio


def reports(bank: Path, raw: Path, out: Path, metrics: list[dict]) -> None:
    out.mkdir(parents=True, exist_ok=True)
    with (out / "radio_metrics.csv").open("w", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=list(metrics[0]))
        writer.writeheader()
        writer.writerows(metrics)
    bed, _ = sf.read(bank / "static_bed.ogg")
    crack, _ = sf.read(bank / "lightning_crackle.ogg")
    reel = []
    for name, storm, strike, gap in REEL:
        radio, _ = sf.read(bank / f"{name}.ogg")
        # The game loops static_bed under every line at -23 dB (calm) to -10 dB (storm).
        radio = radio + np.resize(bed, len(radio)) * db(-23 + 13 * storm)
        if strike is not None:
            radio = breakup(radio, crack, strike)
        reel.extend((radio, np.zeros(samples(gap))))
        if name in ("seek_cover_1", "signal_lost_1"):
            sf.write(out / f"{name}_clean.wav", normalize(clean_take(raw / f"{name}.wav")), RATE)
    reel_audio = limit(np.concatenate(reel), db(-1.2))
    write_ogg(out / "sample_reel_v5.ogg", reel_audio, compression=0.5)
    write_ogg(out / "sample_reel.ogg", reel_audio, compression=0.5)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--raw", required=True, type=Path)
    parser.add_argument("--out", default=ROOT / "assets/audio/dispatch", type=Path)
    parser.add_argument("--reports", type=Path)
    parser.add_argument("--compression", type=float, default=0.89)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    metrics = []
    with (ROOT / "tools/dispatch/script.csv").open(newline="", encoding="utf-8") as file:
        for row in csv.DictReader(file):
            name = f"{row['cue']}_{row['take']}"
            clean = clean_take(args.raw / f"{name}.wav")
            rng = np.random.default_rng(zlib.crc32(name.encode()))
            metrics.append(render_take(args.out / f"{name}.ogg", master(clean, row, rng), compression=args.compression))
    render_effects(args.out)
    if args.reports:
        reports(args.out, args.raw, args.reports, metrics)
    size = sum(file.stat().st_size for file in args.out.glob("*.ogg"))
    print(f"{len(metrics)} takes, {sum(row['seconds'] for row in metrics):.1f}s, {size:,} bytes")


if __name__ == "__main__":
    main()
