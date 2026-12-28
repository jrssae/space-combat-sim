"""The bait ship (``saturn_4_bait``): its turret pods against the cargo box they pose as, and its guns shut, opening and training.
The ordinary Saturns: ``test_saturn_family``, ``test_saturn_cargo``."""

from __future__ import annotations

import itertools
import unittest

import numpy as np

from tools.procgen.assets import ASSETS, saturn_bait_turrets
from tools.procgen.assets import saturn_family as saturn
from tools.procgen.core.coplanar import flicker_hits
from tools.procgen.core.geometry import Mesh
from tools.procgen.parts import grid_turret_kit as kit
from tools.procgen.parts import saturn as sp
from tools.procgen.parts import saturn_bait as bait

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


if __name__ == "__main__":
    unittest.main()
