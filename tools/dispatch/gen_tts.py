"""Render expressive dispatcher takes from tools/dispatch/script.csv with local offline GPU TTS.

Runs entirely offline using Canopy Labs Orpheus-3B (`unsloth/orpheus-3b-0.1-ft`,
Apache-2.0) + SNAC 24 kHz neural audio codec (`hubertsiuzdak/snac_24khz`, Apache-2.0)
in BF16 on CUDA, with optional `faster-whisper` ASR verification so every take is
checked automatically for word accuracy and duration sanity. No text leaves the machine.

Setup (outside the repo, e.g. in a temp venv with CUDA PyTorch):
    uv venv --python 3.12 venv_tts
    uv pip install --python venv_tts/bin/python \\
        torch torchaudio --index-url https://download.pytorch.org/whl/cu128
    uv pip install --python venv_tts/bin/python \\
        transformers accelerate snac faster-whisper soundfile scipy numpy

Usage:
    python tools/dispatch/gen_tts.py --out <raw wav dir> [--voice jess] [--resume] [--only cue_a,cue_b]

Writes <out>/<cue>_<take>.wav (24 kHz mono float). Feed that folder to
tools/audio/radio_fx.py, which masters the game's 16 kHz mono OGG Vorbis bank.

Columns: `text` is the subtitle and must stay clean. `tts`, when set, is what
gets spoken instead: pronunciation ("Double-you ex oh-three"), expressive punctuation,
paralinguistic cues ([sigh], [gasp], [chuckle], [cough] — mapped to Orpheus native
angle-bracket tokens), or a signal_lost line spoken past its cut so the cut word
is real. Any subtitle containing digits needs a `tts` spelling.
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
from scipy import signal
from snac import SNAC
from transformers import AutoModelForCausalLM, AutoTokenizer

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "tools" / "dispatch" / "script.csv"

DEFAULT_MODEL = "unsloth/orpheus-3b-0.1-ft"
DEFAULT_SNAC = "hubertsiuzdak/snac_24khz"
DEFAULT_VOICE = "jess"
SAMPLE_RATE = 24000

START_HUMAN = 128259
END_HUMAN = 128260
START_AI = 128261
START_SPEECH = 128257
END_SPEECH = 128258
EOT = 128009
CODE_OFFSET = 128266
PAD_TOKEN = 128263

PARA_MAP = {
    "sigh": "<sigh>",
    "chuckle": "<chuckle>",
    "laugh": "<laugh>",
    "cough": "<cough>",
    "gasp": "<gasp>",
    "groan": "<groan>",
    "yawn": "<yawn>",
}
BRACKET_TAG_RE = re.compile(r"\[([a-zA-Z ]+)\]")
ANGLE_TAG_RE = re.compile(r"<[a-zA-Z ]+>")

TEMP_BY_PRIORITY = {
    "critical": 0.62,
    "story": 0.58,
    "teaching": 0.56,
    "chatter": 0.58,
}


def rows(only: set[str] | None):
    with SCRIPT.open(newline="", encoding="utf-8") as f:
        for row in csv.DictReader(f):
            name = f"{row['cue']}_{row['take']}"
            if re.search(r"\d", row["text"]) and not row["tts"].strip():
                raise ValueError(f"{name}: digits in subtitle need a tts spelling")
            if only and row["cue"] not in only and name not in only:
                continue
            yield row


def prepare_prompt_text(row: dict) -> str:
    raw = row["tts"].strip() or row["text"].strip()
    raw = re.sub(r"\bDouble-you ex oh-three\b", "W X oh-three", raw, flags=re.I)
    raw = re.sub(r"\bdee-con\b", "decon", raw, flags=re.I)

    def _sub_tag(match: re.Match) -> str:
        return PARA_MAP.get(match.group(1).strip().lower(), "")

    text = BRACKET_TAG_RE.sub(_sub_tag, raw)
    text = re.sub(r"\s*—\s*", " — ", text)
    text = re.sub(r"\s{2,}", " ", text).strip()
    return text


def normalize_for_wer(text: str) -> list[str]:
    text = BRACKET_TAG_RE.sub(" ", text)
    text = ANGLE_TAG_RE.sub(" ", text).lower()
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
    peak = float(np.max(np.abs(audio))) if len(audio) else 0.0
    if peak < 1e-5:
        return audio
    active = np.flatnonzero(np.abs(audio) > peak * 10 ** (-44 / 20))
    if not active.size:
        return audio
    start = max(0, int(active[0]) - int(0.025 * sr))
    end = min(len(audio), int(active[-1]) + int(0.050 * sr))
    out = audio[start:end].astype(np.float32).copy()
    fi = min(len(out), int(0.005 * sr))
    fo = min(len(out), int(0.010 * sr))
    if fi > 1:
        out[:fi] *= np.linspace(0.0, 1.0, fi, dtype=np.float32)
    if fo > 1:
        out[-fo:] *= np.linspace(1.0, 0.0, fo, dtype=np.float32)
    return out


def synth_once(
    model,
    tokenizer,
    snac: SNAC,
    device: str,
    voice: str,
    text: str,
    temperature: float,
    seed: int,
    max_tokens: int,
) -> tuple[np.ndarray, bool]:
    torch.manual_seed(seed)
    if device.startswith("cuda"):
        torch.cuda.manual_seed_all(seed)
    prompt_ids = tokenizer.encode(f"{voice}: {text}", add_special_tokens=True)
    input_ids = torch.tensor(
        [[START_HUMAN] + prompt_ids + [EOT, END_HUMAN, START_AI, START_SPEECH]],
        dtype=torch.long,
        device=device,
    )
    with torch.inference_mode():
        out = model.generate(
            input_ids=input_ids,
            max_new_tokens=max_tokens,
            do_sample=True,
            temperature=temperature,
            top_p=0.92,
            repetition_penalty=1.12,
            eos_token_id=END_SPEECH,
            pad_token_id=PAD_TOKEN,
        )
    gen = out[0, input_ids.shape[1] :].tolist()
    stopped = END_SPEECH in gen
    if stopped:
        gen = gen[: gen.index(END_SPEECH)]
    audio_toks = [t - CODE_OFFSET for t in gen if t >= CODE_OFFSET]
    n = (len(audio_toks) // 7) * 7
    audio_toks = audio_toks[:n]
    if n < 7:
        return np.zeros(int(0.2 * SAMPLE_RATE), dtype=np.float32), False
    l1, l2, l3 = [], [], []
    for i in range(n // 7):
        c = audio_toks[7 * i : 7 * i + 7]
        l1.append(c[0])
        l2.append(c[1] - 4096)
        l3.append(c[2] - 2 * 4096)
        l3.append(c[3] - 3 * 4096)
        l2.append(c[4] - 4 * 4096)
        l3.append(c[5] - 5 * 4096)
        l3.append(c[6] - 6 * 4096)
    if any(not (0 <= v < 4096) for arr in (l1, l2, l3) for v in arr):
        return np.zeros(int(0.2 * SAMPLE_RATE), dtype=np.float32), False
    codes = [torch.tensor(arr, dtype=torch.long, device=device).unsqueeze(0) for arr in (l1, l2, l3)]
    with torch.inference_mode():
        wav = snac.decode(codes).squeeze().float().cpu().numpy()
    if not np.all(np.isfinite(wav)):
        return np.zeros(int(0.2 * SAMPLE_RATE), dtype=np.float32), False
    return trim_audio(wav, SAMPLE_RATE), stopped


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
    ap.add_argument("--model", default=DEFAULT_MODEL, help="HuggingFace model ID or local path")
    ap.add_argument("--snac", default=DEFAULT_SNAC, help="SNAC 24 kHz codec model ID or local path")
    ap.add_argument("--voice", default=DEFAULT_VOICE, help="Orpheus voice preset (default: jess)")
    ap.add_argument("--device", default="cuda:0" if torch.cuda.is_available() else "cpu")
    ap.add_argument("--only", default="", help="Comma-separated cue or cue_take filter")
    ap.add_argument("--resume", action="store_true", help="Skip already-rendered takes in --out")
    ap.add_argument("--no-whisper", action="store_true", help="Disable faster-whisper ASR quality gate")
    ap.add_argument("--max-retries", type=int, default=5)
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
    print(f"Loading {args.model} + {args.snac} on {args.device} ({dtype})...", flush=True)
    tokenizer = AutoTokenizer.from_pretrained(args.model)
    model = AutoModelForCausalLM.from_pretrained(args.model, dtype=dtype, device_map=args.device)
    snac = SNAC.from_pretrained(args.snac).eval().to(args.device)

    whisper = None
    if not args.no_whisper:
        from faster_whisper import WhisperModel

        whisper = WhisperModel("base.en", device="cpu", compute_type="int8", cpu_threads=8)
    print(f"Loaded in {time.perf_counter() - t_load:.1f}s. Rendering {len(work)} takes...", flush=True)

    report_path = args.out / "qc_report.json"
    report: dict[str, dict] = {}
    if args.resume and report_path.is_file():
        report = json.loads(report_path.read_text(encoding="utf-8"))

    t_start = time.perf_counter()
    total_dur = 0.0
    total_retries = 0
    for idx, row in enumerate(work, 1):
        name = f"{row['cue']}_{row['take']}"
        wav_path = args.out / f"{name}.wav"
        if args.resume and wav_path.is_file():
            dur = sf.info(wav_path).duration
            total_dur += dur
            print(f"[{idx:3d}/{len(work)}] {name:28s} {dur:5.2f}s (resumed)", flush=True)
            continue

        t0 = time.perf_counter()
        prompt_text = prepare_prompt_text(row)
        plain = ANGLE_TAG_RE.sub("", prompt_text).strip()
        ref_words = normalize_for_wer(plain)
        n_tags = len(ANGLE_TAG_RE.findall(prompt_text))
        n_chars = max(1, len(plain))
        min_dur = max(0.90, n_chars * 0.036)
        max_dur = max(4.20, n_chars * 0.130 + 1.60 + 0.90 * n_tags)
        max_tokens = min(2200, max(560, int((max_dur + 2.5) * 84)))

        base_temp = TEMP_BY_PRIORITY.get(row["priority"], 0.58)
        base_seed = (zlib.crc32(name.encode("utf-8")) + 1987 + args.seed_offset) & 0x7FFFFFFF
        needs_exact_cut = bool(re.search(r"\[cut\]", row["actor_note"]))

        best = None
        best_score = float("inf")
        attempts_used = 0
        for attempt in range(args.max_retries + 1):
            attempts_used = attempt
            temp = max(0.46, base_temp - 0.025 * attempt)
            seed = base_seed + attempt * 7919
            wav, stopped = synth_once(model, tokenizer, snac, args.device, args.voice, prompt_text, temp, seed, max_tokens)
            dur = len(wav) / SAMPLE_RATE
            peak = float(np.max(np.abs(wav))) if len(wav) else 0.0
            if not stopped or peak < 0.04 or dur < 0.4:
                continue

            wer, edits, hyp_text, words = 0.0, 0, "", []
            char_sim = 1.0
            if whisper is not None:
                y16 = signal.resample_poly(wav.astype(np.float32), 2, 3).astype(np.float32)
                segs, _ = whisper.transcribe(y16, language="en", beam_size=1, vad_filter=False, word_timestamps=needs_exact_cut)
                segs = list(segs)
                hyp_text = " ".join(s.text.strip() for s in segs).strip()
                if needs_exact_cut:
                    for s in segs:
                        if s.words:
                            words.extend(s.words)
                hyp_words = normalize_for_wer(hyp_text)
                wer, edits = word_error_rate(ref_words, hyp_words)
                char_sim = difflib.SequenceMatcher(None, "".join(ref_words), "".join(hyp_words)).ratio()
                wer = 0.0 if char_sim >= 0.965 else min(wer, 1.0 - char_sim)

            dur_pen = max(0.0, min_dur - dur) * 2.0 + max(0.0, dur - max_dur) * 1.5
            score = wer * 10.0 + dur_pen
            if score < best_score:
                best_score = score
                best = (wav, dur, wer, edits, hyp_text, words)
            ok_text = (char_sim >= 0.955) or (edits == 0) or (len(ref_words) >= 10 and edits <= 1 and wer <= 0.09)
            if ok_text and min_dur <= dur <= max_dur:
                break

        if best is None:
            raise RuntimeError(f"Failed to synthesize {name}")

        wav, dur, wer, edits, hyp_text, words = best
        if needs_exact_cut:
            wav = apply_midword_cut(wav, words, row)
            dur = len(wav) / SAMPLE_RATE

        sf.write(wav_path, wav, SAMPLE_RATE, subtype="FLOAT")
        total_dur += dur
        total_retries += attempts_used
        report[name] = {
            "duration": round(dur, 3),
            "wer": round(wer, 4),
            "edits": edits,
            "retries": attempts_used,
            "whisper": hyp_text,
        }
        if idx % 10 == 0 or idx == len(work):
            report_path.write_text(json.dumps(report, indent=2), encoding="utf-8")

        r_note = f" retries={attempts_used}" if attempts_used else ""
        print(
            f"[{idx:3d}/{len(work)}] {name:28s} {dur:5.2f}s wall={time.perf_counter()-t0:5.2f}s wer={wer:.2f}{r_note}",
            flush=True,
        )

    wall = time.perf_counter() - t_start
    print(
        f"Done: {len(work)} takes, audio={total_dur:.1f}s, wall={wall:.1f}s "
        f"({wall / max(1, len(work)):.2f}s/take), retries={total_retries}",
        flush=True,
    )


if __name__ == "__main__":
    main()
