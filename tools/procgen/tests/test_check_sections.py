"""The `§` resolver (scripts/check_sections.py): the repo is clean and a broken reference is caught."""
from __future__ import annotations

import contextlib
import importlib.util
import io
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
_spec = importlib.util.spec_from_file_location("check_sections", ROOT / "scripts" / "check_sections.py")
check_sections = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(check_sections)

SIGN = "§"
INDEX = (
    "# Index\n\n## Heading lookup\n\n"
    "### 5.2 From command\n\nRead [5.2 From command](architecture/flight.md) — section 5.2.\n\n"
    "### 15.14b As built\n\nRead [15.14b As built](architecture/combat.md) — section 15.14b.\n\n"
    "### 17.13 Native core\n\nRead [17.13 Native core](architecture/hub.md) — section 17.13.\n\n"
    "### 9.9 Gone\n\nRead [9.9 Gone](architecture/flight.md) — section 9.9.\n\n"
    "### 17.14 Elsewhere\n\nRead [17.14 Elsewhere](architecture/hub.md) — section 17.14.\n\n"
    "### 8.1 Lost link\n\n### Main scene tree\n\nRead [Main scene tree](architecture/combat.md).\n"
)


def _tree(root: Path, source: str, *, suffix: str = ".gd", raw: bytes | None = None) -> None:
    pages = root / "docs" / "architecture"
    (pages / "hub").mkdir(parents=True)
    (root / "src").mkdir()
    (root / "docs" / "architecture.md").write_text(INDEX, encoding="utf-8")
    (pages / "flight.md").write_text("# Flight\n\n## §5.2 From command\n\n````\n```\n# 9.9 a code comment\n```\n````\n\n"
        "```\n````python\n# 9.9 still code\n```\n", encoding="utf-8")
    (pages / "combat.md").write_text("# Combat\n\n### 15.14b As built\n\n## 17.14 Elsewhere\n\n## 8.1 Lost\n", encoding="utf-8")
    (pages / "hub.md").write_text("# Hub\n\n- [overview](hub/overview.md)\n- [combat](combat.md)\n", encoding="utf-8")
    (pages / "hub" / "overview.md").write_text("## §17.13 Native core\n", encoding="utf-8")
    target = root / "src" / ("a" + suffix)
    if raw is not None:
        target.write_bytes(raw)
    else:
        target.write_text(source, encoding="utf-8")


class CheckSectionsTest(unittest.TestCase):
    def test_every_reference_in_the_repo_resolves(self) -> None:
        problems, checked = check_sections.check_tree(ROOT)
        self.assertEqual([], problems)
        self.assertGreaterEqual(checked, 600)

    def test_good_references_pass_through_pages_and_hubs(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _tree(root, f"## ({SIGN}5.2, {SIGN}15.14b, CLAUDE.md, architecture {SIGN}17.13, {SIGN}5.2-15.14b)\n"
                        f"## a dash that is not a range ({SIGN}5.2 - 60 fps)\n")
            problems, checked = check_sections.check_tree(root)
        self.assertEqual([], problems)
        self.assertEqual(6, checked)

    def test_broken_references_are_reported(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _tree(root, f"## bad ({SIGN}99.9)\n## other doc first: docs/x.md, howto {SIGN}99.1\n"
                        f"## heading only in a code block ({SIGN}9.9)\n## range end ({SIGN}5.2-99.8)\n"
                        f"## short range end ({SIGN}5.2-4)\n## a hub's sibling page does not count ({SIGN}17.14)\n"
                        f"## index entry without its link ({SIGN}8.1)\n## spaced range ({SIGN}5.2 – 99.6)\n")
            problems, _ = check_sections.check_tree(root)
        self.assertEqual([f"src/a.gd:1: {SIGN}99.9", f"src/a.gd:2: {SIGN}99.1", f"src/a.gd:3: {SIGN}9.9",
                          f"src/a.gd:4: {SIGN}99.8", f"src/a.gd:5: {SIGN}5.4", f"src/a.gd:6: {SIGN}17.14",
                          f"src/a.gd:7: {SIGN}8.1", f"src/a.gd:8: {SIGN}99.6"], problems)

    def test_only_assets_generated_is_skipped(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _tree(root, "")
            for folder in ("tools/generated", "assets/generated"):
                (root / folder).mkdir(parents=True)
                (root / folder / "y.py").write_text(f"# {SIGN}99.2\n", encoding="utf-8")
            problems, _ = check_sections.check_tree(root)
        self.assertEqual([f"tools/generated/y.py:1: {SIGN}99.2"], problems)

    def test_a_tree_without_references_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _tree(root, "## no references here\n")
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(1, check_sections.main(root))

    def test_shaders_are_scanned_in_src_and_assets(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _tree(root, f"// architecture {SIGN}99.9\n", suffix=".gdshader")
            (root / "assets" / "shaders").mkdir(parents=True)
            (root / "assets" / "shaders" / "b.gdshader").write_text(f"// {SIGN}99.7\n", encoding="utf-8")
            problems, _ = check_sections.check_tree(root)
        self.assertEqual([f"src/a.gdshader:1: {SIGN}99.9", f"assets/shaders/b.gdshader:1: {SIGN}99.7"], problems)

    def test_a_file_that_is_not_utf8_is_reported(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _tree(root, "", raw=f"## {SIGN}99.9 caf\u00e9\n".encode("cp1252"))
            problems, _ = check_sections.check_tree(root)
        self.assertEqual(["src/a.gd:0: not UTF-8, cannot be checked"], problems)


if __name__ == "__main__":
    unittest.main()
