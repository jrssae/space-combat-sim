"""scripts/main_reach_ins.py is a gate over src/ (no file but main.gd and game.gd reaches Main), and counts code only."""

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
    def test_the_tree_has_no_reach_in(self) -> None:
        out = io.StringIO()
        with redirect_stdout(out):
            code = _MOD.main([])
        self.assertEqual(code, 0, "a src/ file reaches Main; hand it GameServices instead:\n" + out.getvalue())
        self.assertRegex(out.getvalue().splitlines()[-1], r"^0 files, 0 reach-ins, 0 Main type names")

    def test_a_reach_in_fails_the_gate_and_report_mode_does_not(self) -> None:
        bad = ROOT / "reports" / "main_reach_ins_probe.gd"
        bad.parent.mkdir(exist_ok=True)
        bad.write_text("var main: Main\nfunc f():\n\tmain.ship.fire()\n", encoding="utf-8")
        try:
            with redirect_stdout(io.StringIO()):
                self.assertEqual(_MOD.main([str(bad)]), 1)
                self.assertEqual(_MOD.main(["--report", str(bad)]), 0)
        finally:
            bad.unlink()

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
