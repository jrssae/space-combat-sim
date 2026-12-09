#!/usr/bin/env python3
"""Map changed source files to the test files that cover them (M9.5-T19).

Goal: an agent gets its per-task test list from one command instead of guessing.

Usage:
    scripts/tests_for.py FILE...            one test path per line (sorted, deduped)
    scripts/tests_for.py --staged           the files of `git diff --cached --name-only`
    scripts/tests_for.py --base REV         the files changed since REV (`git diff --name-only REV`)
    --gut      print GUT `-gtest=res://...,...` arguments instead (GDScript tests only)
    --python   print the unittest module names instead (Python tests only)

Mapping:
    GDScript   tests naming the file's class_name, loading its res:// path, or called test_<stem>*.gd
    Rust       tests naming the module or one of its #[class(...)] Godot classes, plus the parity and kernel-guard tests
    Python     unittest modules that import the module
    a test     maps to itself
Unknown files are noted on stderr and contribute nothing.
"""

from __future__ import annotations

import argparse
import ast
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GD_TEST_ROOT = "tests"
PY_TEST_DIRS = ("tools/procgen/tests",)
RUST_ROOT = "native/src"
# Every native change must keep these green: the engine-free kernel guard and the parity recordings.
RUST_ALWAYS = ("tests/unit/test_sim_core.gd",)
SKIP_DIRS = {".git", ".godot", ".tools", ".venv", "reports", "assets", "build", "target", "__pycache__"}


def rel(path: Path) -> str:
    return path.relative_to(ROOT).as_posix()


def walk(base: str, suffix: str) -> list[Path]:
    """Files under base with the suffix, skipping build and cache folders."""
    out: list[Path] = []
    start = ROOT / base
    if not start.is_dir():
        return out
    for p in sorted(start.rglob("*" + suffix)):
        if SKIP_DIRS.isdisjoint(p.relative_to(ROOT).parts) and p.is_file():
            out.append(p)
    return out


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace")


class Index:
    """The test files and their text, read once per run."""

    def __init__(self) -> None:
        self.gd = {rel(p): read(p) for p in walk(GD_TEST_ROOT, ".gd") if p.name.startswith("test_") or "fixtures" in p.parts}
        self.gd_tests = {k: v for k, v in self.gd.items() if Path(k).name.startswith("test_")}
        self.py: dict[str, ast.Module | None] = {}
        for d in PY_TEST_DIRS:
            for p in walk(d, ".py"):
                if p.name.startswith("test_"):
                    try:
                        self.py[rel(p)] = ast.parse(read(p))
                    except SyntaxError:
                        self.py[rel(p)] = None

    def gd_naming(self, words: list[str]) -> set[str]:
        """GDScript tests whose text contains any of the words as whole identifiers."""
        pats = [re.compile(r"(?<![A-Za-z0-9_])" + re.escape(w) + r"(?![A-Za-z0-9_])") for w in words if w]
        return {k for k, text in self.gd_tests.items() if any(p.search(text) for p in pats)}

    def gd_loading(self, res_path: str) -> set[str]:
        return {k for k, text in self.gd_tests.items() if res_path in text}


def gd_class_name(path: Path) -> str:
    m = re.search(r"^class_name\s+([A-Za-z_][A-Za-z0-9_]*)", read(path), re.M)
    return m.group(1) if m else ""


def tests_for_gd(path: Path, idx: Index) -> set[str]:
    found = idx.gd_loading("res://" + rel(path))
    cls = gd_class_name(path)
    if cls:
        found |= idx.gd_naming([cls])
    stem = path.stem
    found |= {k for k in idx.gd_tests if Path(k).name.startswith("test_" + stem)}
    return found


def rust_module(path: Path) -> str:
    """The top-level module of a file under native/src (a folder module counts as its folder name)."""
    parts = path.relative_to(ROOT / RUST_ROOT).parts
    return Path(parts[0]).stem


def rust_classes(module: str) -> list[str]:
    """Godot class names the module declares with #[class(...)] (the struct that follows the attribute)."""
    names: list[str] = []
    files = [ROOT / RUST_ROOT / (module + ".rs")] + walk(RUST_ROOT + "/" + module, ".rs")
    for f in files:
        if not f.is_file():
            continue
        text = read(f)
        for m in re.finditer(r"#\[class\([^\]]*\)\]\s*(?:#\[[^\]]*\]\s*)*pub\s+struct\s+([A-Za-z0-9_]+)", text):
            names.append(m.group(1))
            # The Godot-side name is usually the struct name without its Rust prefix (ScsHitSweep -> HitSweep).
            if m.group(1).startswith("Scs"):
                names.append(m.group(1)[3:])
    return names


def tests_for_rust(path: Path, idx: Index) -> set[str]:
    module = rust_module(path)
    found = set(RUST_ALWAYS)
    found |= {k for k in idx.gd_tests if "parity" in Path(k).name}
    found |= idx.gd_naming([module] + rust_classes(module))
    found |= {k for k in idx.gd_tests if Path(k).name.startswith("test_" + module)}
    return found


def py_module_name(path: Path) -> str:
    parts = list(path.relative_to(ROOT).with_suffix("").parts)
    if parts[-1] == "__init__":
        parts.pop()
    return ".".join(parts)


def imports_of(tree: ast.Module) -> set[str]:
    """Every dotted name a module imports, including `from pkg import sub` as pkg.sub."""
    names: set[str] = set()
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            names.update(a.name for a in node.names)
        elif isinstance(node, ast.ImportFrom) and node.module and node.level == 0:
            names.add(node.module)
            names.update(node.module + "." + a.name for a in node.names)
    return names


def tests_for_py(path: Path, idx: Index) -> set[str]:
    mod = py_module_name(path)
    return {k for k, tree in idx.py.items() if tree is not None and mod in imports_of(tree)}


def tests_for_one(name: str, idx: Index) -> tuple[set[str], bool]:
    """The tests for one repo-relative path, and whether the file was recognised."""
    path = (ROOT / name).resolve()
    try:
        r = rel(path)
    except ValueError:
        return set(), False
    path = ROOT / r
    is_test = r.startswith(GD_TEST_ROOT + "/") or any(r.startswith(d + "/") for d in PY_TEST_DIRS)
    if is_test and path.suffix in (".gd", ".py") and path.name.startswith("test_"):
        return {r}, True
    if path.suffix == ".gd" and path.is_file():
        return tests_for_gd(path, idx), True
    if path.suffix == ".rs" and r.startswith(RUST_ROOT + "/"):
        return tests_for_rust(path, idx), True
    if path.suffix == ".py" and r.startswith("tools/"):
        return tests_for_py(path, idx), True
    return set(), False


def git_names(args: list[str]) -> list[str]:
    out = subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True, check=True).stdout
    return [line for line in out.splitlines() if line]


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description="Map changed files to the tests that cover them.")
    ap.add_argument("files", nargs="*")
    ap.add_argument("--staged", action="store_true", help="use `git diff --cached --name-only`")
    ap.add_argument("--base", metavar="REV", help="use `git diff --name-only REV`")
    ap.add_argument("--gut", action="store_true", help="print GUT -gtest= arguments")
    ap.add_argument("--python", action="store_true", help="print unittest module names")
    args = ap.parse_args(argv)

    files = list(args.files)
    if args.staged:
        files += git_names(["diff", "--cached", "--name-only"])
    if args.base:
        files += git_names(["diff", "--name-only", args.base])

    idx = Index()
    tests: set[str] = set()
    for name in files:
        found, known = tests_for_one(name, idx)
        if not known:
            print(f"tests_for.py: note: no mapping for {name}", file=sys.stderr)
        tests |= found

    gd = sorted(t for t in tests if t.endswith(".gd"))
    py = sorted(t for t in tests if t.endswith(".py"))
    if args.gut:
        if gd:
            print("-gtest=" + ",".join("res://" + t for t in gd))
    elif args.python:
        for t in py:
            print(Path(t).with_suffix("").as_posix().replace("/", "."))
    else:
        for t in sorted(tests):
            print(t)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
