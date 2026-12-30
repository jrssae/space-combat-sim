"""No built hull whose engines the game lights has light painted in their bells: every asset in ``assets/generated`` whose engines have a
``throat``, near and on its far mesh. A drive that glows without a plume has all of its light on the ``drive`` surface, which the game dims
with the thrust, and a civilian's burning nozzles have theirs there too, dark as it coasts (docs/assets-capital/engine-light.md)."""

from __future__ import annotations

import json
import re
import unittest
from pathlib import Path

from tools.refview import hull_gates

ROOT = Path(__file__).resolve().parents[3]
BUILT = ROOT / "assets" / "generated"
SMALL_NOZZLE_M = 1.0  # a small craft's nozzle, where its hardpoints give no radius
MAX_ENGINES = 8  # DriveLight.MAX_ENGINES (src/rendering/drive_light.gd)
# Hulls whose engines glow in plain paint; each leaves the list with its next build.
STILL_PAINTED: set[str] = set()


def lit_by_the_game() -> dict[Path, dict]:
    """Every built hull with a ``throat`` on an engine, and its hardpoints."""
    out = {}
    for path in sorted(BUILT.glob("*/hardpoints.json")):
        hardpoints = json.loads(path.read_text(encoding="utf-8"))
        if any("throat" in engine for engine in hardpoints.get("engines", [])):
            out[path.parent] = hardpoints
    return out


def without_plumes() -> dict[str, tuple[bool, dict]]:
    """Every built hull whose data says it draws no plumes: whether it glows as it coasts (``engine_idle_glow``), and its engines (name:
    place, radius)."""
    out = {}
    for path in sorted((ROOT / "assets" / "ships").glob("*.tres")):
        data = path.read_text(encoding="utf-8")
        asset = re.search(r'^asset_id = &?"(\w+)"', data, re.MULTILINE)
        file = BUILT / asset[1] / "hardpoints.json" if asset else None
        if file is None or "\nmain_plumes = false" not in data or not file.is_file():
            continue
        hardpoints = json.loads(file.read_text(encoding="utf-8"))
        engines = {e["name"]: (e["position"], e["radius_m"]) for e in hardpoints.get("engines", [])}
        glows = re.search(r"^engine_idle_glow = 0*\.?0*[1-9]", data, re.MULTILINE) is not None
        out[asset[1]] = glows, engines or {p["name"]: (p["main"]["position"], p["main"].get("radius", SMALL_NOZZLE_M)) for p in hardpoints.get("pods", []) if "main" in p}
    return out


def civilians() -> dict[str, bool]:
    """Every built small civilian hull by its asset, and whether its drive burns (it draws plumes)."""
    ships = json.loads((ROOT / "data" / "ships" / "catalogue.json").read_text(encoding="utf-8"))["ships"]
    small = [s for s in ships if s["role"] == "civilian" and (BUILT / s["asset"] / "hardpoints.json").is_file()]
    return {s["asset"]: "\nmain_plumes = false" not in (ROOT / s["spec"].removeprefix("res://")).read_text(encoding="utf-8") for s in small}


class CivilianNozzleTests(unittest.TestCase):
    def test_no_civilians_nozzle_is_lit_without_thrust(self) -> None:
        hulls = civilians()
        if not hulls:
            self.skipTest("no civilian is generated (scripts/gen_assets.sh)")
        for name, burns in hulls.items():
            with self.subTest(name):
                pods = json.loads((BUILT / name / "hardpoints.json").read_text(encoding="utf-8"))["pods"]
                nozzles = {f"{p['name']} {kind}": (p[kind]["position"], p[kind].get("radius", SMALL_NOZZLE_M)) for p in pods for kind in ("main", "retro")
                           if kind in p}
                for file, at in hull_gates.drive_light(BUILT / name, nozzles, limit=8).items():
                    self.assertEqual(at["stuck"], [], f"{file}: light the game cannot dim; its material needs drive=True, and drive_rest=0.0 if it burns")
                surfaces = json.loads((BUILT / name / "manifest.json").read_text(encoding="utf-8"))["mesh"]
                for mesh in (surfaces, *surfaces["lods"]):
                    for surface in mesh["surfaces"]:
                        if burns and surface["name"].startswith("drive"):
                            self.assertEqual(surface.get("rest"), 0.0, f"{mesh['file']}: a drive that burns is dark as it coasts (drive_rest=0.0)")


class DriveLightTests(unittest.TestCase):
    def test_a_drive_that_glows_without_a_plume_can_be_dimmed_at_every_engine(self) -> None:
        hulls = without_plumes()
        if not hulls:
            self.skipTest("no such hull is generated (scripts/gen_assets.sh)")
        still = set()
        for name, (glows, engines) in hulls.items():
            with self.subTest(name):
                found = hull_gates.drive_light(BUILT / name, engines)
                near = next(iter(found.values()))
                if near["stuck"] and not near["drive"]:
                    still.add(name)
                    self.assertIn(name, STILL_PAINTED, "give the material its light is painted with drive=True and build the hull again")
                    continue
                for file, at in found.items():
                    self.assertEqual(at["stuck"], [], f"{file}: light the game cannot dim; its material needs drive=True")
                if glows or near["drive"]:
                    self.assertEqual(set(near["drive"]), set(engines), "every engine shows its light")
                    self.assertLessEqual(len(engines), MAX_ENGINES)
        self.assertEqual(still, STILL_PAINTED & set(hulls), "a hull built again leaves the list")


class EngineLightTests(unittest.TestCase):
    def setUp(self) -> None:
        self.hulls = lit_by_the_game()
        if not self.hulls:
            self.skipTest("no hull with a throat is generated (scripts/gen_assets.sh)")

    def test_no_bell_holds_painted_light(self) -> None:
        for folder, hardpoints in self.hulls.items():
            with self.subTest(folder.name):
                self.assertEqual(hull_gates.painted_engine_light(folder, hardpoints), {},
                                 "paint these bells dark (capital_style's default, no emissive material in the throat) and build the hull again; an engine "
                                 "with no throat needs cp.throat(...) in its hardpoint")

    def test_the_check_looks_into_every_bell(self) -> None:
        for folder, hardpoints in self.hulls.items():
            with self.subTest(folder.name):
                seen = hull_gates.painted_engine_light(folder, hardpoints, limit=-1)
                self.assertGreaterEqual(len(seen), 1)
                for file, engines in seen.items():
                    self.assertEqual(len(engines), len(hardpoints["engines"]), file)

    def test_a_tilted_mouths_height_stays_up(self) -> None:
        across, up = hull_gates._mouth_axes((0.0, 0.3, 1.0))
        self.assertAlmostEqual(abs(across[0]), 1.0)
        self.assertGreater(up[1], 0.9)


if __name__ == "__main__":
    unittest.main()
