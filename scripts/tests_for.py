#!/usr/bin/env python3
"""Map changed source files to the test files that cover them.

Goal: an agent gets its per-task test list from one command instead of guessing.

Usage:
    scripts/tests_for.py FILE...            one test path per line (sorted, deduped); "(indirect)" marks a test found by following
                                            who uses the file, not by naming it; a Rust change adds a final `run:` line for cargo
    scripts/tests_for.py --staged           the files of `git diff --cached --name-only`
    scripts/tests_for.py --base REV         the files changed since REV (`git diff --name-only REV`)
    --gut      print GUT `-gtest=res://...,...` arguments instead (GDScript tests only)
    --python   print the unittest module names instead (Python tests only)

Mapping:
    GDScript   tests naming the file's class_name (or autoload name), loading its res:// path, or called test_<stem>*.gd; else the tests of the files
               that use it, level by level, until some are found
    Rust       tests naming the module's file or one of its #[class(...)] Godot classes (full struct name), plus the parity and
               kernel-guard tests; with no more specific test, the nearest tests of the GDScript wrappers naming the class (or the
               class a `#[godot_api(secondary)]` impl extends), else of the modules that use it; `cargo test` covers the in-file tests
    Python     unittest modules that import the module (or are called test_<stem>.py); else the same walk up its importers
    a test     maps to itself
Unknown files are noted on stderr and contribute nothing; a known file with no test gets a warning naming the run to try.
"""

from __future__ import annotations

import argparse
import ast
import re
import subprocess
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GD_TEST_ROOT = "tests"
GD_DIRS = ("src", "tests", "scripts", "data", "tools", "addons/scs_export")
PY_TEST_DIRS = ("tools/procgen/tests",)
PY_DIRS = ("tools", "scripts")
RUST_ROOT = "native/src"
# Every native change must keep these green: the engine-free kernel guard and the parity recordings.
RUST_ALWAYS = ("tests/unit/test_sim_core.gd",)
CARGO_LINE = "cd native && cargo test --release --lib"
SKIP_ANYWHERE = {".git", ".godot", ".venv", "target", "__pycache__", ".claude"}
SKIP_TOP = {".tools", "reports", "assets", "build"}  # top level only: tools/procgen/assets is source
IDENT = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
RES_GD = re.compile(r"res://[^\"'\s)]+\.gd")
AUTOLOAD = re.compile(r'^(\w+)="\*?res://([^"]+\.gd)"', re.M)

Found = tuple[set[str], set[str]]  # (tests found by name, tests found by walking up the users)


def rel(path: Path) -> str:
    return path.relative_to(ROOT).as_posix()


def walk(base: str, suffix: str) -> list[Path]:
    """Files under base with the suffix, skipping build and cache folders."""
    start = ROOT / base
    if not start.is_dir():
        return []
    return [p for p in sorted(start.rglob("*" + suffix))
            if SKIP_ANYWHERE.isdisjoint(p.relative_to(ROOT).parts) and p.relative_to(ROOT).parts[0] not in SKIP_TOP
            and p.is_file()]


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace")


def py_module_name(path: Path) -> str:
    parts = list(path.relative_to(ROOT).with_suffix("").parts)
    if parts[-1] == "__init__":
        parts.pop()
    return ".".join(parts)


def imports_of(tree: ast.Module, module: str, is_package: bool) -> set[str]:
    """Every dotted module a file imports (absolute, relative, `from pkg import sub` as pkg.sub, importlib by literal string)."""
    names: set[str] = set()
    package = module.split(".") if is_package else module.split(".")[:-1]
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            names.update(a.name for a in node.names)
        elif isinstance(node, ast.ImportFrom):
            if node.level:
                base = package[: len(package) - (node.level - 1)]
                mod = ".".join(base + (node.module.split(".") if node.module else []))
            else:
                mod = node.module or ""
            if mod:
                names.add(mod)
                names.update(mod + "." + a.name for a in node.names)
        elif isinstance(node, ast.Call) and node.args and isinstance(node.args[0], ast.Constant) \
                and isinstance(node.args[0].value, str):
            func = node.func
            called = func.attr if isinstance(func, ast.Attribute) else getattr(func, "id", "")
            if called in ("import_module", "__import__"):
                names.add(node.args[0].value)
    return names


class Index:
    """Every GDScript and Python file's text and use-graph, read once per run."""

    def __init__(self) -> None:
        self.gd = {rel(p): read(p) for d in GD_DIRS for p in walk(d, ".gd")}
        self.gd_tests = {k for k in self.gd if k.startswith(GD_TEST_ROOT + "/") and Path(k).name.startswith("test_")}
        self.gd_class = {k: m.group(1) for k, t in self.gd.items() if (m := re.search(r"^class_name\s+(\w+)", t, re.M))}
        # An autoload is reached by its project.godot name, so that name counts like a class_name.
        names = dict(self.gd_class)
        project = ROOT / "project.godot"
        section = read(project).split("[autoload]", 1)[-1].split("\n[", 1)[0] if project.is_file() else ""
        self.gd_autoload = {path: name for name, path in AUTOLOAD.findall(section) if path in self.gd}
        self.gd_names: dict[str, set[str]] = defaultdict(set)
        for k, name in [*self.gd_class.items(), *self.gd_autoload.items()]:
            self.gd_names[k].add(name)
        classes = {n for ns in self.gd_names.values() for n in ns}
        self.gd_idents = {k: set(IDENT.findall(t)) for k, t in self.gd.items()}
        self.users_of_class: dict[str, set[str]] = defaultdict(set)
        self.users_of_path: dict[str, set[str]] = defaultdict(set)
        for k, text in self.gd.items():
            for name in self.gd_idents[k] & classes:
                self.users_of_class[name].add(k)
            for res in RES_GD.findall(text):
                self.users_of_path[res[len("res://"):]].add(k)
        self.rust_text: dict[str, str] = {}
        for p in walk(RUST_ROOT, ".rs"):
            name = rust_module(p)
            if name != "lib":
                self.rust_text[name] = self.rust_text.get(name, "") + read(p)
        self.py_text: dict[str, str] = {}
        self.py_tree: dict[str, ast.Module | None] = {}
        for d in PY_DIRS:
            for p in walk(d, ".py"):
                self.py_text[rel(p)] = read(p)
                try:
                    self.py_tree[rel(p)] = ast.parse(self.py_text[rel(p)])
                except SyntaxError:
                    self.py_tree[rel(p)] = None
        self.py_tests = {k for k in self.py_tree if any(k.startswith(d + "/") for d in PY_TEST_DIRS)
                         and Path(k).name.startswith("test_")}
        self.py_users: dict[str, set[str]] = defaultdict(set)
        modules = {py_module_name(ROOT / k): k for k in self.py_tree}
        for k, tree in self.py_tree.items():
            if tree is None:
                continue
            for name in imports_of(tree, py_module_name(ROOT / k), Path(k).name == "__init__.py"):
                if name in modules and modules[name] != k:
                    self.py_users[modules[name]].add(k)

    def gd_users(self, path: str) -> set[str]:
        """The GDScript files that name the file's class_name or load its res:// path."""
        users = set(self.users_of_path.get(path, ()))
        for name in self.gd_names.get(path, ()):
            users |= self.users_of_class.get(name, set())
        users.discard(path)
        return users


def walk_up(start: str | set[str], users, tests: set[str]) -> set[str]:
    """The tests among the nearest users of a file: widen one level of users at a time and stop at the first level with tests."""
    seen = {start} if isinstance(start, str) else set(start)
    frontier = set(seen)
    while frontier:
        level = set().union(*(users(f) for f in frontier)) - seen
        if level & tests:
            return level & tests
        seen |= level
        frontier = level - tests
    return set()


def tests_for_gd(path: str, idx: Index) -> Found:
    direct = idx.gd_users(path) & idx.gd_tests
    stem = Path(path).stem
    direct |= {k for k in idx.gd_tests if Path(k).name.startswith("test_" + stem)}
    if direct:
        return direct, set()
    return set(), walk_up(path, idx.gd_users, idx.gd_tests)


def rust_module(path: Path) -> str:
    """The top-level module of a file under native/src (a folder module counts as its folder name)."""
    return Path(path.relative_to(ROOT / RUST_ROOT).parts[0]).stem


def rust_classes(module: str) -> tuple[list[str], list[str]]:
    """(Godot classes the module declares with #[class(...)], classes it only extends with #[godot_api(secondary)] impl).

    Full struct names only: a prefix-stripped form (ScsSimCore -> SimCore) collides with GDScript classes.
    """
    own: list[str] = []
    extended: list[str] = []
    for f in [ROOT / RUST_ROOT / (module + ".rs")] + walk(RUST_ROOT + "/" + module, ".rs"):
        if f.is_file():
            text = read(f)
            own += re.findall(r"#\[class\([^\]]*\)\]\s*(?:#\[[^\]]*\]\s*)*pub\s+struct\s+([A-Za-z0-9_]+)", text)
            extended += re.findall(r"#\[godot_api\(secondary\)\]\s*impl\s+([A-Za-z0-9_]+)", text)
    return own, extended


def rust_own_tests(module: str, idx: Index) -> Found:
    """Tests that name the Rust module or its Godot classes (direct), and the nearest tests of the GDScript wrappers naming them."""
    own, extended = rust_classes(module)
    # The bare module name is too common an identifier (rows, constants), so a test names a module by its file instead.
    file_ref = re.compile(r"(?<![A-Za-z0-9_])" + re.escape(module) + r"\.rs\b|native/src/" + re.escape(module) + r"\b")
    direct = {k for k in idx.gd_tests if idx.gd_idents[k] & set(own) or file_ref.search(idx.gd[k])}
    direct |= {k for k in idx.gd_tests if Path(k).name.startswith("test_" + module)}
    # A GDScript wrapper that names the full Rust class is the class's user, so its tests cover the Rust file too.
    if direct - rust_always(idx):
        return direct, set()  # tests naming the module are closer than its wrappers' tests
    wrappers = {k for k, idents in idx.gd_idents.items() if k not in idx.gd_tests and idents & {*own, *extended}}
    wrapped = set().union(*(tests_for_gd(w, idx)[0] for w in wrappers)) if wrappers else set()
    if wrappers and not (wrapped - direct):
        wrapped = walk_up(wrappers, idx.gd_users, idx.gd_tests)
    return direct, wrapped - direct


def rust_users(module: str, idx: Index) -> set[str]:
    """Other top-level native modules whose text names the module (lib.rs only declares them all, so it does not count)."""
    pat = re.compile(r"(?<![A-Za-z0-9_])" + re.escape(module) + r"(?![A-Za-z0-9_])")
    return {m for m, text in idx.rust_text.items() if m != module and pat.search(text)}


def rust_always(idx: Index) -> set[str]:
    """The tests every native change runs: the kernel guard and the parity recordings."""
    return set(RUST_ALWAYS) | {k for k in idx.gd_tests if "parity" in Path(k).name}


def tests_for_rust(path: Path, idx: Index) -> Found:
    module = rust_module(path)
    always = rust_always(idx)
    direct, wrapped = rust_own_tests(module, idx)
    if not ((direct | wrapped) - always):
        # A kernel is tested through the module that uses it: widen one level of users at a time.
        seen, frontier = {module}, {module}
        while frontier and not (wrapped - always):
            level = set().union(*(rust_users(m, idx) for m in frontier)) - seen
            for user in sorted(level):
                found = rust_own_tests(user, idx)
                wrapped |= found[0] | found[1]
            seen |= level
            frontier = level
    return always | direct, wrapped - direct - always


def tests_for_py(path: Path, idx: Index) -> Found:
    r = rel(path)
    stem = path.stem
    direct = {k for k in idx.py_tests if k in idx.py_users.get(r, ())}
    direct |= {k for k in idx.py_tests if Path(k).name == f"test_{stem}.py"}
    # A script is loaded by file name (importlib's spec_from_file_location), not by package path.
    if r.startswith("scripts/"):
        quoted = re.compile(r"[\"']" + re.escape(stem) + r"\.py[\"']|scripts/" + re.escape(stem) + r"\.py")
        direct |= {k for k in idx.py_tests if quoted.search(idx.py_text[k])}
        direct |= {k for k in idx.py_tests if idx.py_tree[k] and stem in imports_of(idx.py_tree[k], py_module_name(ROOT / k), False)}
    if direct:
        return direct, set()
    return set(), walk_up(r, lambda f: idx.py_users.get(f, set()), idx.py_tests)


def tests_for_one(name: str, idx: Index) -> tuple[Found, bool]:
    """The tests for one repo-relative path, and whether the file was recognised."""
    path = (ROOT / name).resolve()
    try:
        r = rel(path)
    except ValueError:
        return (set(), set()), False
    path = ROOT / r
    in_test_dir = r.startswith(GD_TEST_ROOT + "/") or any(r.startswith(d + "/") for d in PY_TEST_DIRS)
    if in_test_dir and path.suffix in (".gd", ".py") and path.name.startswith("test_"):
        return ({r}, set()), True
    if path.suffix == ".gd" and path.is_file():
        return tests_for_gd(r, idx), True
    if path.suffix == ".rs" and r.startswith(RUST_ROOT + "/"):
        return tests_for_rust(path, idx), True
    if path.suffix == ".py" and r.startswith(tuple(d + "/" for d in PY_DIRS)):
        return tests_for_py(path, idx), True
    return (set(), set()), False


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
    direct: set[str] = set()
    indirect: set[str] = set()
    cargo = False
    for name in files:
        (d, i), known = tests_for_one(name, idx)
        if not known:
            print(f"tests_for.py: note: no mapping for {name}", file=sys.stderr)
            continue
        if not (d | i) or (name.endswith(".rs") and not ((d | i) - rust_always(idx))):
            print(f"tests_for.py: warning: no tests found for {name}; run the area of its folder "
                  f"(scripts/run_tests.sh --area <name>) or scripts/run_tests.sh --quick", file=sys.stderr)
        cargo = cargo or name.endswith(".rs")
        direct |= d
        indirect |= i
    tests = direct | indirect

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
            print(t + (" (indirect)" if t not in direct else ""))
    if cargo:
        # Rust tests live in the files themselves (#[cfg(test)], tests.rs), which only cargo runs.
        if args.gut or args.python:
            print(f"tests_for.py: run: {CARGO_LINE}", file=sys.stderr)
        else:
            print(f"run: {CARGO_LINE}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
