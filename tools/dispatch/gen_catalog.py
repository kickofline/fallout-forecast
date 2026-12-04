"""Build the exported cue table from the dispatcher recording script."""
from __future__ import annotations

import csv
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BANK = ROOT / "assets/audio/dispatch"
PRIORITIES = ("chatter", "story", "teaching", "critical")
DISTRICTS = ("district=pinecrest", "district=harbor", "district=maple_hollow")
CONDITIONS = {"", "solo", "coop", "first_run", *DISTRICTS}
# Subtitles stay clean; pronunciation spellings belong in the tts column.
PHONETIC = re.compile(r"\b(oh-three|dee-con|o'clock\s+\d)", re.I)
PET_NAMES = re.compile(r"\b(hon|hun|honey|sweetie|sweetheart|darling|dear|kid|kiddo|pumpkin)\b", re.I)


def main() -> None:
    cues = {}
    seen = set()
    with (ROOT / "tools/dispatch/script.csv").open(newline="", encoding="utf-8") as file:
        for row in csv.DictReader(file):
            cue, take = row["cue"], row["take"]
            name = f"{cue}_{take}"
            text = row["text"].strip()
            condition = row["conditions"].strip()
            priority = PRIORITIES.index(row["priority"])
            if name in seen or not re.fullmatch(r"[a-z][a-z0-9_]*_[1-9][0-9]*", name):
                raise ValueError(f"Duplicate or invalid take name: {name}")
            if not text or condition not in CONDITIONS:
                raise ValueError(f"Missing text or unknown condition: {name}")
            # A literal Halloween parade float, never a form of address.
            if PET_NAMES.search(text.replace("the pumpkin", "the parade float")):
                raise ValueError(f"Pet name in {name}")
            if PHONETIC.search(text) or re.search(r"\[(tts|speed|pause|cut)\b", text):
                raise ValueError(f"TTS spelling or tag in subtitle {name}")
            if not (BANK / f"{name}.ogg").is_file():
                raise FileNotFoundError(f"Missing radio master: {name}.ogg")
            seen.add(name)
            entry = cues.setdefault(cue, {"priority": priority, "takes": []})
            if entry["priority"] != priority:
                raise ValueError(f"Inconsistent priority within {cue}")
            entry["takes"].append({"file": name, "when": condition, "text": text})
    (BANK / "catalog.json").write_text(
        json.dumps(cues, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8"
    )
    print(f"{len(cues)} cues, {len(seen)} takes")


if __name__ == "__main__":
    main()
