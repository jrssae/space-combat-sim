"""The write-mission project skill: loadable frontmatter, real paths, and the whole 'Write a mission' reading list."""
from __future__ import annotations

import importlib.util
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SKILL = ROOT / ".claude" / "skills" / "write-mission" / "SKILL.md"
_spec = importlib.util.spec_from_file_location("size_ratchet", ROOT / "scripts" / "size_ratchet.py")
sr = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(sr)


def _split(text: str) -> tuple[dict[str, str], str]:
    match = re.match(r"---\n(.*?)\n---\n(.*)", text, re.S)
    assert match, "no frontmatter"
    fields = dict(line.split(": ", 1) for line in match.group(1).splitlines())
    return fields, match.group(2)


class WriteMissionSkillTest(unittest.TestCase):
    def setUp(self) -> None:
        self.fields, self.body = _split(SKILL.read_text(encoding="utf-8"))

    def test_frontmatter_names_the_skill_and_when(self) -> None:
        self.assertEqual(self.fields["name"], "write-mission")
        self.assertIn("mission", self.fields["description"])

    def test_the_skill_stays_short(self) -> None:
        self.assertLess(len(SKILL.read_text(encoding="utf-8")) // 4, 1000)

    def test_every_path_it_names_exists(self) -> None:
        for path in re.findall(r"`((?:docs|tests|scripts|src|data)/[^`\s]*)`", self.body):
            if "<" in path or "*" in path:
                continue
            self.assertTrue((ROOT / path).exists(), path)

    def test_it_lists_every_path_of_the_reading_list(self) -> None:
        listed = sr.mission_reading_list(ROOT)
        self.assertTrue(listed)
        for path, _planned in listed:
            self.assertIn(path, self.body)


if __name__ == "__main__":
    unittest.main()
