#!/usr/bin/env python3
"""Get this checkout's Godot import cache (.godot) ready, running the slow import only when needed.

  python tools/import_assets.py [--godot PATH] [--check] [--force]

A new worktree has no .godot, so the cache is copied from another worktree of this repo first.
Then the tests Godot's own scan uses decide whether anything is stale: files added or removed,
an asset or its .import settings changed, an imported file missing, or a class_name changed.
Exits 0 when the cache is ready. --check only reports (exit 1 if an import is needed).
Godot comes from --godot, $GODOT, or `godot` on PATH.
"""

import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys


ROOT = Path(__file__).resolve().parent.parent
CACHE = Path(".godot/editor/filesystem_cache10")
CLASSES = Path(".godot/global_script_class_cache.cfg")
# File types Godot scans, beyond the ones already in the cache.
SCANNED = {
    ".gd", ".tscn", ".scn", ".tres", ".res", ".gdshader", ".gdshaderinc", ".png", ".jpg", ".jpeg",
    ".webp", ".svg", ".hdr", ".exr", ".ogg", ".wav", ".mp3", ".ttf", ".otf", ".woff2", ".glb",
    ".gltf", ".fbx", ".obj", ".csv",
}
CLASS_NAME = re.compile(r"^class_name[ \t]+(\w+)", re.MULTILINE)
EXTENDS = re.compile(r"^(?:class_name[ \t]+\w+[ \t]+)?extends[ \t]+([\w.\"/:]+)", re.MULTILINE)
CACHED_CLASS = re.compile(r'"base": &"(.*?)",\s*"class": &"(.*?)",.*?"path": "res://(.*?)"', re.DOTALL)


# Windows virus-scans each new file on first use, so a fresh worktree is 10x faster read in parallel.
POOL = ThreadPoolExecutor(16)


def md5(path):
    return hashlib.md5(path.read_bytes()).hexdigest()


def cached_files():
    """{path: md5 of its .import file, or None} from Godot's last scan."""
    files, folder = {}, ""
    for line in (ROOT / CACHE).read_text(encoding="utf-8").splitlines()[1:]:
        if line.startswith("::"):
            folder = line.split("::")[1].removeprefix("res://")
        elif line:
            fields = line.split("::")
            found = re.search(r"([0-9a-f]{32})<>", fields[7])
            files[folder + fields[0]] = found[1] if found else None
    return files


def project_files(suffixes):
    """Files Godot would scan: it skips dot folders and folders holding a .gdignore."""
    found = set()
    for folder, dirs, names in os.walk(ROOT):
        if ".gdignore" in names or (folder != str(ROOT) and "project.godot" in names):
            dirs.clear()
            continue
        dirs[:] = [d for d in dirs if not d.startswith(".")]
        base = Path(folder).relative_to(ROOT)
        found.update((base / n).as_posix() for n in names if Path(n).suffix.lower() in suffixes)
    return found


def import_problem(item):
    path, cached_md5 = item
    settings = ROOT / (path + ".import")
    if not settings.exists() or md5(settings) != cached_md5:
        return f"import settings changed: {path}"
    text = settings.read_text(encoding="utf-8")
    outputs = re.findall(r'"res://(\.godot/imported/[^"]+)"', text)
    if any(not (ROOT / out).exists() for out in outputs):
        return f"imported file missing: {path}"
    if outputs:
        stem = re.match(r"(.+-[0-9a-f]{32})\.", outputs[0])[1]
        record = ROOT / (stem + ".md5")
        if not record.exists() or f'source_md5="{md5(ROOT / path)}"' not in record.read_text(encoding="utf-8"):
            return f"asset changed: {path}"
    return None


def class_problem(files):
    cached = {path: (name, base) for base, name, path in CACHED_CLASS.findall((ROOT / CLASSES).read_text(encoding="utf-8"))}
    current = {}
    scripts = [path for path in files if path.endswith(".gd")]
    sources = POOL.map(lambda path: (ROOT / path).read_text(encoding="utf-8-sig"), scripts)
    for path, source in zip(scripts, sources):
        name, base = CLASS_NAME.search(source), EXTENDS.search(source)
        if name:
            current[path] = (name[1], base[1] if base else "RefCounted")
    changed = sorted(p for p in cached.keys() | current.keys() if cached.get(p) != current.get(p))
    return f"class_name changed: {changed[0]}" if changed else None


def problem():
    """Why an import is needed, or None when the cache is current."""
    if not (ROOT / CACHE).exists() or not (ROOT / CLASSES).exists():
        return "no import cache"
    cached = cached_files()
    files = project_files(SCANNED | {Path(p).suffix.lower() for p in cached})
    moved = sorted(files ^ cached.keys())
    if moved:
        return f"file {'added' if moved[0] in files else 'removed'}: {moved[0]}"
    imported = [item for item in cached.items() if item[1]]
    return next(filter(None, POOL.map(import_problem, imported)), None) or class_problem(files)


def copy_tree(source, target):
    """Folder attributes are not copied: a read-only one would block removing the worktree."""
    copies = []
    for folder, _, names in os.walk(source):
        to = target / Path(folder).relative_to(source)
        to.mkdir(parents=True)
        copies += [POOL.submit(shutil.copyfile, Path(folder) / n, to / n) for n in names]
    for copy in copies:
        copy.result()


def seed():
    """Copy the cache from another worktree. The main one is listed first."""
    listing = subprocess.run(["git", "worktree", "list", "--porcelain"], cwd=ROOT, capture_output=True, text=True).stdout
    for line in listing.splitlines():
        source = Path(line.removeprefix("worktree "))
        if not line.startswith("worktree ") or source.resolve() == ROOT or not (source / CACHE).exists():
            continue
        partial = ROOT / ".godot.partial"
        shutil.rmtree(partial, ignore_errors=True)
        copy_tree(source / ".godot", partial)
        partial.rename(ROOT / ".godot")
        print(f"import: copied the cache from {source}")
        return


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--godot", default=os.environ.get("GODOT") or shutil.which("godot"))
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--force", action="store_true")
    args = parser.parse_args()
    if not (ROOT / ".godot").exists() and not args.check:
        seed()
    why = "forced" if args.force else problem()
    if why is None:
        print("import: up to date")
        return 0
    print(f"import: needed, {why}", flush=True)
    if args.check:
        return 1
    if not args.godot:
        sys.exit("import: set GODOT or pass --godot with the Godot 4.7.2 console binary")
    return subprocess.run([args.godot, "--headless", "--path", str(ROOT), "--import"], stdin=subprocess.DEVNULL).returncode


if __name__ == "__main__":
    sys.exit(main())
