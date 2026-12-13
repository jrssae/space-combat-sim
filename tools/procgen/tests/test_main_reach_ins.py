"""scripts/main_reach_ins.py is a gate over src/ and data/ (no file but main.gd and game.gd reaches Main), and counts code only."""

from __future__ import annotations

import importlib.util
import io
import tempfile
import unittest
from unittest import mock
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

    def test_scene_root_members_other_than_node_api_are_counted(self) -> None:
        for bad in ["services.scene_root.world.spawn()", "scene_root.ship.fire()", "var w = scene_root.hud"]:
            self.assertEqual(_MOD.scene_root_reaches(bad), 1, bad)
        for good in ["services.scene_root.add_child(node)", "scene_root.get_tree().paused = true", "scene_root.get_viewport()",
                     "scene_root.remove_child(n)", "spawn(scene_root)"]:
            self.assertEqual(_MOD.scene_root_reaches(good), 0, good)

    def test_mission_scripts_under_data_are_scanned(self) -> None:
        self.assertTrue(any(p.parts[-3:-1] == ("data", "missions") for p in _MOD.files_of([])), "data/missions is in the default scan")
        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / "data" / "missions").mkdir(parents=True)
            (Path(tmp) / "src").mkdir()
            (Path(tmp) / "data" / "missions" / "m.gd").write_text("func f():\n\tmain.ship.fire()\n", encoding="utf-8")
            with mock.patch.object(_MOD, "ROOT", Path(tmp).resolve()), redirect_stdout(io.StringIO()):
                self.assertEqual(_MOD.main([]), 1)


if __name__ == "__main__":
    unittest.main()
