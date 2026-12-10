"""scripts/main_reach_ins.py runs over src/ in report mode, and counts code only."""

from __future__ import annotations

import importlib.util
import io
import unittest
from contextlib import redirect_stdout
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SCRIPT = ROOT / "scripts" / "main_reach_ins.py"


def load_script():
    spec = importlib.util.spec_from_file_location("main_reach_ins_under_test", SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


_MOD = load_script()


class MainReachInsTest(unittest.TestCase):
    def test_it_reports_src_and_never_fails(self) -> None:
        out = io.StringIO()
        with redirect_stdout(out):
            code = _MOD.main([])
        self.assertEqual(code, 0)
        self.assertRegex(out.getvalue().splitlines()[-1], r"^\d+ files, \d+ reach-ins, \d+ Main type names")
        self.assertNotIn("src/game/main.gd", out.getvalue(), "Main itself is exempt")

    def test_comments_strings_and_the_allowed_local_are_not_counted(self) -> None:
        lines = _MOD.strip_code('var a := "main.ship" # main.world\nvar b: Main = host.main\n')
        self.assertEqual(lines[0].strip(), "var a :=")
        self.assertEqual(len(_MOD.TYPE_NAME.findall(lines[1])), 1)
        self.assertEqual(len(_MOD.THROUGH.findall(lines[1])), 1)
        self.assertEqual(_MOD.count_file(ROOT / "src" / "ship" / "thruster_layout.gd"), (0, 0))

    def test_an_untyped_alias_is_not_counted(self) -> None:
        line = _MOD.strip_code("var host = get_parent()\nhost.ship.fire()\n")[1]
        self.assertEqual(len(_MOD.REACH.findall(line)) + len(_MOD.TYPE_NAME.findall(line)), 0)


if __name__ == "__main__":
    unittest.main()
