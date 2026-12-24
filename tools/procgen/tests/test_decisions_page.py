"""docs/architecture/decisions.md and its Q pages are generated: they match scripts/gen_decisions.py, and every D id
defined in the docs has a line."""
from __future__ import annotations

import re
import subprocess
import sys
import tempfile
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

    def test_a_four_column_table_gives_the_question_and_the_final_answer(self) -> None:
        header = gen_decisions.question_columns(["Q", "Question", "Proposed answer (default)", "Answer"])
        self.assertEqual(header, (1, 3))
        self.assertEqual(gen_decisions.question_columns(["Q", "Task", "Question", "Answer"]), (2, 3))
        self.assertEqual(gen_decisions.question_columns(["Q", "Subject", "Decision"]), (1, 2))

    def test_a_cut_keeps_the_supersede_note(self) -> None:
        text = "A long first sentence that fills most of the room we have. " * 3 + "Superseded in part by Q12: the splits."
        out = gen_decisions.cut(text, 100)
        self.assertIn("Superseded in part by Q12", out)

    def test_a_long_list_of_questions_is_split_into_pages_without_loss(self) -> None:
        lines = [f"- **Q{i}**" for i in range(1, 2 * gen_decisions.PAGE_QUESTIONS + 2)]
        pages = gen_decisions.split_pages(lines)
        self.assertEqual([len(page) for page in pages], [gen_decisions.PAGE_QUESTIONS, gen_decisions.PAGE_QUESTIONS, 1])
        self.assertEqual([line for page in pages for line in page], lines)

    def test_questions_come_from_the_decisions_file_when_one_exists(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            milestone = Path(tmp) / "m7-station.md"
            milestone.write_text("| Q | Subject | Decision |\n", encoding="utf8")
            self.assertEqual(gen_decisions.questions_source(milestone), milestone)
            own = Path(tmp) / "m7" / "decisions.md"
            own.parent.mkdir()
            own.write_text("| Q | Subject | Decision |\n", encoding="utf8")
            self.assertEqual(gen_decisions.questions_source(milestone), own)

    def test_generated_pages_show_questions_not_proposals(self) -> None:
        text = (ROOT / "docs" / "architecture" / "decisions" / "q-m6.md").read_text(encoding="utf8")
        self.assertIn("**Q2** Where is Babylon 5?", text)


if __name__ == "__main__":
    unittest.main()
