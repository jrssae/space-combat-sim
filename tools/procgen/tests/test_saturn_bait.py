"""The bait ship (``saturn_4_bait``): its turret pods against the cargo box they pose as, and its guns shut, opening and training, and
the hull held to the ordinary Saturns' contract (``test_saturn_family``), with checks of its own where its guns and its pods, turned half
round on the port side, make it differ. The ordinary cargo pods: ``test_saturn_cargo``."""

from __future__ import annotations

import itertools
import unittest
from typing import Any, ClassVar

import numpy as np

from tools.procgen.assets import ASSETS, saturn_bait_turrets
from tools.procgen.assets import saturn_family as saturn
from tools.procgen.core.coplanar import flicker_hits
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.obj import read_obj
from tools.procgen.parts import grid_turret_kit as kit
from tools.procgen.parts import saturn as sp
from tools.procgen.parts import saturn_bait as bait
from tools.procgen.tests import test_saturn_family as family
from tools.procgen.tests.mesh_checks import assert_mirror_symmetric, assert_model_mesh

NEAR_M = 9.5  # how far from a mount the hull is searched: past every gun's reach
# By design in each other: the trunnion pins and the shaft in the brackets that hold them.
HELD = {("yokes", "head"), ("yokes", "shaft"), ("a_frames", "cradle")}


def triangles(mesh: Mesh) -> np.ndarray:
    return mesh.vertices[mesh.faces]


def crossings(a: np.ndarray, b: np.ndarray, eps: float = 1e-4) -> int:
    """How many edges of either triangle set pass through a face of the other."""
    total = 0
    for p, q in ((a, b), (b, a)):
        lo, hi = q.reshape(-1, 3).min(axis=0), q.reshape(-1, 3).max(axis=0)
        edges = np.concatenate([p[:, [0, 1]], p[:, [1, 2]], p[:, [2, 0]]])
        edges = edges[(edges.max(axis=1) >= lo).all(axis=1) & (edges.min(axis=1) <= hi).all(axis=1)]
        if not len(edges):
            continue
        lo, hi = edges.reshape(-1, 3).min(axis=0), edges.reshape(-1, 3).max(axis=0)
        q = q[(q.max(axis=1) >= lo).all(axis=1) & (q.min(axis=1) <= hi).all(axis=1)]
        tl, th = q.min(axis=1), q.max(axis=1)
        for k in range(0, len(edges), 400):
            some = edges[k:k + 400]
            el, eh = some.min(axis=1)[:, None], some.max(axis=1)[:, None]
            i, j = np.nonzero(((el <= th) & (eh >= tl)).all(axis=2))
            start, along = some[i, 0], some[i, 1] - some[i, 0]
            at, u, v = q[j, 0], q[j, 1] - q[j, 0], q[j, 2] - q[j, 0]
            h = np.cross(along, v)
            det = (u * h).sum(axis=1)
            real = np.abs(det) > 1e-12
            det = np.where(real, det, 1.0)
            s = start - at
            w = np.cross(s, u)
            x, y, t = (s * h).sum(axis=1) / det, (along * w).sum(axis=1) / det, (v * w).sum(axis=1) / det
            total += int((real & (x > eps) & (y > eps) & (x + y < 1.0 - eps) & (t > eps) & (t < 1.0 - eps)).sum())
    return total


def heights_on_axis(tris: np.ndarray, at: np.ndarray, up: np.ndarray) -> np.ndarray:
    """How far along ``up`` from ``at`` the line through both meets each triangle it crosses, below ``at`` negative."""
    p, u, v = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    h = np.cross(up, v)
    det = (u * h).sum(axis=1)
    real = np.abs(det) > 1e-9
    det = np.where(real, det, 1.0)
    s = at - p
    w = np.cross(s, u)
    x, y, t = (s * h).sum(axis=1) / det, (w @ up) / det, (v * w).sum(axis=1) / det
    return t[real & (x >= 0.0) & (y >= 0.0) & (x + y <= 1.0)]


class SaturnBaitTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.variant = saturn.VARIANTS["saturn_4_bait"]
        cls.pieces = saturn.with_twins(saturn.assemble(cls.variant, saturn.EA_CIVILIAN))
        cls.mounts = {m.name: m for m in cls.variant.mounts}
        cls.near: dict[str, np.ndarray] = {}
        cls.rigs = {asset_id: make() for asset_id, make in saturn_bait_turrets.RIGS.items()}

    def frame(self, name: str) -> tuple[np.ndarray, np.ndarray]:
        """The mount's axes as columns, its rest direction the ship's nose, and its place."""
        m = self.mounts[name]
        up, back = np.array(m.up), np.array([0.0, 0.0, 1.0])
        return np.column_stack([np.cross(up, back), up, back]), np.array(m.position)

    def hull_round(self, name: str) -> np.ndarray:
        if name in self.near:
            return self.near[name]
        axes, at = self.frame(name)
        tris = (np.concatenate([triangles(p.part.mesh) for p in self.pieces]) - at) @ axes
        self.near[name] = tris[(tris.max(axis=1) > -NEAR_M).all(axis=1) & (tris.min(axis=1) < NEAR_M).all(axis=1)]
        return self.near[name]

    def groups(self, rig: kit.Rig, deploy: float, elevation: float | None = None, azimuth: float = 0.0) -> dict[str, dict[str, np.ndarray]]:
        node_of = {name: n.name for n in rig.nodes for name, _ in n.meshes}
        out: dict[str, dict[str, np.ndarray]] = {}
        for name, mesh in kit.posed(rig, deploy, elevation, azimuth):
            out.setdefault(node_of[name], {})[name] = triangles(mesh)
        return out

    def assert_clear(self, name: str, deploy: float, elevation: float | None = None, azimuth: float = 0.0) -> None:
        groups = self.groups(self.rigs[self.mounts[name].rig], deploy, elevation, azimuth)
        groups["hull"] = {"hull": self.hull_round(name)}
        for one, other in itertools.combinations(groups.values(), 2):
            for (a, x), (b, y) in itertools.product(one.items(), other.items()):
                if (a, b) not in HELD:
                    self.assertEqual(crossings(x, y), 0, f"{name}: {a} through {b} at {deploy} out, turned {azimuth}, tilted {elevation}")

    def test_only_the_bait_ship_carries_turret_pods(self) -> None:
        for asset_id in ("saturn_4_bait", *self.rigs):
            self.assertIn(asset_id, ASSETS)
        self.assertEqual([k for k, v in saturn.VARIANTS.items() if v.box != saturn.CARGO_BOX], ["saturn_4_bait"])

    def test_a_turret_pod_fills_the_cargo_boxs_outline(self) -> None:
        def bounds(pieces: list[sp.Piece]) -> tuple[np.ndarray, np.ndarray]:
            return Mesh.concatenate(p.part.mesh for p in pieces).bounds()

        np.testing.assert_allclose(bounds(bait.turret_pod()), bounds(sp.transport_pod(saturn.EA_CIVILIAN)), atol=1e-6)

    def test_every_pod_turret_goes_with_its_pod_and_the_guns_reach_all_round(self) -> None:
        pods = [m for m in self.variant.mounts if m.rig == bait.POD_TURRET_ID]
        self.assertEqual(sorted(m.chunk for m in pods), sorted(2 * ["pod_1l", "pod_1r", "pod_2l", "pod_2r"]))
        ways = np.random.default_rng(1).normal(size=(500, 3))
        reach = sum((ways @ np.array(m.up) >= 0.0).astype(int) for m in pods)
        self.assertGreaterEqual(int(reach.min()), 4, "four of the eight in every direction")

    def test_shut_the_guns_and_doors_lie_under_the_skin(self) -> None:
        rig = self.rigs[bait.POD_TURRET_ID]
        shut = np.concatenate([m.vertices for _, m in kit.posed(rig, 0.0)])
        self.assertLess(float(shut[:, 1].max()), 0.0)
        self.assertGreater(float(shut[:, 1].min()), -bait.BAY.depth)

    def test_nothing_passes_through_anything_while_a_pod_opens(self) -> None:
        for deploy in (0.0, 0.2, 0.42, 0.55, 0.7, 1.0):
            self.assert_clear("pod_1r_top", deploy)
        for name in ("pod_1r_low", "pod_2l_low"):  # the other slope, and a pod turned round for the port side
            self.assert_clear(name, 0.55)

    def test_nothing_passes_through_anything_as_the_guns_train(self) -> None:
        for name in ("pod_1r_top", "dorsal_aft"):
            lowest = 90.0 - 0.5 * self.mounts[name].arc_deg
            for elevation, azimuth in ((lowest, 0.0), (lowest, 215.0), (45.0, 90.0), (80.0, 300.0), (90.0, 0.0)):
                self.assert_clear(name, 1.0, elevation, azimuth)

    def test_nothing_flickers_shut_half_open_or_open(self) -> None:
        near = [(p.name, p.part.mesh) for p in self.pieces if p.group == "pod_1r" or p.name in ("pad_dorsal_aft", "s1_cylinder")]
        for deploy in (0.0, 0.7, 1.0):
            guns = []
            for name in ("pod_1r_top", "pod_1r_low", "dorsal_aft"):
                axes, at = self.frame(name)
                guns += [(f"{name}_{part}", mesh.transformed(axes, at)) for part, mesh in kit.posed(self.rigs[self.mounts[name].rig], deploy)]
            self.assertEqual(flicker_hits([*near, *guns]), [], f"at {deploy} out")


# The pod turrets in the design's frame, starboard: where on the slope, and the middle of each opening by the pod's place in the line.
POD_X, POD_UP = 42.505, (0.2823, 0.9593)
POD_TOP_Y, POD_LOW_Y = -2.644, -11.936
FORE_Z, AFT_Z = (65.39, 115.39), (83.22, 133.22)
FLANK_SCALE = 1.3  # against the ordinary turret, 3.6 m across with barrels of 4.5 m


class SaturnBaitContractTests(family.SaturnVariantChecks, unittest.TestCase):
    """A Saturn 4 transport in everything but its guns and its pods."""

    ASSET_ID = "saturn_4_bait"
    OWN_DESIGN: ClassVar[dict[str, Any]] = family.DESIGN["saturn_4_transport"]
    OPTIONS: ClassVar[dict[str, Any]] = {"atlas_px": 1024}  # its bays' many small faces do not fit the tests' usual atlas

    def turrets(self) -> dict[str, dict[str, Any]]:
        return {t["name"]: t for t in self.hp["turrets"]}

    def test_turrets_as_tabulated(self) -> None:
        turrets = self.turrets()
        self.assertEqual(len(turrets), len(self.hp["turrets"]), "unique names")
        hull = {k: t for k, t in turrets.items() if not k.startswith("pod_")}
        self.assertEqual(set(hull), set(self.design["turrets"]), "the transport's three places")
        for name, (position, up) in self.design["turrets"].items():
            t = hull[name]
            np.testing.assert_allclose(self.authored(t["position"]), position, atol=family.POS_TOL, err_msg=name)
            self.assertEqual((t["up"], t["arc_deg"]), (list(up), 200.0), name)
        for name in ("flank_l", "flank_r"):
            self.assertAlmostEqual(hull[name]["barrel_m"], 4.5 * FLANK_SCALE)
            self.assertNotIn("rig", hull[name], "the ship's own turret model")
        self.assertEqual((hull["dorsal_aft"]["rig"], hull["dorsal_aft"]["chunk"]), ("saturn_bait_interceptor", "hull"))
        places = {}
        for pod in (0, 1):
            for side, sx in (("r", 1.0), ("l", -1.0)):
                fore, aft = ("top", "low") if side == "r" else ("low", "top")
                for which, z in ((fore, FORE_Z[pod]), (aft, AFT_Z[pod])):
                    y, sy = (POD_TOP_Y, 1.0) if which == "top" else (POD_LOW_Y, -1.0)
                    places[f"pod_{pod + 1}{side}_{which}"] = ((sx * POD_X, y, z), (sx * POD_UP[0], sy * POD_UP[1], 0.0))
        self.assertEqual({k for k in turrets if k.startswith("pod_")}, set(places))
        for name, (position, up) in places.items():
            t = turrets[name]
            np.testing.assert_allclose(self.authored(t["position"]), position, atol=0.01, err_msg=name)
            np.testing.assert_allclose(t["up"], up, atol=1e-3, err_msg=name)
            self.assertEqual((t["arc_deg"], t["rig"], t["chunk"]), (180.0, "saturn_bait_pod_turret", name.split("_top")[0].split("_low")[0]), name)

    def test_each_turret_stands_on_the_hull(self) -> None:
        # A pod turret stands over the bay it sinks into: open above, no skin where the hull's was, the bay's floor straight below.
        hull = read_obj(self.dir / f"{self.ASSET_ID}.obj")
        tris = hull.vertices[hull.faces]
        for t in self.hp["turrets"]:
            crossed = heights_on_axis(tris, np.array(t["position"]), np.array(t["up"]))
            self.assertFalse((crossed > 0.3).any(), f"{t['name']}: nothing of the hull above the mount")
            under = crossed[crossed <= 0.3]
            self.assertGreater(len(under), 0, f"{t['name']}: hull under the mount")
            seat = -bait.BAY.depth if t["name"].startswith("pod_") else 0.0
            self.assertLess(abs(float(under.max()) - seat), 0.3, t["name"])

    def test_the_drawn_mesh_is_mirror_symmetric_in_x(self) -> None:
        # The port pods are the starboard ones turned half round, so their bays do not mirror; everything else does.
        chunks = {c["name"]: read_obj(self.dir / c["obj"]).vertices for c in self.hp["chunks"]}
        turned = np.array([-1.0, 1.0, -1.0])
        for name, v in chunks.items():
            if name.startswith("pod_"):
                if name.endswith("r"):
                    a, b = (family.sorted_rows(np.round(w, 3) + 0.0) for w in (chunks[name[:-1] + "l"], v * turned))
                    np.testing.assert_allclose(a, b, atol=2e-3, err_msg=name)
                continue
            a, b = (family.sorted_rows(np.round(w, 4) + 0.0) for w in (v, v * np.array([-1.0, 1.0, 1.0])))
            np.testing.assert_allclose(a, b, atol=2e-4, err_msg=name)

    def test_turret_model_is_its_own_textured_mesh(self) -> None:
        t = self.manifest["turret"]
        assert_model_mesh(self, self.dir, t["mesh"], t["obj"], "turret")
        self.assertLessEqual(t["mesh"]["triangles"], family.TURRET_TRIANGLE_BUDGET)
        model = read_obj(self.dir / t["obj"]).vertices
        np.testing.assert_allclose(model.min(axis=0), np.array([-1.8, 0.0, -4.5]) * FLANK_SCALE, atol=0.05)
        assert_mirror_symmetric(self, model, "turret")
        self.assertAlmostEqual(t["barrel_m"], 4.5 * FLANK_SCALE)
        np.testing.assert_allclose(np.array(t["muzzles"])[:, [0, 2]], np.array([[-0.4, -4.5], [0.4, -4.5]]) * FLANK_SCALE, atol=1e-6)


if __name__ == "__main__":
    unittest.main()
