"""The `§` resolver (scripts/check_sections.py): the repo is clean and a broken reference is caught."""
from __future__ import annotations

import importlib.util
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
    "### 9.9 Gone\n\nRead [9.9 Gone](architecture/flight.md) — section 9.9.\n"
)


def _tree(root: Path, source: str, *, suffix: str = ".gd", raw: bytes | None = None) -> None:
    pages = root / "docs" / "architecture"
    (pages / "hub").mkdir(parents=True)
    (root / "src").mkdir()
    (root / "docs" / "architecture.md").write_text(INDEX, encoding="utf-8")
    (pages / "flight.md").write_text("# Flight\n\n## §5.2 From command\n", encoding="utf-8")
    (pages / "combat.md").write_text("# Combat\n\n### 15.14b As built\n", encoding="utf-8")
    (pages / "hub.md").write_text("# Hub\n\n- [overview](hub/overview.md)\n", encoding="utf-8")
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
            _tree(root, f"## ({SIGN}5.2, {SIGN}15.14b, CLAUDE.md, architecture {SIGN}17.13, {SIGN}5.2-15.14b)\n")
            problems, checked = check_sections.check_tree(root)
        self.assertEqual([], problems)
        self.assertEqual(5, checked)

    def test_broken_references_are_reported(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _tree(root, f"## bad ({SIGN}99.9)\n## other doc first: docs/x.md, howto {SIGN}99.1\n"
                        f"## heading gone from its page ({SIGN}9.9)\n## range end ({SIGN}5.2-99.8)\n")
            problems, _ = check_sections.check_tree(root)
        self.assertEqual([f"src/a.gd:1: {SIGN}99.9", f"src/a.gd:2: {SIGN}99.1", f"src/a.gd:3: {SIGN}9.9",
                          f"src/a.gd:4: {SIGN}99.8"], problems)

    def test_shaders_are_scanned(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _tree(root, f"// architecture {SIGN}99.9\n", suffix=".gdshader")
            problems, _ = check_sections.check_tree(root)
        self.assertEqual([f"src/a.gdshader:1: {SIGN}99.9"], problems)

    def test_a_file_that_is_not_utf8_is_reported(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _tree(root, "", raw=f"## {SIGN}99.9 caf\u00e9\n".encode("cp1252"))
            problems, _ = check_sections.check_tree(root)
        self.assertEqual(["src/a.gd:0: not UTF-8, cannot be checked"], problems)


if __name__ == "__main__":
    unittest.main()
