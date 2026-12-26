"""CI's build of the assets in parts (``scripts/asset_parts.py``) and the records it keeps them by (``recorded.py``): every asset is in
one part, anything a build read makes it stale, and the join takes nothing missing, out of date or damaged.

The builds run in a small copy of the repository whose registry holds two assets made here, so a test may change any input."""

from __future__ import annotations

import hashlib
import importlib.util
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from tools.procgen import recorded
from tools.procgen.assets import ASSETS

ROOT = Path(__file__).resolve().parents[3]
CODE = ("tools/procgen/core", "tools/procgen/parts", "tools/procgen/styles")
FILES = ("tools/__init__.py", "tools/numpy_check.py", "tools/procgen/__init__.py", "tools/procgen/__main__.py", "tools/procgen/build.py",
         "tools/procgen/recorded.py", "scripts/asset_parts.py", "scripts/build_numpy_noblas.sh", "data/ships/catalogue.json",
         "assets/weapons/ea_pulse_medium.tres")

REGISTRY = """
from . import plain, probe
ASSETS = {"probe": probe.build, "plain": plain.BUILDERS["plain"]}
BUILD_ALONE = frozenset({"probe"})
PEAK_MB = {}
DEFAULT_PEAK_MB = 1000
NEEDS_SOURCE = {}
def buildable():
    return sorted(ASSETS), {}
"""
PLAIN = """
import functools
from pathlib import Path
from ..core.context import AssetOutputs
from ..core.manifest import build_manifest, write_manifest
def make(name, ctx):
    (ctx.out_dir / "a.txt").write_text("plain")
    manifest = build_manifest(name, 1, ctx.seed, [0, 0, 0], [1, 1, 1], [0, 0, 0])
    return AssetOutputs(name, ctx.out_dir, manifest, (write_manifest(ctx.out_dir, manifest),))
BUILDERS = {"plain": functools.partial(make, "plain")}
"""
# Reads in every way a generator does: a data file, a folder's list, a file that may not be there, a module imported late or by
# name, one weapon's numbers.
PROBE = """
import importlib
from pathlib import Path
from ..core import crossing
from ..core.context import REPO_ROOT, AssetOutputs
from ..core.manifest import build_manifest, write_manifest
DATA = REPO_ROOT / "data" / "probe"
def build(ctx):
    from ..parts import probe_late
    text = [(DATA / "shells.json").read_text(), str(len(list((DATA / "maps").glob("*"))))]
    if (DATA / "extra.json").is_file():
        text.append("extra")
    text += [probe_late.TEXT, importlib.import_module("tools.procgen.parts.probe_named").TEXT, str(crossing.shot_width("ea_pulse_medium"))]
    (ctx.out_dir / "a.txt").write_text(" ".join(text))
    manifest = build_manifest("probe", 1, ctx.seed, [0, 0, 0], [1, 1, 1], [0, 0, 0])
    return AssetOutputs("probe", ctx.out_dir, manifest, (write_manifest(ctx.out_dir, manifest),))
"""


def load_parts():
    spec = importlib.util.spec_from_file_location("asset_parts", ROOT / "scripts" / "asset_parts.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


def make_repo(root: Path) -> None:
    for folder in CODE:
        shutil.copytree(ROOT / folder, root / folder, ignore=lambda _, names: [n for n in names if not n.endswith(".py")])
    for name in FILES:
        (root / name).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(ROOT / name, root / name)
    write(root / "tools/procgen/assets/__init__.py", REGISTRY)
    write(root / "tools/procgen/assets/plain.py", PLAIN)
    write(root / "tools/procgen/assets/probe.py", PROBE)
    write(root / "tools/procgen/parts/probe_late.py", 'TEXT = "late"\n')
    write(root / "tools/procgen/parts/probe_named.py", 'TEXT = "named"\n')
    write(root / "data/probe/shells.json", "[1]")
    write(root / "data/probe/maps/one.png", "")


def run(root: Path, *command: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run([sys.executable, *command], cwd=root, capture_output=True, text=True, timeout=300, check=False)


def plan(root: Path, *more: str) -> tuple[dict[str, str], str]:
    done = run(root, "scripts/asset_parts.py", "plan", *more)
    assert done.returncode == 0, done.stderr
    return dict(line.split("=", 1) for line in done.stdout.splitlines()), done.stderr


def planned(root: Path, *more: str) -> list[str]:
    return sorted(a for part in json.loads(plan(root, *more)[0]["parts"]) for a in part["assets"].split())


class SplitTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.parts = load_parts()

    def test_every_asset_is_in_exactly_one_part(self) -> None:
        for ids in (list(ASSETS), ["ea_nova"], sorted(ASSETS)[:3], [*ASSETS, "a_new_hull", "another_one"]):
            for count in (1, 3, self.parts.PARTS):
                split = self.parts.assign(ids, count)
                self.assertEqual(self.parts.problems(ids, split), [])
                self.assertEqual(sorted(a for part in split for a in part), sorted(ids))
                self.assertTrue(all(split), "no empty part")

    def test_a_dropped_and_a_doubled_asset_are_named(self) -> None:
        self.assertEqual(self.parts.problems(["a", "b"], [["a", "c"], ["a"]]), ["b is in no part", "a is in 2 parts", "c is not an asset"])

    def test_the_split_is_deterministic(self) -> None:
        self.assertEqual(self.parts.assign(list(ASSETS)), self.parts.assign(list(ASSETS)[::-1]))

    def test_a_few_assets_each_get_a_runner(self) -> None:
        self.assertEqual(sorted(self.parts.assign(["sfx_ui", "ea_omega", "nav_buoy"])), [["ea_omega"], ["nav_buoy"], ["sfx_ui"]])

    def test_a_build_from_nothing_stays_under_its_aim(self) -> None:
        # 25 minutes from nothing, 3 of them for the plan and the join: weigh the new assets, then add a part if this fails.
        self.assertLess(max(self.parts.cost(p) for p in self.parts.assign(ASSETS)), 22 * 60)

    def test_the_weights_name_real_assets(self) -> None:
        self.assertEqual(set(self.parts.SECONDS) - set(ASSETS), set())

    def test_the_workflows_build_in_parts_and_share_the_joined_key(self) -> None:
        ci = (ROOT / ".github" / "workflows" / "ci.yml").read_text(encoding="utf-8")
        for step in ("check", "plan ${ALL}", "join --parts asset-parts"):
            self.assertIn(f"scripts/asset_parts.py {step}", ci)
        self.assertIn("build ${ASSETS} --record", ci)
        self.assertIn(f'PROCGEN_MEM_MB: "{self.parts.BUDGET_MB}"', ci)
        self.assertEqual(ci.count("key: ${{ needs.assets.outputs.key }}"), 4, "python, test, the textures' import and the artifact restore the joined assets")
        self.assertNotIn("hashFiles('tools/procgen", ci)
        action = (ROOT / ".github" / "actions" / "assets-artifact" / "action.yml").read_text(encoding="utf-8")
        self.assertIn("scripts/asset_parts.py update", action)
        self.assertIn(f"restore-keys: {self.parts.KEY_PREFIX}\n", action)
        self.assertIn(f"restore-keys: {self.parts.KEY_PREFIX}\n", ci)


class RealAssetTests(unittest.TestCase):
    def test_every_generator_loads_without_the_registry(self) -> None:
        # As a recorded build loads it; one that needs the registry would depend on every other asset.
        entries = sorted({recorded.entry_of(a) for a in ASSETS})
        code = (
            "import importlib, sys, types\n"
            "registry = types.ModuleType('tools.procgen.assets')\n"
            "registry.__path__ = ['tools/procgen/assets']\n"
            "sys.modules[registry.__name__] = registry\n"
            "for entry in sys.argv[1:]:\n"
            "    module, name = entry.split(':')\n"
            "    getattr(importlib.import_module(module), name)\n"
        )
        done = subprocess.run([sys.executable, "-c", code, *entries], cwd=ROOT, capture_output=True, text=True, timeout=300, check=False)
        self.assertEqual(done.returncode, 0, done.stderr)

    def test_a_git_lfs_pointer_counts_as_its_file(self) -> None:
        data = b"solid hull" * 500
        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(recorded, "ROOT", Path(tmp)):
            path, key = Path(tmp) / "hull.stl", "file:hull.stl"
            path.write_bytes(data)
            whole = recorded.digest(key, "ea_nova")
            oid = hashlib.sha256(data).hexdigest()
            path.write_bytes(f"version https://git-lfs.github.com/spec/v1\noid sha256:{oid}\nsize {len(data)}\n".encode())
            self.assertEqual(recorded.digest(key, "ea_nova"), whole)
            path.unlink()
            self.assertEqual(recorded.digest(key, "ea_nova"), "absent")


class RepoCase(unittest.TestCase):
    """A small repository, its two assets built and recorded once for the class; each test gets a copy to change."""

    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls._tmp.cleanup)
        cls.template = Path(cls._tmp.name) / "template"
        make_repo(cls.template)
        built = run(cls.template, "-m", "tools.procgen", "build", "all", "--record", "--jobs", "2")
        assert built.returncode == 0, built.stderr

    def setUp(self) -> None:
        self.root = Path(self._tmp.name) / self.id().rsplit(".", 1)[-1]
        shutil.copytree(self.template, self.root)
        self.out = self.root / "assets" / "generated"

    def build(self, *ids: str, out: str = "parts") -> subprocess.CompletedProcess[str]:
        return run(self.root, "-m", "tools.procgen", "build", *ids, "--record", "--out", out)

    def join(self, parts: str = "parts") -> subprocess.CompletedProcess[str]:
        return run(self.root, "scripts/asset_parts.py", "join", "--parts", parts)


class StaleTests(RepoCase):
    def test_every_input_makes_its_asset_stale_and_no_other(self) -> None:
        self.assertEqual(planned(self.root), [], plan(self.root)[1])
        weapon = "assets/weapons/ea_pulse_medium.tres"
        edits = {
            "tools/procgen/assets/probe.py": lambda t: t + "# changed\n",
            "tools/procgen/parts/probe_late.py": lambda t: 'TEXT = "later"\n',
            "tools/procgen/parts/probe_named.py": lambda t: 'TEXT = "renamed"\n',
            "tools/procgen/core/crossing.py": lambda t: t + "# changed\n",
            "data/probe/shells.json": lambda t: "[2]",
            "data/probe/maps/two.png": lambda t: "",
            "data/probe/extra.json": lambda t: "",
            weapon: lambda t: t.replace("hit_radius_m = ", "hit_radius_m = 9"),
        }
        self.assertIn("hit_radius_m = ", (self.root / weapon).read_text(encoding="utf-8"))
        for name, edit in edits.items():
            with self.subTest(name):
                path = self.root / name
                old = path.read_text(encoding="utf-8") if path.is_file() else None
                write(path, edit(old or ""))
                self.assertEqual(planned(self.root), ["probe"])
                write(path, old) if old is not None else path.unlink()
        self.assertEqual(planned(self.root), [])

    def test_shared_code_makes_every_asset_stale(self) -> None:
        for name in ("tools/__init__.py", "tools/procgen/core/manifest.py", "tools/procgen/build.py"):
            with self.subTest(name):
                path = self.root / name
                old = path.read_text(encoding="utf-8")
                write(path, old + "# changed\n")
                self.assertEqual(planned(self.root), ["plain", "probe"])
                write(path, old)

    def test_what_no_build_reads_makes_nothing_stale(self) -> None:
        write(self.root / "tools/procgen/assets/a_new_hull.py", "")
        write(self.root / "tools/procgen/tests/test_new.py", "")
        weapon = self.root / "assets/weapons/ea_pulse_medium.tres"
        write(weapon, weapon.read_text(encoding="utf-8") + "\ndamage_note = 1\n")
        catalogue = self.root / "data/ships/catalogue.json"
        ships = json.loads(catalogue.read_text(encoding="utf-8"))
        ships["ships"].append({"asset": "a_new_hull"})
        write(catalogue, json.dumps(ships))
        self.assertEqual(planned(self.root), [])
        ships["ships"].append({"asset": "plain"})  # now plain can be an unknown contact, which gives it an outline
        write(catalogue, json.dumps(ships))
        self.assertEqual(planned(self.root), ["plain"])

    def test_another_numpy_or_a_changed_entry_makes_it_stale(self) -> None:
        path = self.out / ".records" / "plain.json"
        record = json.loads(path.read_text(encoding="utf-8"))
        for field, value in (("environment", {**record["environment"], "numpy": "0.1"}), ("entry", "x:y"), ("inputs", {}), ("outputs", {})):
            with self.subTest(field):
                write(path, json.dumps({**record, field: value}))
                self.assertEqual(planned(self.root), ["plain"])
        write(path, "cut off")
        self.assertEqual(planned(self.root), ["plain"])

    def test_a_build_the_watch_cannot_follow_fails(self) -> None:
        probe = self.root / "tools/procgen/assets/probe.py"
        for line, says in (("import subprocess; subprocess.run(['true'])", "starts another process"),
                           ("(ctx.out_dir.parent / 'plain' / 'a.txt').read_text()", "reads another generated asset")):
            with self.subTest(says):
                write(probe, PROBE.replace("    from ..parts import probe_late\n", f"    from ..parts import probe_late\n    {line}\n"))
                done = self.build("probe", out="assets/generated")
                self.assertEqual(done.returncode, 1)
                self.assertIn(says, done.stderr)
                self.assertFalse((self.out / ".records" / "probe.json").exists())

    def test_with_nothing_to_build_the_matrix_is_one_empty_part(self) -> None:
        values, _ = plan(self.root)
        self.assertEqual((json.loads(values["parts"]), values["count"], values["changed"]), ([{"number": 0, "assets": ""}], "0", "false"))
        self.assertEqual(planned(self.root, "--all"), ["plain", "probe"])


class JoinTests(RepoCase):
    def test_a_rebuilt_asset_joins_the_kept_ones(self) -> None:
        before = self.join("nothing")
        self.assertEqual(before.returncode, 0, before.stderr)
        self.assertEqual(before.stdout, self.join("nothing").stdout, "the same assets, the same key")
        write(self.root / "data/probe/shells.json", "[2]")
        kept = self.join("nothing")
        self.assertEqual(kept.returncode, 1)
        self.assertIn("probe: not built from this checkout (file:data/probe/shells.json)", kept.stderr)
        self.assertEqual(self.build("probe").returncode, 0)
        (self.out / "an_old_asset").mkdir()
        after = self.join()
        self.assertEqual(after.returncode, 0, after.stderr)
        self.assertRegex(after.stdout, r"^key=assets-Linux-py3\.12-[0-9a-f]{64}\n$")
        self.assertNotEqual(after.stdout, before.stdout)
        self.assertIn("[2]", (self.out / "probe" / "a.txt").read_text(encoding="utf-8"))
        self.assertEqual(sorted(p.name for p in self.out.iterdir()), [".records", "plain", "probe"])
        self.assertEqual(planned(self.root), [])

    def test_the_parts_alone_equal_one_build(self) -> None:
        self.assertEqual([self.build(a).returncode for a in ("plain", "probe")], [0, 0])
        plainly = run(self.root, "-m", "tools.procgen", "build", "all", "--jobs", "2", "--out", "one")
        self.assertEqual(plainly.returncode, 0, plainly.stderr)
        shutil.rmtree(self.out)
        done = self.join()
        self.assertEqual(done.returncode, 0, done.stderr)
        for asset_id in ("plain", "probe"):
            self.assertEqual(recorded.output_digests(self.out / asset_id), recorded.output_digests(self.root / "one" / asset_id))

    def test_a_missing_or_damaged_asset_fails_the_join(self) -> None:
        write(self.out / "plain" / "a.txt", "damaged")
        shutil.rmtree(self.out / "probe")
        done = self.join("nothing")
        self.assertEqual(done.returncode, 1)
        self.assertEqual(done.stdout, "", "no key")
        self.assertIn("plain: its files are not the ones its record names", done.stderr)
        self.assertIn("probe: missing", done.stderr)

    def test_other_bytes_from_the_same_inputs_fail_the_join(self) -> None:
        # The nightly build of every asset: the kept one was made from something its record does not name.
        self.assertEqual(self.build("plain", "probe").returncode, 0)
        path = self.root / "parts" / ".records" / "plain.json"
        write(self.root / "parts" / "plain" / "a.txt", "from elsewhere")
        record = json.loads(path.read_text(encoding="utf-8"))
        record["outputs"] = recorded.output_digests(self.root / "parts" / "plain")
        write(path, json.dumps(record))
        done = self.join()
        self.assertEqual(done.returncode, 1)
        self.assertIn("plain: its inputs are the same, its bytes are not (a.txt)", done.stderr)
        self.assertIn("2 built: 1 in the same bytes as before, 1 in others: plain", done.stderr)

    def test_update_builds_only_what_is_stale(self) -> None:
        write(self.root / "data/probe/shells.json", "[3]")
        done = run(self.root, "scripts/asset_parts.py", "update")
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn("built probe", done.stderr)
        self.assertNotIn("built plain", done.stderr)
        self.assertEqual(planned(self.root), [])


if __name__ == "__main__":
    unittest.main()
