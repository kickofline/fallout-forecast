"""Render expressive dispatcher takes from tools/dispatch/script.csv with local offline TTS.

Runs entirely offline using Resemble AI Chatterbox-Turbo ONNX (MIT) via
onnxruntime, conditioned on tools/dispatch/marge_ref.ogg (derived from Apache-2.0
Kokoro-82M af_heart/af_kore blend so Marge keeps a consistent, warm, gritty
1987 night-shift voice with genuine vocal dynamics and paralinguistic cues).
No text ever leaves this machine.

Setup (outside the repo, e.g. in %TEMP%):
    uv venv --python 3.12 venv_expressive
    uv pip install --python venv_expressive/Scripts/python.exe \\
        onnxruntime transformers huggingface-hub numpy scipy soundfile librosa pyloudnorm

Usage:
    python tools/dispatch/gen_tts.py --out <raw wav dir> [--jobs 4] [--only cue_a,cue_b]

Writes <out>/<cue>_<take>.wav (24 kHz mono float). Feed that folder to
tools/audio/radio_fx.py, which writes the game's OGG takes.

Columns: `text` is the subtitle and must stay clean. `tts`, when set, is what
gets spoken instead: pronunciation ("Station oh-three", "dee-con"), extra
"..." beats, expressive punctuation, native Chatterbox-Turbo paralinguistic cues
([sigh], [gasp], [chuckle], [cough]), or a signal_lost line spoken past its cut
so the cut word is real. Any subtitle containing digits needs a `tts` spelling.

Actor-note tags understood here:
    [temp 0.86]      per-line sampling temperature (default depends on priority)
    [speed 0.94]     optional gentle speaking-rate adjustment (0.92..1.06)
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
import time
import zlib
from pathlib import Path

import librosa
import numpy as np
import onnxruntime as ort
import soundfile as sf
from huggingface_hub import hf_hub_download
from transformers import AutoTokenizer

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "tools" / "dispatch" / "script.csv"
DEFAULT_REF = ROOT / "tools" / "dispatch" / "marge_ref.ogg"

MODEL_ID = "ResembleAI/chatterbox-turbo-ONNX"
SAMPLE_RATE = 24000
START_SPEECH_TOKEN = 6561
STOP_SPEECH_TOKEN = 6562
SILENCE_TOKEN = 4299
NUM_KV_HEADS = 16
HEAD_DIM = 64

TEMP_BY_PRIORITY = {"critical": 0.86, "story": 0.80, "teaching": 0.80, "chatter": 0.78}
SPEED_BY_PRIORITY = {"critical": 1.0, "teaching": 1.0, "story": 1.0, "chatter": 1.0}
PAUSE_S = 0.35
CUT_INTO_WORD_S = 0.11
REPETITION_PENALTY = 1.2
TOP_K = 1000
TOP_P = 0.95
MAX_RETRIES = 4
PARA_TAG_RE = re.compile(r"\[(?:sigh|gasp|chuckle|laugh|cough|clear throat|groan|sniff)\]", re.I)

_W_TOKENIZER = None
_W_EMB = None
_W_LM = None
_W_DEC = None
_W_KV_SPECS: list[tuple[str, object]] = []
_W_COND: tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray] | None = None
_W_SEED_OFFSET = 0


def tag(note: str, name: str) -> str | None:
    m = re.search(r"\[" + name + r"[: ]\s*([^\]]+)\]", note)
    return m.group(1).strip() if m else None


def rows(only: set[str] | None):
    with SCRIPT.open(newline="", encoding="utf-8") as f:
        for row in csv.DictReader(f):
            name = f"{row['cue']}_{row['take']}"
            if re.search(r"\d", row["text"]) and not row["tts"].strip():
                raise ValueError(f"{name}: digits in subtitle need a tts spelling")
            if only and row["cue"] not in only and name not in only:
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


def _download_onnx(name: str, dtype: str, cache_dir: str | None, local_only: bool) -> str:
    suffix = "" if dtype == "fp32" else "_quantized" if dtype == "q8" else f"_{dtype}"
    filename = f"{name}{suffix}.onnx"
    kw = {"local_files_only": local_only}
    if cache_dir:
        kw["cache_dir"] = cache_dir
    graph = hf_hub_download(MODEL_ID, subfolder="onnx", filename=filename, **kw)
    hf_hub_download(MODEL_ID, subfolder="onnx", filename=f"{filename}_data", **kw)
    return graph


def _make_session(path: str, threads: int) -> ort.InferenceSession:
    opts = ort.SessionOptions()
    opts.intra_op_num_threads = threads
    opts.inter_op_num_threads = 1
    opts.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
    return ort.InferenceSession(path, sess_options=opts, providers=["CPUExecutionProvider"])


def _encode_reference(
    enc_path: str, ref_path: Path, threads: int
) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    audio, sr = sf.read(ref_path)
    if audio.ndim > 1:
        audio = np.mean(audio, axis=1)
    if sr != SAMPLE_RATE:
        audio = librosa.resample(audio.astype(np.float32), orig_sr=sr, target_sr=SAMPLE_RATE)
    audio_values = audio.astype(np.float32)[np.newaxis, :]
    sess = _make_session(enc_path, threads)
    cond_emb, prompt_token, speaker_embeddings, speaker_features = sess.run(
        None, {"audio_values": audio_values}
    )
    return cond_emb, prompt_token, speaker_embeddings, speaker_features


def _init_worker(
    emb_path: str,
    lm_path: str,
    dec_path: str,
    cache_dir: str | None,
    local_only: bool,
    cond: tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray],
    threads: int,
    seed_offset: int,
) -> None:
    global _W_TOKENIZER, _W_EMB, _W_LM, _W_DEC, _W_KV_SPECS, _W_COND, _W_SEED_OFFSET
    os.environ["OMP_NUM_THREADS"] = str(threads)
    kw = {"local_files_only": local_only}
    if cache_dir:
        kw["cache_dir"] = cache_dir
    _W_TOKENIZER = AutoTokenizer.from_pretrained(MODEL_ID, **kw)
    _W_EMB = _make_session(emb_path, threads)
    _W_LM = _make_session(lm_path, threads)
    _W_DEC = _make_session(dec_path, threads)
    _W_KV_SPECS = [
        (inp.name, np.float16 if inp.type == "tensor(float16)" else np.float32)
        for inp in _W_LM.get_inputs()
        if "past_key_values" in inp.name
    ]
    _W_COND = cond
    _W_SEED_OFFSET = seed_offset


def _sample_token(logits: np.ndarray, rng: np.random.Generator, temperature: float) -> int:
    if temperature <= 0.05:
        return int(np.argmax(logits, axis=-1)[0])
    x = logits[0].astype(np.float64) / temperature
    if 0 < TOP_K < x.shape[0]:
        idx = np.argpartition(x, -TOP_K)[-TOP_K:]
        mask = np.full_like(x, -np.inf)
        mask[idx] = x[idx]
        x = mask
    x -= np.max(x)
    probs = np.exp(x)
    probs /= np.sum(probs)
    if TOP_P < 1.0:
        order = np.argsort(probs)[::-1]
        cum = np.cumsum(probs[order])
        cutoff = np.searchsorted(cum, TOP_P) + 1
        keep = order[: max(1, cutoff)]
        p_keep = probs[keep]
        p_keep /= np.sum(p_keep)
        return int(rng.choice(keep, p=p_keep))
    return int(rng.choice(len(probs), p=probs))


def _trim_edges(audio: np.ndarray, sr: int) -> np.ndarray:
    peak = float(np.max(np.abs(audio)))
    if peak < 1e-5:
        return audio
    active = np.flatnonzero(np.abs(audio) > peak * 10 ** (-42 / 20))
    if not active.size:
        return audio
    pad_l = int(0.025 * sr)
    pad_r = int(0.045 * sr)
    start = max(0, int(active[0]) - pad_l)
    end = min(len(audio), int(active[-1]) + pad_r)
    return audio[start:end].astype(np.float32)


def _synth_segment_once(text: str, temp: float, seed: int, max_tokens: int) -> tuple[np.ndarray, bool]:
    rng = np.random.default_rng(seed)
    cond_emb, prompt_token, speaker_embeddings, speaker_features = _W_COND
    input_ids = _W_TOKENIZER(text, return_tensors="np")["input_ids"].astype(np.int64)
    text_embeds = _W_EMB.run(None, {"input_ids": input_ids})[0]
    inputs_embeds = np.concatenate((cond_emb, text_embeds), axis=1)

    batch_size, seq_len, _ = inputs_embeds.shape
    past_kv = {
        name: np.zeros([batch_size, NUM_KV_HEADS, 0, HEAD_DIM], dtype=dtype)
        for name, dtype in _W_KV_SPECS
    }
    attention_mask = np.ones((batch_size, seq_len), dtype=np.int64)
    position_ids = np.arange(seq_len, dtype=np.int64).reshape(1, -1)

    generated = [START_SPEECH_TOKEN]
    stopped = False
    for step in range(max_tokens):
        outputs = _W_LM.run(
            None,
            {
                "inputs_embeds": inputs_embeds,
                "attention_mask": attention_mask,
                "position_ids": position_ids,
                **past_kv,
            },
        )
        logits = outputs[0][:, -1, :].copy()
        for tok in set(generated):
            if 0 <= tok < logits.shape[-1]:
                if logits[0, tok] < 0:
                    logits[0, tok] *= REPETITION_PENALTY
                else:
                    logits[0, tok] /= REPETITION_PENALTY
        if step < 8:
            logits[0, STOP_SPEECH_TOKEN] = -1e9
        tok = _sample_token(logits, rng, temp)
        generated.append(tok)
        if tok == STOP_SPEECH_TOKEN:
            stopped = True
            break
        inputs_embeds = _W_EMB.run(None, {"input_ids": np.array([[tok]], dtype=np.int64)})[0]
        attention_mask = np.concatenate([attention_mask, np.ones((batch_size, 1), dtype=np.int64)], axis=1)
        position_ids = position_ids[:, -1:] + 1
        for j, (name, _) in enumerate(_W_KV_SPECS):
            past_kv[name] = outputs[1 + j]

    speech_tokens = np.array(
        [generated[1:-1] if stopped else generated[1:]], dtype=np.int64
    )
    if speech_tokens.shape[1] == 0:
        return np.zeros(int(0.2 * SAMPLE_RATE), dtype=np.float32), False
    silence_tokens = np.full((1, 3), SILENCE_TOKEN, dtype=np.int64)
    full_tokens = np.concatenate([prompt_token, speech_tokens, silence_tokens], axis=1)
    wav = _W_DEC.run(
        None,
        {
            "speech_tokens": full_tokens,
            "speaker_embeddings": speaker_embeddings,
            "speaker_features": speaker_features,
        },
    )[0].squeeze(axis=0)
    return _trim_edges(wav, SAMPLE_RATE), stopped


def _synth_segment(text: str, temp: float, base_seed: int) -> tuple[np.ndarray, int]:
    tags = PARA_TAG_RE.findall(text)
    plain = PARA_TAG_RE.sub("", text).strip()
    n_chars = max(1, len(plain))
    n_tags = len(tags)
    min_dur = max(0.32, n_chars * 0.032)
    max_dur = max(2.60, n_chars * 0.135 + 1.45 + 0.65 * n_tags)
    max_tokens = min(650, max(120, int(max_dur * 28) + 40))

    best_wav = None
    best_err = float("inf")
    target_dur = n_chars * 0.068 + 0.45 * n_tags

    for attempt in range(MAX_RETRIES + 1):
        t_cur = max(0.66, temp - 0.04 * attempt)
        wav, stopped = _synth_segment_once(text, t_cur, base_seed + attempt * 7919, max_tokens)
        dur = len(wav) / SAMPLE_RATE
        peak = float(np.max(np.abs(wav))) if len(wav) else 0.0
        ok = stopped and peak > 0.02 and min_dur <= dur <= max_dur
        err = abs(dur - target_dur) + (0.0 if stopped else 10.0)
        if err < best_err:
            best_err = err
            best_wav = wav
        if ok:
            return wav, attempt
    return best_wav, MAX_RETRIES


def _voiced_span(audio: np.ndarray) -> tuple[int, int]:
    peak = float(np.max(np.abs(audio)))
    active = np.flatnonzero(np.abs(audio) > peak * 10 ** (-38 / 20))
    if not active.size:
        return 0, len(audio)
    return int(active[0]), int(active[-1])


def _cut_point(audio: np.ndarray, boundary: int, sr: int) -> int:
    """Find the word gap nearest the estimated boundary, then stop inside the next word."""
    hop = int(0.01 * sr)
    frames = np.sqrt(np.convolve(audio**2, np.ones(2 * hop) / (2 * hop), "same"))[::hop]
    floor = np.max(frames) * 10 ** (-26 / 20)
    at = boundary // hop
    window = max(18, int(len(frames) * 0.12))
    near = slice(max(0, at - window), min(len(frames), at + window))
    gap = near.start + int(np.argmin(frames[near]))
    onset = next((i for i in range(gap, len(frames)) if frames[i] > floor), gap)
    return min(len(audio), onset * hop + int(CUT_INTO_WORD_S * sr))


def _speak(text: str, temp: float, speed: float, pause_s: float, seed: int) -> tuple[np.ndarray, int]:
    pieces: list[np.ndarray] = []
    retries = 0
    for i, seg in enumerate(segments(text)):
        wav, r = _synth_segment(seg, temp, seed + i * 1009)
        retries += r
        if i:
            pieces.append(np.zeros(int(pause_s * SAMPLE_RATE), dtype=np.float32))
        pieces.append(wav)
    audio = np.concatenate(pieces) if pieces else np.zeros(int(0.2 * SAMPLE_RATE), dtype=np.float32)
    speed = float(np.clip(speed, 0.92, 1.06))
    if abs(speed - 1.0) >= 0.025:
        audio = librosa.effects.time_stretch(audio.astype(np.float32), rate=speed).astype(np.float32)
    return audio, retries


def _render_one(args: tuple[dict, str, bool]) -> tuple[str, float, float, float, int, bool]:
    row, out_dir, skip_existing = args
    name = f"{row['cue']}_{row['take']}.wav"
    path = Path(out_dir) / name
    if skip_existing and path.is_file():
        info = sf.info(path)
        return name, info.duration, 0.0, 0.0, 0, True

    t0 = time.perf_counter()
    temp = float(tag(row["actor_note"], "temp") or TEMP_BY_PRIORITY.get(row["priority"], 0.80))
    speed = float(tag(row["actor_note"], "speed") or SPEED_BY_PRIORITY.get(row["priority"], 1.0))
    pause_s = float(tag(row["actor_note"], "pause") or PAUSE_S)
    text = spoken(row)
    seed = (zlib.crc32(name.encode("utf-8")) + _W_SEED_OFFSET) & 0x7FFFFFFF

    audio, retries = _speak(text, temp, speed, pause_s, seed)
    if re.search(r"\[cut\]", row["actor_note"]):
        # Estimate the boundary before the trailing word past the subtitle's "—".
        sub_prefix = speakable(row["text"].rstrip("—"))
        sub_clean = re.sub(r"03\b", "oh-three", sub_prefix)
        full_clean = PARA_TAG_RE.sub("", text).strip()
        ratio = min(0.95, max(0.50, len(sub_clean) / max(1, len(full_clean))))
        v_start, v_end = _voiced_span(audio)
        est_boundary = v_start + int((v_end - v_start) * ratio)
        audio = audio[: _cut_point(audio, est_boundary, SAMPLE_RATE)]

    sf.write(path, audio, SAMPLE_RATE, subtype="FLOAT")
    elapsed = time.perf_counter() - t0
    return name, len(audio) / SAMPLE_RATE, temp, elapsed, retries, False


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", required=True, help="Output folder for 24 kHz mono raw WAVs")
    ap.add_argument("--ref", default=str(DEFAULT_REF), help="Reference voice audio clip")
    ap.add_argument("--models", default="", help="Optional HuggingFace cache dir for model files")
    ap.add_argument("--local-only", action="store_true", help="Do not contact network; use local cache only")
    ap.add_argument("--lm-dtype", choices=("q4", "q8", "fp32"), default="q4")
    ap.add_argument("--dec-dtype", choices=("q4", "q8", "fp32"), default="q8")
    ap.add_argument("--only", default="", help="Comma-separated cue or cue_take filter")
    ap.add_argument("--skip-existing", action="store_true")
    ap.add_argument("--jobs", type=int, default=1)
    ap.add_argument("--seed-offset", type=int, default=0)
    args = ap.parse_args()

    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    ref_path = Path(args.ref)
    if not ref_path.is_file():
        raise FileNotFoundError(f"Reference voice clip not found: {ref_path}")

    cache_dir = args.models or None
    only = {c.strip() for c in args.only.split(",") if c.strip()} or None
    work = [(row, str(out), args.skip_existing) for row in rows(only)]
    if not work:
        print("No matching takes.")
        return

    t_start = time.perf_counter()
    print(f"Preparing {MODEL_ID} (LM={args.lm_dtype}, decoder={args.dec_dtype})...", flush=True)
    enc_path = _download_onnx("speech_encoder", "q8", cache_dir, args.local_only)
    emb_path = _download_onnx("embed_tokens", args.lm_dtype, cache_dir, args.local_only)
    lm_path = _download_onnx("language_model", args.lm_dtype, cache_dir, args.local_only)
    dec_path = _download_onnx("conditional_decoder", args.dec_dtype, cache_dir, args.local_only)
    kw = {"local_files_only": args.local_only}
    if cache_dir:
        kw["cache_dir"] = cache_dir
    AutoTokenizer.from_pretrained(MODEL_ID, **kw)

    total_cpus = os.cpu_count() or 8
    cond = _encode_reference(enc_path, ref_path, max(1, total_cpus // 2))
    print(
        f"Encoded reference {ref_path.name}; rendering {len(work)} takes with jobs={args.jobs}...",
        flush=True,
    )

    total_dur = 0.0
    rendered = 0
    total_retries = 0
    if args.jobs > 1:
        threads = max(1, (total_cpus - 1) // args.jobs)
        with concurrent.futures.ProcessPoolExecutor(
            max_workers=args.jobs,
            initializer=_init_worker,
            initargs=(emb_path, lm_path, dec_path, cache_dir, args.local_only, cond, threads, args.seed_offset),
        ) as pool:
            for name, dur, temp, elapsed, retries, skipped in pool.map(_render_one, work):
                total_dur += dur
                total_retries += retries
                if skipped:
                    print(f"{name:28s} {dur:5.2f}s (skipped)", flush=True)
                else:
                    rendered += 1
                    r_note = f" retries={retries}" if retries else ""
                    print(
                        f"[{rendered:3d}/{len(work)}] {name:28s} {dur:5.2f}s wall={elapsed:5.2f}s temp={temp:.2f}{r_note}",
                        flush=True,
                    )
    else:
        _init_worker(
            emb_path, lm_path, dec_path, cache_dir, args.local_only, cond, max(1, total_cpus // 2), args.seed_offset
        )
        for item in work:
            name, dur, temp, elapsed, retries, skipped = _render_one(item)
            total_dur += dur
            total_retries += retries
            if skipped:
                print(f"{name:28s} {dur:5.2f}s (skipped)", flush=True)
            else:
                rendered += 1
                r_note = f" retries={retries}" if retries else ""
                print(
                    f"[{rendered:3d}/{len(work)}] {name:28s} {dur:5.2f}s wall={elapsed:5.2f}s temp={temp:.2f}{r_note}",
                    flush=True,
                )
    wall_total = time.perf_counter() - t_start
    print(
        f"Done: {len(work)} takes ({rendered} rendered), audio={total_dur:.1f}s, "
        f"wall={wall_total:.1f}s ({wall_total / max(rendered, 1):.2f}s/take), retries={total_retries}",
        flush=True,
    )


if __name__ == "__main__":
    main()
