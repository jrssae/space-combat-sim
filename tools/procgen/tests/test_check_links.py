"""The docs link checker (scripts/check_links.py): good links pass; broken links, anchors and missing paths are named."""
from __future__ import annotations

import importlib.util
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
_spec = importlib.util.spec_from_file_location("check_links", ROOT / "scripts" / "check_links.py")
check_links = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(check_links)


def _write(root: Path, rel: str, text: str) -> None:
    path = root / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf8")


class CheckLinksTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        self.addCleanup(self._tmp.cleanup)
        _write(self.root, "src/real.gd", "")
        _write(self.root, "docs/other.md", "# Other\n\n## Some Heading!\n")

    def problems(self) -> list[str]:
        return check_links.check(self.root)

    def test_good_links_and_paths_pass(self) -> None:
        _write(self.root, "docs/a.md", "[x](other.md) [y](other.md#some-heading) `src/real.gd` `assets/generated/x` `src/<id>.gd`\n")
        self.assertEqual(self.problems(), [])

    def test_broken_link_is_named(self) -> None:
        _write(self.root, "docs/a.md", "ok\n[x](gone.md)\n")
        self.assertEqual(self.problems(), ["docs/a.md:2: broken link gone.md"])

    def test_bad_anchor_is_named(self) -> None:
        _write(self.root, "docs/a.md", "[x](other.md#nope)\n")
        self.assertEqual(self.problems(), ["docs/a.md:1: no heading for anchor other.md#nope"])

    def test_missing_path_is_named(self) -> None:
        _write(self.root, "docs/a.md", "see `src/missing.gd:12`\n")
        self.assertEqual(self.problems(), ["docs/a.md:1: path does not exist: src/missing.gd"])

    def test_history_skips_the_path_check_but_not_links(self) -> None:
        _write(self.root, "docs/history/h.md", "`src/missing.gd`\n[x](gone.md)\n")
        self.assertEqual(self.problems(), ["docs/history/h.md:2: broken link gone.md"])


if __name__ == "__main__":
    unittest.main()
