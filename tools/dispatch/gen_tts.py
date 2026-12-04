"""Render PLACEHOLDER dispatcher takes from tools/dispatch/script.csv with local TTS.

Runs entirely offline: Kokoro-82M (Apache-2.0) through kokoro-onnx, with a
blend of the af_heart and af_kore voice styles (warm, lower, older-sounding).
No text ever leaves this machine.

Setup (outside the repo, e.g. in %TEMP%):
    uv venv --python 3.12 venv
    uv pip install --python venv/Scripts/python.exe kokoro-onnx soundfile scipy numpy pyloudnorm
    # kokoro-v1.0.onnx + voices-v1.0.bin from
    # https://github.com/thewh1teagle/kokoro-onnx/releases/tag/model-files-v1.0

Usage:
    python tools/dispatch/gen_tts.py --models <dir with onnx+bin> --out <raw wav dir> [--only cue_a,cue_b]

Writes <out>/<cue>_<take>.wav (24 kHz mono float). Feed that folder to
tools/audio/radio_fx.py, which writes the game's OGG takes.

Columns: `text` is the subtitle and must stay clean. `tts`, when set, is what
gets spoken instead: pronunciation ("Station oh-three", "dee-con"), extra
"..." beats, or a signal_lost line spoken past its cut so the cut word is real.
Any subtitle containing digits needs a `tts` spelling.

Actor-note tags understood here:
    [speed 0.9]      per-line speaking rate (default depends on priority)
    [pause 0.55]     per-line pause duration for written "..." beats (default 0.35s)
    [cut]            the subtitle ends in "—": the spoken take is truncated a
                     little way into the first word past the subtitle, so the
                     carrier drops mid-word (radio_fx.py adds the dropout)
"""
from __future__ import annotations

import argparse
import concurrent.futures
import csv
import os
import re
from pathlib import Path

import numpy as np
import soundfile as sf

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "tools" / "dispatch" / "script.csv"
VOICE_MIX = {"af_heart": 0.7, "af_kore": 0.3}
SPEED = {"critical": 1.04, "teaching": 1.02, "story": 0.97, "chatter": 1.0}
PAUSE_S = 0.35  # a written "..." is a deliberate beat, not a stumble
SENTENCE_GAP_S = 0.09

_WORKER_KOKORO = None
_WORKER_STYLE = None


def tag(note: str, name: str) -> str | None:
    m = re.search(r"\[" + name + r"[: ]\s*([^\]]+)\]", note)
    return m.group(1).strip() if m else None


CUT_INTO_WORD_S = 0.11


def rows(only: set[str] | None):
    with SCRIPT.open(newline="", encoding="utf-8") as f:
        for row in csv.DictReader(f):
            if re.search(r"\d", row["text"]) and not row["tts"].strip():
                raise ValueError(f"{row['cue']}_{row['take']}: digits in subtitle need a tts spelling")
            if only and row["cue"] not in only:
                continue
            yield row


def speakable(text: str) -> str:
    text = re.sub(r"\s*—\s*", ", ", text)
    text = re.sub(r"\s{2,}", " ", text)
    return text.strip(" ,")


def spoken(row: dict) -> str:
    return speakable(row["tts"].strip() or row["text"])


def segments(text: str) -> list[str]:
    parts = [p.strip(" ,") for p in re.split(r"\s*\.\.\.\s*", text)]
    return [p for p in parts if p]


def _init_worker(models_dir: str, threads: int) -> None:
    global _WORKER_KOKORO, _WORKER_STYLE
    os.environ["OMP_NUM_THREADS"] = str(threads)
    import onnxruntime as ort
    from kokoro_onnx import Kokoro

    sess_opts = ort.SessionOptions()
    sess_opts.intra_op_num_threads = threads
    sess_opts.inter_op_num_threads = 1
    models = Path(models_dir)
    _WORKER_KOKORO = Kokoro(str(models / "kokoro-v1.0.onnx"), str(models / "voices-v1.0.bin"))
    _WORKER_KOKORO.sess = ort.InferenceSession(
        str(models / "kokoro-v1.0.onnx"), sess_options=sess_opts, providers=["CPUExecutionProvider"]
    )
    _WORKER_STYLE = sum(_WORKER_KOKORO.get_voice_style(v) * w for v, w in VOICE_MIX.items())


def _speak(text: str, speed: float, pause_s: float) -> tuple[np.ndarray, int]:
    pieces: list[np.ndarray] = []
    sr = 24000
    for i, seg in enumerate(segments(text)):
        audio, sr = _WORKER_KOKORO.create(seg, voice=_WORKER_STYLE, speed=speed, lang="en-us")
        if i:
            pieces.append(np.zeros(int(pause_s * sr), dtype=np.float32))
        pieces.append(audio.astype(np.float32))
    return np.concatenate(pieces), sr


def _voiced_end(audio: np.ndarray) -> int:
    active = np.flatnonzero(np.abs(audio) > np.max(np.abs(audio)) * 10 ** (-40 / 20))
    return int(active[-1]) if active.size else len(audio)


def _cut_point(audio: np.ndarray, boundary: int, sr: int) -> int:
    """Find the word gap nearest the prefix length, then stop inside the next word."""
    hop = int(0.01 * sr)
    frames = np.sqrt(np.convolve(audio**2, np.ones(2 * hop) / (2 * hop), "same"))[::hop]
    floor = np.max(frames) * 10 ** (-28 / 20)
    at = boundary // hop
    near = slice(max(0, at - 12), min(len(frames), at + 12))
    gap = near.start + int(np.argmin(frames[near]))
    onset = next((i for i in range(gap, len(frames)) if frames[i] > floor), gap)
    return min(len(audio), onset * hop + int(CUT_INTO_WORD_S * sr))


def _render_one(args: tuple[dict, str]) -> tuple[str, float, float]:
    row, out_dir = args
    speed = float(tag(row["actor_note"], "speed") or SPEED.get(row["priority"], 1.0))
    pause_s = float(tag(row["actor_note"], "pause") or PAUSE_S)
    text = spoken(row)
    audio, sr = _speak(text, speed, pause_s)
    if re.search(r"\[cut\]", row["actor_note"]):
        # Time the subtitle's words on their own, then stop just inside the next word.
        words = len(row["text"].rstrip("—").split())
        prefix, _ = _speak(" ".join(text.split()[:words]), speed, pause_s)
        audio = audio[: _cut_point(audio, _voiced_end(prefix), sr)]
    path = Path(out_dir) / f"{row['cue']}_{row['take']}.wav"
    sf.write(path, audio, sr, subtype="FLOAT")
    return path.name, len(audio) / sr, speed


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--models", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--only", default="")
    ap.add_argument("--jobs", type=int, default=1)
    args = ap.parse_args()

    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    only = {c for c in args.only.split(",") if c} or None
    work = [(row, str(out)) for row in rows(only)]
    total = 0.0
    if args.jobs > 1:
        threads = max(1, (os.cpu_count() or 4) // args.jobs)
        with concurrent.futures.ProcessPoolExecutor(
            max_workers=args.jobs, initializer=_init_worker, initargs=(args.models, threads)
        ) as pool:
            for name, dur, speed in pool.map(_render_one, work):
                total += dur
                print(f"{name:28s} {dur:5.2f}s speed {speed}", flush=True)
    else:
        _init_worker(args.models, max(1, (os.cpu_count() or 4) // 2))
        for item in work:
            name, dur, speed = _render_one(item)
            total += dur
            print(f"{name:28s} {dur:5.2f}s speed {speed}", flush=True)
    print(f"total {total:.1f}s")


if __name__ == "__main__":
    main()
