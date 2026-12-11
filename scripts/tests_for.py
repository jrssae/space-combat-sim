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
               that use it, level by level, until some are found; a test counts what the scripts it extends name or load as its own
    Rust       tests naming the module's file or one of its #[class(...)] Godot classes in code (comments ignored), plus the tests
               of the GDScript wrapper named for those classes, the tests named for the stem of a `#[godot_api(secondary)]` module
               (blast_rows -> test_blast*), the kernel guard and the tests that read the parity recordings; else the tests of the
               modules that use it; `cargo test` covers the in-file tests
    Python     unittest modules that import the module (or are called test_<stem>.py), counting what a test's helper modules import
               as its own; a file taking the module's names through a re-export (hull.py's wedge names) uses it, and that
               file's tests count too; else the same walk up its importers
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
GD_FIXTURES = GD_TEST_ROOT + "/fixtures"
GD_DIRS = ("src", "tests", "scripts", "data", "tools", "addons/scs_export")
PY_TEST_DIRS = ("tools/procgen/tests",)
PY_DIRS = ("tools", "scripts")
RUST_ROOT = "native/src"
# Every native change must keep these green: the engine-free kernel guard, the list of every native file in it or among
# the shells, and the parity recordings.
RUST_ALWAYS = ("tests/unit/test_sim_core.gd", "tests/unit/test_native_completeness.gd")
CARGO_LINE = "cd native && cargo test --release --lib"
SKIP_ANYWHERE = {".git", ".godot", ".venv", "target", "__pycache__", ".claude"}
SKIP_TOP = {".tools", "reports", "assets", "build"}  # top level only: tools/procgen/assets is source
IDENT = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
RES_GD = re.compile(r"res://[^\"'\s)]+\.gd")
# A string literal or a comment; a comment is dropped and a string kept so `#` inside a string survives.
GD_STRING_OR_COMMENT = re.compile(r"\"(?:\\.|[^\"\\\n])*\"|'(?:\\.|[^'\\\n])*'|#[^\n]*")
RS_COMMENT = re.compile(r"//[^\n]*")
EXTENDS = re.compile(r'^extends\s+(?:"res://([^"]+\.gd)"|(\w+))', re.M)
AUTOLOAD = re.compile(r'^(\w+)="\*?res://([^"]+\.gd)"', re.M)

Found = tuple[set[str], set[str]]  # (tests found by name, tests found by walking up the users)


def gd_code(text: str) -> str:
    """GDScript text without comments, so a name in prose is not a reference."""
    return GD_STRING_OR_COMMENT.sub(lambda m: m.group(0) if m.group(0)[0] in "\"'" else "", text)


def gd_parent(text: str, by_class: dict[str, str]) -> str:
    """The repo path of the script a GDScript file extends, by class_name or res:// path; "" for an engine class."""
    m = EXTENDS.search(text)
    if not m:
        return ""
    return m.group(1) or by_class.get(m.group(2), "")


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


def from_module(node: ast.ImportFrom, package: list[str]) -> str:
    """The dotted module a `from ... import` names, relative imports resolved against the file's package."""
    if not node.level:
        return node.module or ""
    base = package[: len(package) - (node.level - 1)]
    return ".".join(base + (node.module.split(".") if node.module else []))


def names_taken(tree: ast.Module, module: str, is_package: bool, top_only: bool) -> dict[str, set[str]]:
    """Per module, the names a file takes from it with `from module import name` (top_only: module-level imports only)."""
    package = module.split(".") if is_package else module.split(".")[:-1]
    taken: dict[str, set[str]] = defaultdict(set)
    for node in (tree.body if top_only else ast.walk(tree)):
        if isinstance(node, ast.ImportFrom) and (mod := from_module(node, package)):
            taken[mod] |= {a.name for a in node.names}
    return taken


def imports_of(tree: ast.Module, module: str, is_package: bool) -> set[str]:
    """Every dotted module a file imports (absolute, relative, `from pkg import sub` as pkg.sub, importlib by literal string)."""
    names: set[str] = set()
    package = module.split(".") if is_package else module.split(".")[:-1]
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            names.update(a.name for a in node.names)
        elif isinstance(node, ast.ImportFrom):
            mod = from_module(node, package)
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
        # A fixture named test_* is a base class tests extend, not a test.
        self.gd_tests = {k for k in self.gd if k.startswith(GD_TEST_ROOT + "/") and Path(k).name.startswith("test_")
                         and not k.startswith(GD_FIXTURES + "/")}
        self.gd_class = {k: m.group(1) for k, t in self.gd.items() if (m := re.search(r"^class_name\s+(\w+)", t, re.M))}
        # An autoload is reached by its project.godot name, so that name counts like a class_name.
        project = ROOT / "project.godot"
        section = read(project).split("[autoload]", 1)[-1].split("\n[", 1)[0] if project.is_file() else ""
        self.gd_autoload = {path: name for name, path in AUTOLOAD.findall(section) if path in self.gd}
        self.gd_names: dict[str, set[str]] = defaultdict(set)
        for k, name in [*self.gd_class.items(), *self.gd_autoload.items()]:
            self.gd_names[k].add(name)
        classes = {n for ns in self.gd_names.values() for n in ns}
        by_class = {name: k for k, name in self.gd_class.items()}
        self.gd_parent = {k: parent for k, t in self.gd.items() if (parent := gd_parent(t, by_class)) in self.gd and parent != k}
        # A test uses what its base classes use: shared setup moved into a tests/fixtures case still covers the same files.
        self.gd_test_text = {k: "\n".join(self.gd[f] for f in self.gd_chain(k)) for k in self.gd_tests}
        self.gd_idents = {k: set(IDENT.findall(self.gd_test_text.get(k, t))) for k, t in self.gd.items()}
        self.gd_test_code = {k: gd_code(self.gd_test_text[k]) for k in self.gd_tests}
        self.gd_test_idents = {k: set(IDENT.findall(t)) for k, t in self.gd_test_code.items()}
        self.users_of_class: dict[str, set[str]] = defaultdict(set)
        self.users_of_path: dict[str, set[str]] = defaultdict(set)
        for k, text in self.gd.items():
            for name in self.gd_idents[k] & classes:
                self.users_of_class[name].add(k)
            for res in RES_GD.findall(self.gd_test_text.get(k, text)):
                self.users_of_path[res[len("res://"):]].add(k)
        self.rust_text: dict[str, str] = {}
        for p in walk(RUST_ROOT, ".rs"):
            name = rust_module(p)
            if name != "lib":
                self.rust_text[name] = self.rust_text.get(name, "") + RS_COMMENT.sub("", read(p))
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
        # A name a module re-exports (hull.py keeps the wedge fuselage's names) reaches its users from where it is defined, so a
        # file taking it through the re-exporting module uses the defining module too.
        self.py_through: dict[str, set[str]] = defaultdict(set)
        trees = {k: tree for k, tree in self.py_tree.items() if tree is not None}
        taken = {k: names_taken(tree, py_module_name(ROOT / k), Path(k).name == "__init__.py", False) for k, tree in trees.items()}
        attrs = {k: {n.attr for n in ast.walk(tree) if isinstance(n, ast.Attribute)} for k, tree in trees.items()}
        for k, tree in trees.items():
            exported = {modules[m]: names for m, names in
                        names_taken(tree, py_module_name(ROOT / k), Path(k).name == "__init__.py", True).items()
                        if m in modules and modules[m] != k}
            for user in self.py_users.get(k, ()):
                used = taken[user].get(py_module_name(ROOT / k), set()) | attrs[user]
                for defining, names in exported.items():
                    if names & used and defining != user:
                        self.py_through[defining].add(user)
        # A test imports what its fixtures import: a helper module beside the tests is part of every test that uses it.
        fixtures = {k for k in self.py_tree if any(k.startswith(d + "/") for d in PY_TEST_DIRS) and k not in self.py_tests
                    and Path(k).name != "__init__.py"}
        for fixture in fixtures:
            reach = walk_all(fixture, lambda f: self.py_users.get(f, set()) if f in fixtures or f == fixture else set())
            for users in self.py_users.values():
                if fixture in users:
                    users |= reach & self.py_tests

    def gd_chain(self, path: str) -> list[str]:
        """The file and every script it extends, nearest first."""
        chain = [path]
        while (parent := self.gd_parent.get(chain[-1])) and parent not in chain:
            chain.append(parent)
        return chain

    def gd_users(self, path: str) -> set[str]:
        """The GDScript files that name the file's class_name or load its res:// path."""
        users = set(self.users_of_path.get(path, ()))
        for name in self.gd_names.get(path, ()):
            users |= self.users_of_class.get(name, set())
        users.discard(path)
        return users


def walk_all(start: str, users) -> set[str]:
    """Every file that reaches start through users, however many levels up."""
    seen, frontier = set(), {start}
    while frontier:
        level = set().union(*(users(f) for f in frontier)) - seen - {start}
        seen |= level
        frontier = level
    return seen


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
    """Tests that name the Rust module or its Godot classes in code (direct), plus the tests of the GDScript wrappers naming them."""
    own, extended = rust_classes(module)
    # The bare module name is too common an identifier (rows, constants), so a test names a module by its file instead.
    file_ref = re.compile(r"(?<![A-Za-z0-9_])" + re.escape(module) + r"\.rs\b|native/src/" + re.escape(module) + r"\b")
    direct = {k for k in idx.gd_tests if idx.gd_test_idents[k] & set(own) or file_ref.search(idx.gd_test_code[k])}
    direct |= {k for k in idx.gd_tests if Path(k).name == f"test_{module}.gd"}
    if extended:
        # A module that only extends a shared class is tested by the tests named for its stem (blast_rows -> test_blast*).
        stem = re.sub(r"_(rows|kernels)$", "", module)
        direct |= {k for k in idx.gd_tests if Path(k).name.startswith("test_" + stem)}
    wrappers = {k for k, idents in idx.gd_idents.items() if k not in idx.gd_tests and idents & {*own, *extended}}
    # Of the files naming a class, the one named for it is its wrapper (ScsSimCore -> sim_core.gd); the rest only use it.
    flat = {re.sub(r"^scs", "", c.lower()) for c in (*own, *extended)}
    named = {k for k in wrappers if Path(k).stem.replace("_", "") in flat}
    wrappers = named or wrappers
    wrapped = set().union(*(tests_for_gd(w, idx)[0] for w in wrappers)) if wrappers else set()
    if wrappers and not wrapped:
        wrapped = walk_up(wrappers, idx.gd_users, idx.gd_tests)
    return direct, wrapped - direct


def rust_users(module: str, idx: Index) -> set[str]:
    """Other top-level native modules whose text names the module (lib.rs only declares them all, so it does not count)."""
    pat = re.compile(r"(?<![A-Za-z0-9_])" + re.escape(module) + r"(?![A-Za-z0-9_])")
    return {m for m, text in idx.rust_text.items() if m != module and pat.search(text)}


def rust_always(idx: Index) -> set[str]:
    """The tests every native change runs: the kernel guard and the tests that read the parity recordings."""
    readers = {k for k in idx.gd_tests if "ParityFixture" in idx.gd_test_idents[k] or "fixtures/parity" in idx.gd_test_code[k]}
    return set(RUST_ALWAYS) | readers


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
    indirect = set() if direct else walk_up(r, lambda f: idx.py_users.get(f, set()), idx.py_tests)
    # The files that take the module's names through a re-export are its real users: they and their tests cover it too.
    through = idx.py_through.get(r, set())
    direct |= through & idx.py_tests
    for user in through - idx.py_tests:
        indirect |= idx.py_users.get(user, set()) & idx.py_tests
    return direct, indirect - direct


def tests_for_one(name: str, idx: Index) -> tuple[Found, bool]:
    """The tests for one repo-relative path, and whether the file was recognised."""
    path = (ROOT / name).resolve()
    try:
        r = rel(path)
    except ValueError:
        return (set(), set()), False
    path = ROOT / r
    in_test_dir = r.startswith(GD_TEST_ROOT + "/") or any(r.startswith(d + "/") for d in PY_TEST_DIRS)
    if in_test_dir and path.suffix in (".gd", ".py") and path.name.startswith("test_") and not r.startswith(GD_FIXTURES + "/"):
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
