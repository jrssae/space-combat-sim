"""docs/architecture/decisions.md and its Q pages are generated: they match scripts/gen_decisions.py, and every D id
defined in the docs has a line."""
from __future__ import annotations

import re
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts"))
import gen_decisions  # noqa: E402


class DecisionsPageTests(unittest.TestCase):
    def test_the_pages_are_not_stale(self) -> None:
        result = subprocess.run([sys.executable, str(ROOT / "scripts" / "gen_decisions.py"), "--check"],
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout)

    def test_every_defined_decision_has_a_line(self) -> None:
        text = (ROOT / "docs" / "architecture" / "decisions.md").read_text(encoding="utf8")
        listed = set(re.findall(r"^- \*\*(D[\d.]+[a-z]?)\*\*", text, re.M))
        defined = set(gen_decisions.collect_decisions())
        self.assertEqual(defined - listed, set())
        self.assertGreater(len(listed), 90)

    def test_decision_ids_cited_in_code_are_defined_or_known_gaps(self) -> None:
        # D0 is a damage symbol, D12.12 moved to M11, D46 to D49 are M4's numbers that never got a line.
        known = {"D0", "D12.12", "D46", "D47", "D48", "D49"}
        defined = set(gen_decisions.collect_decisions())
        cited: set[str] = set()
        for sub in ("src", "native", "tests"):
            for path in (ROOT / sub).rglob("*"):
                if path.suffix in {".gd", ".rs"}:
                    cited |= set(re.findall(r"\bD\d{1,3}(?:\.\d+)?[a-z]?\b", path.read_text(encoding="utf8", errors="ignore")))
        self.assertEqual(cited - defined - known, set())


if __name__ == "__main__":
    unittest.main()
