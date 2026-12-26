"""Handing the textures a Linux runner imported to the Mac (``scripts/imported_textures.py``): the pack holds every texture's imported
files, and the check notices a Mac that encoded one again."""

from __future__ import annotations

import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
HASH = "3d98cb34c3cc246c79f2abf603028f69"

STREAMED = """[remap]

importer="streamed_texture_2d"
type="StreamedTexture2D"
uid="uid://bo8caoqiyw3gr"
path.bptc="res://.godot/imported/{name}-{hash}.bptc.stex"
metadata={{
"imported_formats": [{formats}],
"vram_texture": true
}}

[deps]

source_file="res://assets/generated/ship/{name}"
dest_files=["res://.godot/imported/{name}-{hash}.bptc.stex"]

[params]

compress/high_quality=true
"""
PLAIN = """[remap]

importer="texture"
type="CompressedTexture2D"
path="res://.godot/imported/{name}-{hash}.ctex"
metadata={{
"imported_formats": [{formats}],
"vram_texture": true
}}

[deps]

source_file="res://assets/generated/ship/{name}"
dest_files=["res://.godot/imported/{name}-{hash}.ctex"]

[params]

compress/mode=0
"""
SCENE = """[remap]

importer="scene"
path="res://.godot/imported/{name}-{hash}.scn"

[deps]

dest_files=["res://.godot/imported/{name}-{hash}.scn"]
"""


class ImportedTexturesTests(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.project = Path(tmp.name) / "project"
        self.out = Path(tmp.name) / "out"
        self.ship = self.project / "assets" / "generated" / "ship"
        self.imported = self.project / ".godot" / "imported"
        self.ship.mkdir(parents=True)
        self.imported.mkdir(parents=True)

    def add(self, name: str, sidecar: str, suffix: str, formats: str = '"s3tc_bptc"') -> None:
        (self.ship / name).write_bytes(b"source")
        (self.ship / f"{name}.import").write_text(sidecar.format(name=name, hash=HASH, formats=formats), encoding="utf-8")
        (self.imported / f"{name}-{HASH}{suffix}").write_bytes(name.encode())
        (self.imported / f"{name}-{HASH}.md5").write_text('source_md5="1"\ndest_md5="2"\n', encoding="utf-8")

    def run_script(self, *args: object) -> subprocess.CompletedProcess:
        command = [sys.executable, str(ROOT / "scripts" / "imported_textures.py"), *map(str, args), "--project", str(self.project)]
        return subprocess.run(command, capture_output=True, text=True, check=False)

    def packed(self) -> list[str]:
        return sorted(path.relative_to(self.out).as_posix() for path in self.out.rglob("*") if path.is_file())

    def test_the_pack_holds_each_textures_sidecar_result_and_checksums_and_nothing_else(self) -> None:
        self.add("hull_albedo.png", STREAMED, ".bptc.stex")
        self.add("sky.png", PLAIN, ".ctex")
        self.add("hull.glb", SCENE, ".scn")
        (self.imported / f"old.png-{HASH}.ctex").write_bytes(b"left from another build")
        done = self.run_script("pack", "--out", self.out)
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(
            self.packed(),
            [
                f".godot/imported/hull_albedo.png-{HASH}.bptc.stex",
                f".godot/imported/hull_albedo.png-{HASH}.md5",
                f".godot/imported/sky.png-{HASH}.ctex",
                f".godot/imported/sky.png-{HASH}.md5",
                "assets/generated/ship/hull_albedo.png.import",
                "assets/generated/ship/sky.png.import",
            ],
        )
        self.assertEqual((self.out / f".godot/imported/sky.png-{HASH}.ctex").read_bytes(), b"sky.png")

    def test_the_rest_holds_what_else_was_imported_and_leaves_out_what_was_not(self) -> None:
        self.add("hull_albedo.png", STREAMED, ".bptc.stex")
        self.add("hull.glb", SCENE, ".scn")
        self.add("lost.glb", SCENE, ".scn")
        (self.imported / f"lost.glb-{HASH}.scn").unlink()
        rest = self.project.parent / "rest"
        done = self.run_script("pack", "--out", self.out, "--rest", rest)
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(
            sorted(path.relative_to(rest).as_posix() for path in rest.rglob("*") if path.is_file()),
            [f".godot/imported/hull.glb-{HASH}.md5", f".godot/imported/hull.glb-{HASH}.scn", "assets/generated/ship/hull.glb.import"],
        )
        self.assertEqual(len(self.packed()), 3)

    def test_a_texture_that_is_not_imported_fails_the_pack_by_name(self) -> None:
        self.add("hull_albedo.png", STREAMED, ".bptc.stex")
        for missing in (f"hull_albedo.png-{HASH}.bptc.stex", f"hull_albedo.png-{HASH}.md5"):
            kept = (self.imported / missing).read_bytes()
            (self.imported / missing).unlink()
            done = self.run_script("pack", "--out", self.out)
            self.assertEqual(done.returncode, 1, missing)
            self.assertIn("hull_albedo.png", done.stderr)
            (self.imported / missing).write_bytes(kept)

    def test_the_generators_own_sidecar_counts_as_not_imported(self) -> None:
        (self.ship / "hull_albedo.png.import").write_text('[remap]\n\nimporter="streamed_texture_2d"\n\n[params]\n', encoding="utf-8")
        self.assertEqual(self.run_script("pack", "--out", self.out).returncode, 1)
        self.assertEqual(self.run_script("check").returncode, 1)

    def test_a_project_without_textures_fails_the_pack(self) -> None:
        self.assertEqual(self.run_script("pack", "--out", self.out).returncode, 1)

    def test_the_check_passes_on_what_linux_made_and_names_what_was_encoded_again(self) -> None:
        self.add("hull_albedo.png", STREAMED, ".bptc.stex")
        self.add("sky.png", PLAIN, ".ctex", formats='"s3tc_bptc", "etc2_astc"')  # Godot refuses Linux's: this one is the Mac's own
        done = self.run_script("check")
        self.assertEqual(done.returncode, 0, done.stderr)
        self.add("hull_orm.png", STREAMED, ".bptc.stex", formats='"s3tc_bptc", "etc2_astc"')
        done = self.run_script("check")
        self.assertEqual(done.returncode, 1)
        self.assertIn("hull_orm.png", done.stderr)
        self.assertNotIn("hull_albedo.png", done.stderr)


class WorkflowTests(unittest.TestCase):
    """The Mac job must get the textures after the assets (its sidecars replace the generator's) and check them after the build."""

    def test_the_mac_job_takes_the_textures_from_linux_and_checks_them(self) -> None:
        text = (ROOT / ".github" / "workflows" / "ci.yml").read_text(encoding="utf-8")
        handing = text.split("\n  imported-textures:\n", 1)[1].split("\n  macos:\n", 1)[0]
        self.assertIn("runs-on: ubuntu-latest", handing)
        self.assertIn("scripts/imported_textures.py pack", handing)
        self.assertIn("include-hidden-files: true", handing)
        mac = text.split("\n  macos:\n", 1)[1].split("\n  windows-full:\n", 1)[0]
        self.assertIn("needs: [assets-artifact, imported-textures]", mac)
        order = [
            mac.index(step)
            for step in ("name: generated-assets", "name: imported-textures", "scripts/build_release.sh", "imported_textures.py check")
        ]
        self.assertEqual(order, sorted(order))

    def test_every_job_that_runs_the_game_takes_the_textures_before_it_does(self) -> None:
        text = (ROOT / ".github" / "workflows" / "ci.yml").read_text(encoding="utf-8")
        jobs = {name: body for name, body in re.findall(r"\n  ([a-z-]+):\n(.*?)(?=\n  [a-z-]+:\n    |\Z)", text, re.DOTALL)}
        running = [name for name, body in jobs.items() if "scripts/run_tests.sh" in body.split("steps:", 1)[-1]]
        self.assertLessEqual({"test", "windows", "windows-full"}, set(running))
        for name in running:
            with self.subTest(job=name):
                self.assertRegex(jobs[name], r"needs: \[.*imported-textures\]")
                assets = re.search(r"path: assets/generated\n", jobs[name]).start()
                self.assertLess(assets, jobs[name].index("name: imported-textures"))
                self.assertLess(jobs[name].index("name: imported-textures"), jobs[name].index("run: scripts/run_tests.sh"))
        # Another system's scenes and sounds are its own.
        self.assertEqual([name for name in jobs if "path: .\n" in jobs[name] and "name: imported-rest" in jobs[name]], ["test"])


if __name__ == "__main__":
    unittest.main()
