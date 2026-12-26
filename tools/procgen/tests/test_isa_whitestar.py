"""``isa_whitestar`` (268 m): the Interstellar Alliance's cruiser on the capital framework, drawn with its source model's own faces (under Git LFS;
docs/assets-capital/ships/isa_whitestar.md): its outline against the model's beside hulls that must fail it, and as built its size, sections,
five guns locked ahead, the bay behind a door that is the tail's own skin, three dark nozzles for the game to light, the docking port, the class
budget and the far mesh. The door's plates and the seam round it: ``test_isa_whitestar_door.py``."""

from __future__ import annotations

import json
import unittest

import numpy as np

from tools.procgen.assets import ASSETS, BUILD_ALONE, NEEDS_SOURCE, PEAK_MB
from tools.procgen.assets import isa_whitestar as star
from tools.procgen.core import capital as cap
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.geometry import Material, Mesh
from tools.procgen.parts import isa_whitestar_collar as port_parts
from tools.procgen.parts import isa_whitestar_hull as hull
from tools.procgen.parts import isa_whitestar_source as source
from tools.procgen.styles import isa_whitestar as look
from tools.procgen.tests import bay_interiors, crossing_checks
from tools.procgen.tests.build_cache import shared_build
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds, glb_triangles
from tools.refview import compare, hull_gates

TEST_OPTIONS = {"atlas_px": 1024, "detail_px": 128, "spacing": 1.5}
LENGTH_M, SPAN_M, HEIGHT_M = 268.3, 129.3, 46.3
SECTIONS = ("bow", "bridge", "core", "reactor", "bay", *(f"{name}_{side}" for name in ("wing", "pod", "fin") for side in "rl"))
MIN_IOU, CONTROL_MARGIN = 0.97, 0.05
HALL_DEPTH_M = 34.2


def soup(tris: np.ndarray) -> Mesh:
    """Triangles as a mesh the scans read."""
    return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.zeros(len(tris), dtype=int), (Material("gray", (0.5, 0.5, 0.5)),))


def lowest(tris: np.ndarray, x: float, z: float) -> float:
    """The height of the lowest face over a point of the ground plan."""
    a, u, v = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    det = u[:, 0] * v[:, 2] - u[:, 2] * v[:, 0]
    ok = np.abs(det) > 1e-9
    a, u, v, det = a[ok], u[ok], v[ok], det[ok]
    p, q = x - a[:, 0], z - a[:, 2]
    s, t = (p * v[:, 2] - q * v[:, 0]) / det, (q * u[:, 0] - p * u[:, 2]) / det
    on = (s >= 0.0) & (t >= 0.0) & (s + t <= 1.0)
    return float((a[on, 1] + s[on] * u[on, 1] + t[on] * v[on, 1]).min())


def creases(tris: np.ndarray, at: tuple[float, float], reach_m: float, bend_deg: float = 9.0) -> list[list[float]]:
    """The open or bent edges of a skin that pass within ``reach_m`` of a point of the ground plan."""
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    normal /= np.maximum(np.linalg.norm(normal, axis=1), 1e-12)[:, None]
    edges: dict[tuple, list[int]] = {}
    for k, tri in enumerate(np.round(tris, 2).tolist()):
        for a, b in ((0, 1), (1, 2), (2, 0)):
            edges.setdefault(tuple(sorted((tuple(tri[a]), tuple(tri[b])))), []).append(k)
    out = []
    for (a, b), faces in edges.items():
        if len(faces) > 1 and min(float(normal[faces[0]] @ normal[k]) for k in faces[1:]) > np.cos(np.radians(bend_deg)):
            continue
        p, along = np.subtract(at, (a[0], a[2])), np.subtract((b[0], b[2]), (a[0], a[2]))
        near = np.clip(p @ along / max(along @ along, 1e-9), 0.0, 1.0)
        if np.linalg.norm(p - near * along) < reach_m:
            out.append([*a, *b])
    return out


class WhiteStarBuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.dir = shared_build(star.ASSET_ID, star.build, options=TEST_OPTIONS).out_dir
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.mesh = cls.manifest["pieces"][cap.HULL_PIECE]["mesh"]
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))
        cls.weapons = {w["name"]: w for w in cls.hp["weapons"]}

    def test_size_sections_and_collision(self) -> None:
        manifest_io.validate_manifest(self.manifest)
        for key, want in (("length", LENGTH_M), ("span", SPAN_M), ("height", HEIGHT_M)):
            self.assertAlmostEqual(self.manifest["dimensions_m"][key], want, delta=0.3, msg=key)
        self.assertEqual(sorted(s["name"] for s in self.manifest["sections"]), sorted(SECTIONS))
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertEqual([s["name"] for s in self.manifest["sections"] if s.get("blast_energy_j", 0.0) > 0.0], ["reactor"])
        self.assertGreater(self.manifest["collision"]["coverage"]["covered"], 0.99)

    def test_five_guns_locked_ahead_built_to_the_loadout(self) -> None:
        self.assertEqual(loadout.problems(self.hp, json.loads(loadout.LOADOUTS.read_text(encoding="utf-8")), star.ASSET_ID), [])
        self.assertEqual({n: w["kind"] for n, w in self.weapons.items()},
                         {"neutron_laser": "beam", "neutron_r": "turret", "neutron_l": "turret", "fusion_r": "turret", "fusion_l": "turret"})  # fmt: skip
        self.assertEqual({(tuple(w["forward"]), w.get("arc_deg", w.get("traverse_deg"))) for w in self.weapons.values()}, {((0.0, 0.0, -1.0), 0.0)})
        crossing_checks.check(self, self.dir, self.manifest, self.hp, ("neutron_laser", "neutron_r", "neutron_l", "fusion_r", "fusion_l"), ())
        self.assertEqual(hull_gates.mounts_off_seats(self.hp, ("beam", "turret"), 0.15), [], "each at a barrel or lens the model has")
        self.assertEqual(hull_gates.doubled_seats(self.hp), [])
        self.assertEqual(hull_gates.mounts_on_marks(self.hp), [])

    def test_a_bay_for_two_nials_behind_a_door_of_the_tails_own_skin(self) -> None:
        (bay,), (door,) = self.hp["bays"], self.hp["doors"]
        self.assertEqual((bay["craft"], bay["capacity"], tuple(bay["forward"])), ("minbari_nial", 2, (0.0, 0.0, 1.0)))
        bay_interiors.check(self, self.dir, self.manifest, self.hp, 1)
        inner, outer = (glb_triangles(self.dir / self.mesh[k]) for k in ("interior_file", "file"))
        self.assertEqual(hull_gates.hall_strays(outer, bay), 0)
        self.assertAlmostEqual(hull_gates.hall_depth(np.concatenate([inner, outer]), bay), HALL_DEPTH_M, delta=0.3)
        self.assertEqual(door["name"], f"{bay['name']}_door", "the hangar finds the door by its bay's name")
        self.assertEqual(tuple(door["size_m"][:2]), tuple(bay["mouth_m"]), "it shuts the whole mouth")
        surfaces = {s["name"]: s for s in self.mesh["surfaces"]}
        for skin, shut in (("hull", "door"), ("lamps", "door_lamps")):
            same = lambda s: {k: v for k, v in s.items() if k != "name"}  # noqa: E731
            self.assertEqual(same(surfaces[shut]), same(surfaces[skin]), "the shut door is drawn from the hull's own maps, as the hull is")

    def test_three_nozzles_push_evenly_and_hold_no_light_of_their_own(self) -> None:
        engines = {e["name"]: e for e in self.hp["engines"]}
        self.assertEqual({n: e["share"] for n, e in engines.items()}, {"engine_r": 0.4, "engine_l": 0.4, "engine_c": 0.2})
        self.assertTrue(all(tuple(e["exhaust"]) == (0.0, 0.0, 1.0) and e["throat"]["depth_m"] > 0.0 for e in engines.values()))
        self.assertEqual(hull_gates.painted_engine_light(self.dir, self.hp), {})

    def test_the_docking_port_looks_down_from_the_belly_ahead_of_the_middle_nozzle(self) -> None:
        (port,) = self.hp["docking_ports"]
        self.assertEqual((port["position"][0], tuple(port["out"])), (0.0, (0.0, -1.0, 0.0)))
        self.assertTrue(port["across"], "a craft with its lock on its back may lie along the belly")
        nozzle = next(e for e in self.hp["engines"] if e["name"] == "engine_c")
        self.assertLess(port["position"][2], nozzle["position"][2] - 15.0)

    def test_the_belly_is_uncut_where_the_collar_comes_out_and_hides_all_of_it_while_it_is_in(self) -> None:
        (port,) = self.hp["docking_ports"]
        skin = glb_triangles(self.dir / self.mesh["file"])
        x, face, z = port["position"]
        inside = port_parts.IN_Y - self.manifest["centroid_offset"][1]
        for r in np.linspace(0.0, 2.2, 5):
            for a in np.linspace(0.0, 2.0 * np.pi, 12, endpoint=False):
                below = lowest(skin, x + r * np.cos(a) + 0.003, z + r * np.sin(a) + 0.007)
                self.assertAlmostEqual(below - face, port_parts.REACH_M, delta=0.45, msg=f"smooth skin at {r:.1f} m, {a:.1f} rad")
                self.assertGreater(inside - below, 0.15, "the collar's lower end lies inside it")
        self.assertEqual(creases(skin[skin[..., 1].max(axis=1) < face + port_parts.REACH_M + 2.0], (x, z), 4.0), [], "nor does a crease of the model look like its edge")

    def test_the_collar_is_three_sleeves_that_reach_the_port_and_stay_joined(self) -> None:
        (port,) = self.hp["docking_ports"]
        collar = port["collar"]
        self.assertEqual([p["plate"] for p in collar["plates"]], ["root", "middle", "head"])
        spans = []
        for plate in collar["plates"]:
            tris = glb_triangles(self.dir / plate["file"])
            self.assertTrue(np.all([b[1][1] <= a[1][1] for a, b in zip(plate["way"][:-1], plate["way"][1:], strict=True)]), "it only ever slides out")
            self.assertEqual((plate["way"][0][0], plate["way"][0][1], plate["way"][-1][0]), (0.0, [0.0, 0.0, 0.0], 1.0))
            down = plate["way"][-1][1][1]
            spans.append((tris[..., 1].min() + down, tris[..., 1].max() + down))
        self.assertAlmostEqual(spans[-1][0], port["position"][1], delta=0.01, msg="the head's face is the port")
        for outer, inner in zip(spans[:-1], spans[1:], strict=True):
            self.assertGreater(inner[1], outer[0] + 0.3, "each sleeve's top is still inside the one it came out of")
        self.assertGreater(spans[0][1], port["position"][1] + port_parts.REACH_M + 0.4, "and the widest one's inside the belly")

    def test_inside_the_cruiser_budget_with_a_far_mesh_that_holds(self) -> None:
        budget = self.manifest["budget"]
        self.assertEqual(budget["class"], "cruiser")
        self.assertEqual(over_budget("cruiser", budget["triangles"], texture_mb([star.ATLAS_PX], 1024), low_set_mb([star.ATLAS_PX], 1024)), [])
        assert_far_mesh_holds(self, self.dir, self.mesh, self.hp["length_m"])

    def test_the_hexagons_and_the_sheen_are_the_skins_alone(self) -> None:
        surfaces = {s["name"]: s for s in self.mesh["surfaces"]}
        for name in star.BARE_METAL:
            self.assertNotIn("sheen", surfaces[name])
            self.assertNotIn("world_detail", surfaces[name])
        self.assertTrue(any("sheen" in s and "world_detail" in s for s in surfaces.values()))

    def test_the_skin_is_smooth_under_a_whole_clear_coat(self) -> None:
        skin = next(s for s in self.mesh["surfaces"] if s["name"] == "hull")
        self.assertEqual(skin["sheen"]["coat"], 1.0)
        paint = look.white_star().style.materials["hull"]
        self.assertLessEqual(paint.roughness, 0.3, "a hard highlight")
        self.assertLessEqual(paint.metallic, 0.5, "more metal would darken the approved paint")

    def test_the_files_the_game_draws_do_not_flicker(self) -> None:
        near = [(k, soup(glb_triangles(self.dir / self.mesh[k]))) for k in ("file", "interior_file")]
        far = [(lod["file"], soup(glb_triangles(self.dir / lod["file"]))) for lod in self.mesh["lods"]]
        self.assertEqual(hull_gates.flicker_scan({"LOD0": near, "far": far}), {"LOD0": [], "far": []})


def _met(origin: np.ndarray, way: np.ndarray, tris: np.ndarray) -> np.ndarray:
    """Those of `tris` that the ray from `origin` along `way` meets, as (how far in lengths of `way`, 1 from the front or -1 from behind)."""
    a, e, f = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    p, q = np.cross(way, f), origin - a
    det = (e * p).sum(axis=1)
    side, det = np.sign(det), np.where(np.abs(det) > 1e-12, det, np.inf)
    r = np.cross(q, e)
    u, v, t = (q * p).sum(axis=1) / det, (r @ way) / det, (f * r).sum(axis=1) / det
    return np.stack([t, side], axis=1)[(u >= 0.0) & (v >= 0.0) & (u + v <= 1.0) & (t > 0.0)]


class WhiteStarLayoutTests(unittest.TestCase):
    def test_the_spec_has_no_problems(self) -> None:
        self.assertEqual(cap.problems(star.spec()), [])

    def test_the_outline_is_the_source_models_and_a_wrong_hull_fails(self) -> None:
        model = source.model().tris
        own = {name: r.faces[..., :3] for name, r in hull.regions().items()}
        score = lambda *without: compare.compare_shapes(model, np.concatenate([f for n, f in own.items() if not without or not n.startswith(without)]), star.LENGTH_M)  # noqa: E731
        whole = score()
        for view, s in whole.views.items():
            self.assertGreaterEqual(s.iou, MIN_IOU, view)
        for side, ratio in whole.ratios.items():
            self.assertAlmostEqual(ratio, 1.0, delta=0.01, msg=side)
        for view, missing in {"side": ("fin",), "front": ("wing",), "top": ("wing",)}.items():
            self.assertLess(score(*missing).views[view].iou, MIN_IOU - CONTROL_MARGIN, f"the {view} view must see what is missing")

    def test_every_lamp_of_the_belly_and_the_tail_lies_over_a_bed_wider_than_its_hole(self) -> None:
        """The skin's holes are wider than the lamps: without a bed one looks into the ship round them."""
        m = source.model()
        for cover, bed in zip(source.BEDS, source.beds(), strict=True):
            glass = m.tris[m.shell == cover]
            lo, hi = glass.min(axis=(0, 1)), glass.max(axis=(0, 1))
            self.assertTrue((bed[..., :3].min(axis=(0, 1)) < lo + 0.05)[[0, 2]].all() and (bed[..., :3].max(axis=(0, 1)) > hi - 0.05)[[0, 2]].all(), cover)
            corner, normal = bed[..., :3], np.cross(bed[:, 1, :3] - bed[:, 0, :3], bed[:, 2, :3] - bed[:, 0, :3])
            normal /= np.linalg.norm(normal, axis=1)[:, None]
            lamps = [k for k in np.unique(m.shell[m.mesh == source.LIGHTS]) if ((p := m.tris[m.shell == k].mean(axis=(0, 1))) > lo - 0.4).all() and (p < hi + 0.4).all()]
            self.assertTrue(lamps, cover)
            for lamp in lamps:
                for p in m.tris[m.shell == lamp].reshape(-1, 3):
                    nearest = np.linalg.norm(corner.mean(axis=1) - p, axis=1).argmin()
                    self.assertGreater(float((p - corner[nearest, 0]) @ normal[nearest]), 0.0, f"lamp {lamp} stands in front of the bed of {cover}")
                for face in m.tris[m.shell == lamp]:
                    middle, way = face.mean(axis=0), np.cross(face[1] - face[0], face[2] - face[0])
                    out = normal[np.linalg.norm(corner.mean(axis=1) - middle, axis=1).argmin()]
                    if way @ out > 0.7 * np.linalg.norm(way):  # its front, not its rim
                        self.assertEqual(len(_met(middle, way, corner)), 0, f"the bed of {cover} covers lamp {lamp}")

    def test_no_bed_of_a_lamp_comes_out_through_a_wall_of_the_hull(self) -> None:
        """It may end inside a solid plate, but never leave one, nor go through the skin from within."""
        m = source.model()
        hull = m.tris[(m.mesh != source.LIGHTS) & ~np.isin(m.shell, list(source.BEDS))]
        for cover, bed in zip(source.BEDS, source.beds(), strict=True):
            glass = m.tris[m.shell == cover]
            lo, hi = glass.min(axis=(0, 1)) - 1.0, glass.max(axis=(0, 1)) + 1.0
            around = hull[((hull.min(axis=1) < hi) & (hull.max(axis=1) > lo)).all(axis=1)]
            shells = [m.tris[m.shell == k] for k in np.unique(m.shell[m.mesh == source.LIGHTS])]
            lamp = np.concatenate([t for t in shells if ((p := t.mean(axis=(0, 1))) > lo + 0.6).all() and (p < hi - 0.6).all()]).reshape(-1, 3)
            for p in np.unique(bed[..., :3].reshape(-1, 3).round(4), axis=0):
                start = lamp[np.linalg.norm(lamp - p, axis=1).argmin()]
                start = start + 0.05 * (lamp.mean(axis=0) - start)
                met = _met(start, p - start, around)
                self.assertFalse(((met[:, 0] < 0.999) & (met[:, 1] < 0.0)).any(), f"the bed of {cover} at {p}")

    def test_registered_and_its_source_is_fetched(self) -> None:
        self.assertEqual(source.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        self.assertIs(ASSETS[star.ASSET_ID], star.build)
        self.assertIn(star.ASSET_ID, BUILD_ALONE, "a 4 096 px atlas: built alone")
        self.assertIn(star.ASSET_ID, PEAK_MB)
        self.assertIs(NEEDS_SOURCE[star.ASSET_ID], star.missing)


if __name__ == "__main__":
    unittest.main()
