#!/usr/bin/env python3
"""Lint project GDScript. Use --write-baseline to record legacy debt after review."""

import argparse
from bisect import bisect_right
from collections import Counter
import json
import os
from pathlib import Path
import re
import sys


ROOT = Path(__file__).resolve().parent.parent
BASELINE = ROOT / "tools/lint_baseline.json"
MAX_FILE_LINES = 500
MAX_FUNCTION_LINES = 60
MAX_BRANCHES = 15
THEMES = {
    "ui/broadcast_ui.gd", "ui/front_end/front_end_theme.gd", "ui/run_menus/run_theme.gd"
}
NATIVE_HOOKS = {
    "_init", "_ready", "_enter_tree", "_exit_tree", "_notification", "_process",
    "_physics_process", "_input", "_shortcut_input", "_unhandled_input",
    "_unhandled_key_input", "_gui_input", "_draw", "_get", "_set", "_get_property_list",
}
NON_CODE = re.compile(
    r'"""(?:\\.|(?!""").)*"""|'
    r"'''(?:\\.|(?!''').)*'''|"
    r'"(?:\\.|[^"\\\n])*"|'
    r"'(?:\\.|[^'\\\n])*'|"
    r"#[^\n]*",
    re.DOTALL,
)
FUNCTION = re.compile(r"\bfunc(?:[ \t]+(\w+))?\s*\(")
BARE_CONTAINER = re.compile(r"(?::|->)\s*(Array|Dictionary)\b(?!\s*[\[\(.])")
BRANCH = re.compile(r"\b(?:if|elif|for|while|and|or|when)\b")
PATTERN = re.compile(r"((?:\w+\.)*\w+)\.(\w+)")
PLACEHOLDER = re.compile(r"\b(?:TODO|FIXME)\b")
RULES = {
    "untyped-var": (r"\bvar[ \t]+\w+[ \t]*(?:=(?!=)|(?=[;\n]|\Z))", "type the variable"),
    "untyped-loop": (r"\bfor\s+\w+\s+in\b", "type the loop variable"),
    "dynamic-access": (
        r'\b(?:has_method|get_meta|has_meta)\s*\(|\.\s*(?:get|set)\s*\(\s*&?[\x01\x02]',
        "use a typed property or method",
    ),
    "host-check": (r"\bmultiplayer\s*\.\s*is_server\s*\(", "use Net.is_host()"),
    "raw-style": (
        r"\bColor\s*\(\s*\x02|\bStyleBoxFlat\s*\.\s*new\s*\(",
        "use the shared theme",
    ),
    # One finding per line that packs another statement after `;` (strings and comments are masked).
    "semicolon-pack": (r"(?m)^[^\n;]*;[ \t]*\S", "put one statement per line"),
}
RULES = {rule: (re.compile(pattern), message) for rule, (pattern, message) in RULES.items()}


class Script:
    def __init__(self, path, source):
        self.path = path
        self.source = source
        self.issues = []
        self.starts = [0, *(m.end() for m in re.finditer("\n", source))]
        self.code = NON_CODE.sub(self.mask, source)
        self.lines = self.code.splitlines()
        self.stripped = [line.strip() for line in self.lines]
        self.indents = [len(line.expandtabs(4)) - len(line.lstrip()) for line in self.lines]
        self.functions = list(FUNCTION.finditer(self.code))
        self.classes = []
        for match in re.finditer(r"(?m)^[ \t]*class[ \t]+(\w+)\b", self.code):
            row = self.row(match.start())
            self.classes.append((row, self.block_end(row, row), self.scope(row) + match[1] + "."))
        self.enums = {}
        for match in re.finditer(r"\benum\s+(\w+)\s*{([^}]*)}", self.code):
            name = self.scope(self.row(match.start())) + match[1]
            self.enums[name] = {item.strip().split()[0].split("=")[0]
                                for item in split_level(match[2]) if item.strip()}

    def row(self, offset):
        return bisect_right(self.starts, offset) - 1

    def add(self, offset, rule, message, count=1):
        self.issues.append((self.row(offset) + 1, rule, message, count))

    def mask(self, match):
        token = match[0]
        blank = re.sub(r"[^\n]", " ", token)
        if token.startswith("#"):
            for placeholder in PLACEHOLDER.finditer(token):
                self.add(match.start() + placeholder.start(), "placeholder", f"remove {placeholder[0]}")
            return blank
        # Keep string arguments visible to API checks without scanning their contents as code.
        return ("\x02" if token.lstrip(token[0]).startswith("#") else "\x01") + blank[1:]

    def scope(self, row):
        return next((name for start, end, name in reversed(self.classes) if start < row < end), "")

    def block_end(self, start, header_end):
        end = header_end + 1
        for row in range(end, len(self.lines)):
            if self.stripped[row]:
                if self.indents[row] <= self.indents[start]:
                    break
                end = row + 1
        return end


def split_level(text):
    """Split a parameter, enum member, or pattern list at top-level commas."""
    depth = 0
    start = 0
    for token in re.finditer(r"[()[\]{},]", text):
        if token[0] in "([{":
            depth += 1
        elif token[0] in ")]}":
            depth -= 1
        elif depth == 0:
            yield text[start:token.start()]
            start = token.end()
    yield text[start:]


def signature_end(code, start):
    depth = 1
    for token in re.compile(r"[()]").finditer(code, start):
        depth += 1 if token[0] == "(" else -1
        if depth == 0:
            return token.start()
    return None


def header_end(script, row):
    """Last row of a block header that may wrap, e.g. `match (\n\ta,\n):`; None if no block opens."""
    depth = 0
    for current in range(row, len(script.lines)):
        for char in script.lines[current]:
            depth += (char in "([{") - (char in ")]}")
        line = script.stripped[current]
        if depth <= 0 and line.endswith(":"):
            return current
        if depth <= 0 and not line.endswith("\\"):
            return None
    return None


def lint_matches(script, known_enums):
    branch_rows = Counter()
    for row, line in enumerate(script.stripped):
        if not re.match(r"match\b", line) or (header := header_end(script, row)) is None:
            continue
        end = script.block_end(row, header)
        if end == header + 1:
            continue
        indent = min(script.indents[i] for i in range(header + 1, end) if script.stripped[i])
        members = {}
        fallback = False
        for arm in range(header + 1, end):
            if script.indents[arm] != indent or not script.stripped[arm]:
                continue
            branch_rows[arm] += 1
            pattern = script.stripped[arm].split(":", 1)[0]
            pattern, guard, _ = pattern.partition(" when ")
            for item in split_level(pattern):
                item = item.strip()
                if not guard and (item == "_" or re.fullmatch(r"var\s+\w+", item)):
                    fallback = True
                if case := PATTERN.fullmatch(item):
                    covered = members.setdefault(case[1], set())
                    if not guard:
                        covered.add(case[2])
        if not fallback and len(members) == 1:
            name, covered = next(iter(members.items()))
            scope = script.scope(row)
            while scope and scope + name not in script.enums:
                scope = scope.rstrip(".").rpartition(".")[0]
                scope = scope + "." if scope else ""
            values = script.enums.get(scope + name, known_enums.get(name, set()))
            if missing := values - covered:
                script.add(script.starts[row], "enum-match", f"{name} omits {', '.join(sorted(missing))}")
    return branch_rows


def lint_script(script, known_enums, inherited_methods):
    path, code = script.path, script.code
    script_lines = len(script.lines)
    if script_lines > MAX_FILE_LINES:
        script.add(0, "file-length", f"{script_lines} lines (limit {MAX_FILE_LINES})",
                   script_lines - MAX_FILE_LINES)

    for rule, (pattern, message) in RULES.items():
        if (rule == "host-check" and path == "game/net.gd") or (rule == "raw-style" and path in THEMES):
            continue
        for match in pattern.finditer(code):
            script.add(match.start(), rule, message)

    match_branches = lint_matches(script, known_enums)
    mesh_annotations = set()
    for function in script.functions:
        offset = function.start()
        end = signature_end(code, function.end())
        if end is None:
            continue
        for param in split_level(code[function.end():end]):
            if param.strip() and not re.match(r"\s*\w+\s*:", param):
                script.add(offset, "untyped-parameter", f"type parameter {param.split('=')[0].strip()}")
        suffix = re.match(r"\s*(->\s*[\w.]+(?:\s*\[[^]]*\])?)?\s*:", code[end + 1:])
        if suffix is None:
            continue
        if suffix[1] is None:
            script.add(offset, "untyped-return", "declare the return type")

        row, header_end = script.row(offset), script.row(end + suffix.end())
        end_row = script.block_end(row, header_end)
        start = script.starts[row]
        stop = script.starts[end_row] if end_row < len(script.starts) else len(code)
        block = code[start:stop]
        if "Mesh.ARRAY_" in block:
            mesh_names = set(re.findall(r"\b(\w+)\s*(?:\[\s*Mesh\.ARRAY_|\.resize\s*\(\s*Mesh\.ARRAY_MAX)", block))
            mesh_return = any(re.search(rf"\breturn\s+{name}\b", block) for name in mesh_names)
            for annotation in BARE_CONTAINER.finditer(block):
                prefix = block[:annotation.start()]
                name = re.search(r"(\w+)\s*$", prefix)
                if annotation[1] == "Array" and (
                    (name and name[1] in mesh_names) or (prefix.rstrip().endswith(")") and mesh_return)
                ):
                    mesh_annotations.add(start + annotation.start())

        if function[1] is None:
            continue  # Lambda bodies count toward their enclosing function.
        loc = end_row - row
        branches = len(BRANCH.findall(block)) + sum(match_branches[i] for i in range(row, end_row))
        for rule, value, limit, unit in (
            ("function-length", loc, MAX_FUNCTION_LINES, "lines"),
            ("function-branches", branches, MAX_BRANCHES, "branches"),
        ):
            if value > limit:
                script.add(offset, rule, f"{function[1]} has {value} {unit} (limit {limit})", value - limit)
        body = code[end + 1 + suffix.end():stop].strip()
        if body == "pass" and function[1] not in NATIVE_HOOKS | inherited_methods:
            script.add(offset, "stub", f"implement {function[1]} instead of using pass")

    if not (path.startswith(("game/open_protocol/", "tools/open_protocol/"))
            or re.fullmatch(r"game/thin_[^/]*\.gd", path)):
        for annotation in BARE_CONTAINER.finditer(code):
            if annotation.start() not in mesh_annotations:
                script.add(annotation.start(), "bare-container", f"parameterize {annotation[1]}")


def project_scripts():
    for parent, dirs, files in os.walk(ROOT):
        dirs[:] = sorted(name for name in dirs if not name.startswith(".") and name not in {"android", "build"})
        if ".gdignore" in files:
            dirs.clear()
            continue
        for name in sorted(files):
            if name.endswith(".gd"):
                path = Path(parent, name)
                yield Script(path.relative_to(ROOT).as_posix(), path.read_text(encoding="utf-8-sig"))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--write-baseline", action="store_true", help="record current counts")
    mode.add_argument("--strict", nargs="+", metavar="PATH", help="require zero issues in these files or directories")
    args = parser.parse_args()

    scripts = {script.path: script for script in project_scripts()}
    strict = set()
    for path in args.strict or []:
        resolved = Path(path).resolve()
        matches = {name for name in scripts if (ROOT / name).is_relative_to(resolved)}
        if not matches:
            parser.error(f"no project GDScript matches {path}")
        strict.update(matches)

    names = dict(re.findall(r'(?m)^(\w+)="\*?res://([^"\n]+\.gd)"$', (ROOT / "project.godot").read_text(encoding="utf-8")))
    for script in scripts.values():
        if name := re.search(r"(?m)^class_name\s+(\w+)", script.code):
            names[name[1]] = script.path
    enums = {f"{name}.{enum}": members for name, path in names.items() if path in scripts
             for enum, members in scripts[path].enums.items()}

    counts = {}
    for script in scripts.values():
        inherited = set()
        visited = {script.path}
        ancestor = script
        while parent := re.search(r'''(?m)^extends\s+(?:["']res://([^"']+)["']|(\w+))''', ancestor.source):
            parent_path = parent[1] or names.get(parent[2])
            if parent_path not in scripts or parent_path in visited:
                break
            visited.add(parent_path)
            ancestor = scripts[parent_path]
            inherited.update(func[1] for func in ancestor.functions if func[1] and ancestor.row(func.start()) >= 0
                             and ancestor.indents[ancestor.row(func.start())] == 0)
        lint_script(script, enums, inherited)
        if script.issues:
            tally = Counter()
            for _, rule, _, count in script.issues:
                tally[rule] += count
            counts[script.path] = dict(tally)

    if args.write_baseline:
        BASELINE.write_text(json.dumps(counts, indent=2, sort_keys=True) + "\n", encoding="utf-8", newline="\n")
        print(f"Baseline written for {len(counts)} files.")
        return 0

    baseline = json.loads(BASELINE.read_text(encoding="utf-8"))
    regressions = 0
    for path, tally in sorted(counts.items()):
        allowed = {} if path in strict else baseline.get(path, {})
        for rule, count in sorted(tally.items()):
            limit = allowed.get(rule, 0)
            if count <= limit:
                continue
            regressions += count - limit
            for line, issue_rule, message, _ in sorted(scripts[path].issues):
                if issue_rule == rule:
                    print(f"{path}:{line}: [{rule}] {message}")
            print(f"  {path}: {rule} {count} > {limit} allowed")
    print(f"Lint {'FAILED' if regressions else 'OK'}: {len(scripts)} scripts, "
          f"{len(counts)} with lint findings, {len(strict)} strict, {regressions} over baseline.")
    return int(regressions > 0)


if __name__ == "__main__":
    sys.exit(main())
