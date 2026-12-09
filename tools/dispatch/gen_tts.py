"""Render expressive dispatcher takes from tools/dispatch/script.csv with local offline GPU TTS.

Runs entirely offline using Qwen3-TTS-12Hz-1.7B-VoiceDesign (Apache-2.0) in BF16 on CUDA,
with speaker-embedding consistency verification via Qwen3-TTS-12Hz-1.7B-Base's speaker encoder
and `faster-whisper` ASR verification so every take is checked automatically for vocal
consistency, word accuracy, and duration sanity. No text leaves the machine.

Setup (outside the repo, e.g. in a temp venv with CUDA PyTorch):
    uv venv --python 3.12 venv_tts
    uv pip install --python venv_tts/bin/python \\
        torch torchaudio --index-url https://download.pytorch.org/whl/cu128
    uv pip install --python venv_tts/bin/python \\
        qwen-tts faster-whisper soundfile scipy numpy

Usage:
    python tools/dispatch/gen_tts.py --out <raw wav dir> [--resume] [--only cue_a,cue_b]

Writes <out>/<cue>_<take>.wav (24 kHz mono float). Feed that folder to
tools/audio/radio_fx.py, which masters the game's 16 kHz mono OGG Vorbis bank.

Columns: `text` is the subtitle and must stay clean. `tts`, when set, is what
gets spoken instead: pronunciation ("W X oh-three"), expressive punctuation,
paralinguistic cues ([sigh], [gasp], [chuckle], [cough] — folded into clean
non-breathy acting directions and stripped from spoken text), or a signal_lost
line spoken past its cut so the cut word is real. `actor_note` drives per-line
acting direction. Any subtitle containing digits needs a `tts` spelling.
"""
from __future__ import annotations

import argparse
import csv
import difflib
import json
import re
import time
import zlib
from pathlib import Path

import numpy as np
import soundfile as sf
import torch
import torch.nn.functional as F
from qwen_tts import Qwen3TTSModel
from scipy import signal

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "tools" / "dispatch" / "script.csv"

DEFAULT_MODEL = "Qwen/Qwen3-TTS-12Hz-1.7B-VoiceDesign"
DEFAULT_SPEAKER_MODEL = "Qwen/Qwen3-TTS-12Hz-1.7B-Base"
SAMPLE_RATE = 24000

NORA_VOICE = (
    "A 58-year-old Heartland American woman, a steady, fearless small-town radio operator. "
    "Rich, mature, lower-pitched clear voice with solid chest resonance, completely non-breathy clean tone, "
    "lively expressive pitch inflection, dry wit, and genuine human warmth."
)

ANCHOR_TEXT = (
    "Hey — this is Nora Kowalski, up in the W X oh-three tower. "
    "Look, one rule tonight: when that rain starts, get under a roof. "
    "I'll talk you through the rest as it comes."
)
ANCHOR_INSTRUCT = (
    f"{NORA_VOICE} Delivery: Grounded, alert, warm and direct, clean steady speech."
)

BRACKET_TAG_RE = re.compile(r"\[([a-zA-Z0-9_. ]+)\]")
PARA_TAG_RE = re.compile(r"\[(sigh|chuckle|laugh|cough|gasp|groan|yawn)\]", re.I)

QUIET_CRITICAL_CUES = {"run_won", "run_lost", "tape_offer"}


def rows(only: set[str] | None):
    with SCRIPT.open(newline="", encoding="utf-8") as f:
        for row in csv.DictReader(f):
            name = f"{row['cue']}_{row['take']}"
            if re.search(r"\d", row["text"]) and not row["tts"].strip():
                raise ValueError(f"{name}: digits in subtitle need a tts spelling")
            if only and row["cue"] not in only and name not in only:
                continue
            yield row


def prepare_spoken_text(row: dict) -> tuple[str, list[tuple[str, bool]]]:
    """Return clean spoken text and list of (paralinguistic_tag, at_start)."""
    raw = row["tts"].strip() or row["text"].strip()
    raw = re.sub(r"\bDouble-you ex oh-three\b", "W X oh-three", raw, flags=re.I)
    raw = re.sub(r"\bdee-con\b", "decon", raw, flags=re.I)

    found_tags: list[tuple[str, bool]] = []
    for m in PARA_TAG_RE.finditer(raw):
        prefix = raw[: m.start()].strip(" —-.,!?")
        found_tags.append((m.group(1).lower(), len(prefix) == 0))

    text = PARA_TAG_RE.sub(" ", raw)
    text = re.sub(r"\s*—\s*", " — ", text)
    text = re.sub(r"\s{2,}", " ", text).strip()
    return text, found_tags


def build_instruct(row: dict, para_tags: list[tuple[str, bool]]) -> str:
    """Turn the script's actor_note, priority, and paralinguistic cues into a clean acting direction."""
    raw_note = row["actor_note"].strip()
    speed_m = re.search(r"\[speed\s+([0-9.]+)\]", raw_note)
    speed = float(speed_m.group(1)) if speed_m else 1.0

    note = BRACKET_TAG_RE.sub("", raw_note)
    note = re.sub(r"\s{2,}", " ", note).strip(" .")
    # Avoid flat/monotone or breathy cues even on understated or relieved lines.
    note = re.sub(r"\bflat\b", "understated, grounded", note, flags=re.I)
    note = re.sub(r"\bdeadpan\b", "wry, understated", note, flags=re.I)
    note = re.sub(r"\bplain\b", "direct, earnest", note, flags=re.I)
    note = re.sub(r"\bexhale of\b", "quiet", note, flags=re.I)

    parts = [NORA_VOICE]
    if note:
        parts.append(f"Delivery: {note}.")

    cue = row["cue"]
    prio = row["priority"]
    if prio == "critical" and cue not in QUIET_CRITICAL_CUES:
        parts.append("High-stakes emergency radio delivery with strong commanding vocal intensity and genuine urgency.")
    elif prio == "teaching":
        parts.append("Alert, clear, helpful, engaged coaching tone with crisp steady speech.")
    elif prio == "story":
        parts.append("Engaged, grounded, vivid human storytelling with clean steady speech.")
    elif prio == "chatter":
        parts.append("Lively, natural, conversational radio presence with clean steady speech.")

    if speed >= 1.02:
        parts.append("Brisk, urgent pacing.")
    elif speed <= 0.95:
        parts.append("Slow, gentle, weighted pacing with natural pauses.")

    seen_para: set[str] = set()
    for tag, _at_start in para_tags:
        if tag in seen_para:
            continue
        seen_para.add(tag)
        if tag == "gasp":
            parts.append("Quick alarmed vocal lift on the sudden interruption, then immediately composed and steady.")
        elif tag == "sigh":
            parts.append("Grounded, steady relief and dry calm in her voice, clean solid tone.")
        elif tag in ("chuckle", "laugh"):
            parts.append("Warm wry amusement with a slight smile in her voice, clean speech.")
        elif tag == "cough":
            parts.append("Gritty, resolute, pushed-through vocal intensity, clean solid tone.")

    return " ".join(parts)


def normalize_for_wer(text: str) -> list[str]:
    text = BRACKET_TAG_RE.sub(" ", text).lower()
    replacements = (
        (r"\bdouble[- ]you ex oh[- ]?three\b", "wx 03"),
        (r"\bw\s*x\s*oh[- ]?three\b", "wx 03"),
        (r"\bwx[- ]?0?3\b", "wx 03"),
        (r"\bstation oh[- ]?three\b", "station 03"),
        (r"\bstation zero[- ]?three\b", "station 03"),
        (r"\bstation o\s*3\b", "station 03"),
        (r"\boh[- ]?three\b", "03"),
        (r"\bdee[- ]?con\b", "decon"),
        (r"\bde[- ]?con\b", "decon"),
        (r"\bd[- ]?con\b", "decon"),
        (r"\bpine crest\b", "pinecrest"),
        (r"\bharbor master\b", "harbormaster"),
        (r"\bcloud burst\b", "cloudburst"),
        (r"\bthunder head\b", "thunderhead"),
        (r"\bjack[- ]o'[- ]?lantern\b", "jack o lantern"),
        (r"\beleven[- ]forty\b", "11 40"),
        (r"\b11:40\b", "11 40"),
        (r"\bfifty percent\b", "50 percent"),
        (r"\b50%\b", "50 percent"),
        (r"\bsixteen\b", "16"),
        (r"\btwenty\b", "20"),
        (r"\bthree\b", "3"),
        (r"\btwo\b", "2"),
        (r"\bone\b", "1"),
        (r"\bsix\b", "6"),
        (r"\beight\b", "8"),
        (r"\bnine\b", "9"),
        (r"\bten\b", "10"),
        (r"['’]", ""),
    )
    for pat, rep in replacements:
        text = re.sub(pat, rep, text)
    text = re.sub(r"[^a-z0-9\s]", " ", text)
    return [w for w in text.split() if w]


def word_error_rate(ref_words: list[str], hyp_words: list[str]) -> tuple[float, int]:
    if not ref_words:
        return 0.0, 0
    sm = difflib.SequenceMatcher(None, ref_words, hyp_words)
    edits = sum(max(i2 - i1, j2 - j1) for tag, i1, i2, j1, j2 in sm.get_opcodes() if tag != "equal")
    return edits / len(ref_words), edits


def trim_audio(audio: np.ndarray, sr: int = SAMPLE_RATE) -> np.ndarray:
    audio = np.asarray(audio, dtype=np.float32)
    peak = float(np.max(np.abs(audio))) if len(audio) else 0.0
    if peak < 1e-5:
        return audio
    active = np.flatnonzero(np.abs(audio) > peak * 10 ** (-44 / 20))
    if not active.size:
        return audio
    start = max(0, int(active[0]) - int(0.025 * sr))
    end = min(len(audio), int(active[-1]) + int(0.050 * sr))
    out = audio[start:end].copy()
    fi = min(len(out), int(0.005 * sr))
    fo = min(len(out), int(0.010 * sr))
    if fi > 1:
        out[:fi] *= np.linspace(0.0, 1.0, fi, dtype=np.float32)
    if fo > 1:
        out[-fo:] *= np.linspace(1.0, 0.0, fo, dtype=np.float32)
    return out


def extract_embedding(spk_model: Qwen3TTSModel | None, wav: np.ndarray, sr: int) -> torch.Tensor | None:
    if spk_model is None:
        return None
    with torch.inference_mode():
        emb = spk_model.model.extract_speaker_embedding(np.asarray(wav, dtype=np.float32), sr)
        return F.normalize(emb.float().reshape(1, -1), dim=-1)


def apply_midword_cut(wav: np.ndarray, words: list, row: dict) -> np.ndarray:
    """For [cut] (without fraction), truncate ~115ms into the first word past the subtitle's '—'."""
    sub_prefix = row["text"].rstrip("—").strip()
    sub_words = normalize_for_wer(sub_prefix)
    cut_sec = None
    if words and len(words) > len(sub_words):
        target_idx = min(len(words) - 1, len(sub_words))
        cut_sec = words[target_idx].start + 0.115
    if cut_sec is None or cut_sec < 1.0 or cut_sec >= len(wav) / SAMPLE_RATE:
        full_words = normalize_for_wer(row["tts"].strip() or row["text"].strip())
        ratio = min(0.94, max(0.60, len(sub_words) / max(1, len(full_words))))
        cut_sec = (len(wav) / SAMPLE_RATE) * ratio + 0.10
    cut_idx = min(len(wav), max(int(0.5 * SAMPLE_RATE), int(cut_sec * SAMPLE_RATE)))
    return wav[:cut_idx].astype(np.float32)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", required=True, type=Path, help="Output folder for 24 kHz mono raw WAVs")
    ap.add_argument("--model", default=DEFAULT_MODEL, help="Qwen3-TTS VoiceDesign model ID or local path")
    ap.add_argument("--speaker-model", default=DEFAULT_SPEAKER_MODEL, help="Qwen3-TTS Base model for speaker similarity")
    ap.add_argument("--anchor", type=Path, default=None, help="Optional reference WAV for speaker-embedding lock")
    ap.add_argument("--device", default="cuda:0" if torch.cuda.is_available() else "cpu")
    ap.add_argument("--only", default="", help="Comma-separated cue or cue_take filter")
    ap.add_argument("--resume", action="store_true", help="Skip already-rendered takes in --out")
    ap.add_argument("--no-whisper", action="store_true", help="Disable faster-whisper ASR quality gate")
    ap.add_argument("--no-speaker-lock", action="store_true", help="Disable speaker-embedding similarity selection")
    ap.add_argument("--candidates", type=int, default=3, help="Parallel candidates per take per round")
    ap.add_argument("--batch-takes", type=int, default=4, help="Number of takes to generate together on GPU")
    ap.add_argument("--max-rounds", type=int, default=3, help="Max candidate batches per take")
    ap.add_argument("--min-sim", type=float, default=0.975, help="Target speaker similarity threshold")
    ap.add_argument("--seed-offset", type=int, default=0)
    args = ap.parse_args()

    args.out.mkdir(parents=True, exist_ok=True)
    only = {c.strip() for c in args.only.split(",") if c.strip()} or None
    work = list(rows(only))
    if not work:
        print("No matching takes.")
        return

    dtype = torch.bfloat16 if args.device.startswith("cuda") else torch.float32
    t_load = time.perf_counter()
    print(f"Loading {args.model} on {args.device} ({dtype})...", flush=True)
    vd = Qwen3TTSModel.from_pretrained(
        args.model,
        device_map=args.device,
        dtype=dtype,
        attn_implementation="sdpa",
    )

    spk_model = None
    anchor_emb = None
    if not args.no_speaker_lock:
        spk_model = Qwen3TTSModel.from_pretrained(
            args.speaker_model,
            device_map=args.device,
            dtype=dtype,
        )
        anchor_path = args.out / "_nora_anchor.wav"
        if args.anchor is not None and args.anchor.is_file():
            anchor_wav, anchor_sr = sf.read(args.anchor, dtype="float32")
            sf.write(anchor_path, trim_audio(anchor_wav, anchor_sr), anchor_sr, subtype="FLOAT")
        elif anchor_path.is_file():
            anchor_wav, anchor_sr = sf.read(anchor_path, dtype="float32")
        else:
            torch.manual_seed(2026)
            if args.device.startswith("cuda"):
                torch.cuda.manual_seed_all(2026)
            ws, anchor_sr = vd.generate_voice_design(
                text=ANCHOR_TEXT,
                language="English",
                instruct=ANCHOR_INSTRUCT,
                non_streaming_mode=True,
            )
            anchor_wav = trim_audio(ws[0], anchor_sr)
            sf.write(anchor_path, anchor_wav, anchor_sr, subtype="FLOAT")
        anchor_emb = extract_embedding(spk_model, anchor_wav, anchor_sr)

    whisper = None
    if not args.no_whisper:
        from faster_whisper import WhisperModel

        whisper = WhisperModel("base.en", device="cpu", compute_type="int8", cpu_threads=8)

    report_path = args.out / "qc_report.json"
    report: dict[str, dict] = {}
    if args.resume and report_path.is_file():
        report = json.loads(report_path.read_text(encoding="utf-8"))

    pending = []
    resumed = 0
    total_dur = 0.0
    for row in work:
        name = f"{row['cue']}_{row['take']}"
        wav_path = args.out / f"{name}.wav"
        if args.resume and wav_path.is_file():
            total_dur += sf.info(wav_path).duration
            resumed += 1
            continue
        spoken_text, para_tags = prepare_spoken_text(row)
        instruct = build_instruct(row, para_tags)
        ref_words = normalize_for_wer(spoken_text)
        n_chars = max(1, len(spoken_text))
        pending.append(
            {
                "row": row,
                "name": name,
                "wav_path": wav_path,
                "spoken_text": spoken_text,
                "instruct": instruct,
                "ref_words": ref_words,
                "min_dur": max(0.85, n_chars * 0.034),
                "max_dur": max(4.50, n_chars * 0.135 + 1.80 + 0.50 * len(para_tags)),
                "needs_exact_cut": bool(re.search(r"\[cut\]", row["actor_note"])),
                "best": None,
                "best_score": float("inf"),
                "rounds_used": 0,
                "done": False,
            }
        )

    print(
        f"Loaded in {time.perf_counter() - t_load:.1f}s. Rendering {len(pending)} takes "
        f"({resumed} resumed, batch={args.batch_takes}x{args.candidates})...",
        flush=True,
    )

    t_start = time.perf_counter()
    completed = resumed
    total_retries = 0
    n_cand = max(1, args.candidates)
    batch_takes = max(1, args.batch_takes)

    for rnd in range(args.max_rounds):
        active = [item for item in pending if not item["done"]]
        if not active:
            break
        if rnd > 0:
            print(f"--- Retry round {rnd + 1}/{args.max_rounds}: {len(active)} takes ---", flush=True)

        for b0 in range(0, len(active), batch_takes):
            chunk = active[b0 : b0 + batch_takes]
            t0 = time.perf_counter()
            seed = (
                zlib.crc32(chunk[0]["name"].encode("utf-8")) + 2026 + rnd * 7919 + args.seed_offset
            ) & 0x7FFFFFFF
            torch.manual_seed(seed)
            if args.device.startswith("cuda"):
                torch.cuda.manual_seed_all(seed)

            texts, insts = [], []
            for item in chunk:
                texts.extend([item["spoken_text"]] * n_cand)
                insts.extend([item["instruct"]] * n_cand)

            wavs, sr = vd.generate_voice_design(
                text=texts,
                language=["English"] * len(texts),
                instruct=insts,
                non_streaming_mode=True,
            )

            for ci, item in enumerate(chunk):
                item["rounds_used"] = rnd
                cand_wavs = wavs[ci * n_cand : (ci + 1) * n_cand]
                scored = []
                for raw_w in cand_wavs:
                    if not np.all(np.isfinite(raw_w)):
                        continue
                    wav = trim_audio(raw_w, sr)
                    dur = len(wav) / sr
                    peak = float(np.max(np.abs(wav))) if len(wav) else 0.0
                    if peak < 0.04 or dur < 0.4:
                        continue
                    sim = 1.0
                    if anchor_emb is not None:
                        emb = extract_embedding(spk_model, wav, sr)
                        sim = float((anchor_emb * emb).sum().item())
                    scored.append((sim, dur, wav))
                scored.sort(key=lambda x: x[0], reverse=True)

                for sim, dur, wav in scored:
                    wer, edits, hyp_text, words = 0.0, 0, "", []
                    char_sim = 1.0
                    if whisper is not None:
                        y16 = signal.resample_poly(wav.astype(np.float32), 2, 3).astype(np.float32)
                        segs, _ = whisper.transcribe(
                            y16,
                            language="en",
                            beam_size=1,
                            vad_filter=False,
                            word_timestamps=item["needs_exact_cut"],
                        )
                        segs = list(segs)
                        hyp_text = " ".join(s.text.strip() for s in segs).strip()
                        if item["needs_exact_cut"]:
                            for s in segs:
                                if s.words:
                                    words.extend(s.words)
                        hyp_words = normalize_for_wer(hyp_text)
                        wer, edits = word_error_rate(item["ref_words"], hyp_words)
                        char_sim = difflib.SequenceMatcher(
                            None, "".join(item["ref_words"]), "".join(hyp_words)
                        ).ratio()
                        wer = 0.0 if char_sim >= 0.965 else min(wer, 1.0 - char_sim)

                    dur_pen = max(0.0, item["min_dur"] - dur) * 2.0 + max(0.0, dur - item["max_dur"]) * 1.5
                    sim_pen = (1.0 - sim) * 14.0
                    score = wer * 12.0 + dur_pen + sim_pen
                    if score < item["best_score"]:
                        item["best_score"] = score
                        item["best"] = (wav, sr, dur, wer, edits, sim, hyp_text, words)

                    ok_text = (
                        (char_sim >= 0.955)
                        or (edits == 0)
                        or (len(item["ref_words"]) >= 10 and edits <= 1 and wer <= 0.09)
                    )
                    if ok_text and item["min_dur"] <= dur <= item["max_dur"] and sim >= args.min_sim:
                        item["done"] = True
                        break

                if item["done"] or rnd == args.max_rounds - 1:
                    if item["best"] is None:
                        raise RuntimeError(f"Failed to synthesize {item['name']}")
                    wav, bsr, dur, wer, edits, sim, hyp_text, words = item["best"]
                    if item["needs_exact_cut"]:
                        wav = apply_midword_cut(wav, words, item["row"])
                        dur = len(wav) / bsr
                    sf.write(item["wav_path"], wav, bsr, subtype="FLOAT")
                    item["done"] = True
                    completed += 1
                    total_dur += dur
                    total_retries += item["rounds_used"]
                    report[item["name"]] = {
                        "duration": round(dur, 3),
                        "wer": round(wer, 4),
                        "edits": edits,
                        "sim": round(sim, 4),
                        "retries": item["rounds_used"],
                        "whisper": hyp_text,
                        "instruct": item["instruct"],
                    }
                    r_note = f" retries={item['rounds_used']}" if item["rounds_used"] else ""
                    print(
                        f"[{completed:3d}/{len(work)}] {item['name']:28s} {dur:5.2f}s "
                        f"batch_wall={time.perf_counter()-t0:4.2f}s wer={wer:.2f} sim={sim:.3f}{r_note}",
                        flush=True,
                    )

            report_path.write_text(json.dumps(report, indent=2), encoding="utf-8")

    wall = time.perf_counter() - t_start
    print(
        f"Done: {len(work)} takes, audio={total_dur:.1f}s, wall={wall:.1f}s "
        f"({wall / max(1, len(pending)):.2f}s/new take), retries={total_retries}",
        flush=True,
    )


if __name__ == "__main__":
    main()
