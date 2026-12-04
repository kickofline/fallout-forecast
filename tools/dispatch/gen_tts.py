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

Actor-note tags understood here:
    [speed 0.9]      per-line speaking rate (default depends on priority)
    [tts: ...]       text to synthesize instead of the subtitle text
                     (signal_lost speaks past the cut so the word is real)
"""
from __future__ import annotations

import argparse
import csv
import re
from pathlib import Path

import numpy as np
import soundfile as sf

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "tools" / "dispatch" / "script.csv"
VOICE_MIX = {"af_heart": 0.7, "af_kore": 0.3}
SPEED = {"critical": 0.98, "teaching": 0.95, "story": 0.9, "chatter": 0.93}
PAUSE_S = 0.42  # a written "..." is a deliberate beat, not a stumble
SENTENCE_GAP_S = 0.09


def tag(note: str, name: str) -> str | None:
    m = re.search(r"\[" + name + r"[: ]\s*([^\]]+)\]", note)
    return m.group(1).strip() if m else None


def rows(only: set[str] | None):
    with SCRIPT.open(newline="", encoding="utf-8") as f:
        for row in csv.DictReader(f):
            if only and row["cue"] not in only:
                continue
            yield row


def spoken(row: dict) -> str:
    text = tag(row["actor_note"], "tts") or row["text"]
    return text.replace("—", ",").strip()


def segments(text: str) -> list[str]:
    parts = [p.strip(" ,") for p in re.split(r"\s*\.\.\.\s*", text)]
    return [p for p in parts if p]


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--models", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--only", default="")
    args = ap.parse_args()
    from kokoro_onnx import Kokoro  # imported late so --help works without it

    models = Path(args.models)
    kokoro = Kokoro(str(models / "kokoro-v1.0.onnx"), str(models / "voices-v1.0.bin"))
    style = sum(kokoro.get_voice_style(v) * w for v, w in VOICE_MIX.items())
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    only = {c for c in args.only.split(",") if c} or None
    total = 0.0
    for row in rows(only):
        speed = float(tag(row["actor_note"], "speed") or SPEED.get(row["priority"], 0.93))
        pieces: list[np.ndarray] = []
        sr = 24000
        for i, seg in enumerate(segments(spoken(row))):
            audio, sr = kokoro.create(seg, voice=style, speed=speed, lang="en-us")
            if i:
                pieces.append(np.zeros(int(PAUSE_S * sr), dtype=np.float32))
            pieces.append(audio.astype(np.float32))
        audio = np.concatenate(pieces)
        path = out / f"{row['cue']}_{row['take']}.wav"
        sf.write(path, audio, sr, subtype="FLOAT")
        total += len(audio) / sr
        print(f"{path.name:28s} {len(audio) / sr:5.2f}s speed {speed}")
    print(f"total {total:.1f}s")


if __name__ == "__main__":
    main()
