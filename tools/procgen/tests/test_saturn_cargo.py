"""The Saturns' cargo: the one standard box the Saturn 3, 4 and 8 carry, the tanks, and the arms that stay on the ship when one comes
off. The hulls themselves: ``test_saturn_family``.
"""

from __future__ import annotations

import json
import re
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import saturn_family as saturn
from tools.procgen.core import floating
from tools.procgen.core.glb import read_glb
from tools.procgen.core.image import read_png
from tools.procgen.core.sampling import sample_mesh
from tools.procgen.parts import saturn as sp
from tools.procgen.tests.test_saturn_family import DESIGN, build_once

REPO = Path(__file__).resolve().parents[3]
# How the box's own frame (outboard, up, along) is turned where it hangs: crosswise on the Saturn 3, along the others' flanks.
CROSSWISE = np.array([[0.0, 0.0, -1.0], [0.0, 1.0, 0.0], [1.0, 0.0, 0.0]])
STARBOARD, PORT = np.eye(3), np.diag([-1.0, 1.0, -1.0])
BOXES = {
    "saturn_3_freighter": {"pod_top": CROSSWISE, "pod_l": CROSSWISE, "pod_r": CROSSWISE},
    "saturn_4_transport": {f"pod_{k}{s}": turn for k in (1, 2) for s, turn in (("l", PORT), ("r", STARBOARD))},
    "saturn_8_transport": {f"pod_{k}{s}": turn for k in (1, 2, 3, 4) for s, turn in (("l", PORT), ("r", STARBOARD))},
}
TANKS = {"saturn_4_tanker": ("tank_l", "tank_r"), "saturn_8_tanker": ("tanks_1l", "tanks_1r", "tanks_2l", "tanks_2r")}
BOX_M = (31.06, 17.22, 43.03)


class SaturnCargoTests(unittest.TestCase):
    """One standard cargo box on every Saturn, and only the box or the tank comes off: its rail, arm or braces are the ship's."""

    def test_a_box_weighs_in_the_game_what_it_weighs_in_the_model(self) -> None:
        """``data/ships/cargo_weights.json`` is what a ship loses with each box: the box chunk's own share of the hull's mass."""
        weights = json.loads((REPO / "data" / "ships" / "cargo_weights.json").read_text(encoding="utf-8"))
        for asset_id, chunks in {**BOXES, **TANKS}.items():
            kg: dict[str, float] = {}
            for p in saturn.with_twins(saturn.assemble(saturn.VARIANTS[asset_id], saturn.EA_CIVILIAN)):
                kg[p.group] = kg.get(p.group, 0.0) + p.part.mass_kg
            for chunk in chunks:
                self.assertAlmostEqual(kg[chunk], weights[asset_id], delta=1.0, msg=f"{asset_id} {chunk}")

    @staticmethod
    def parts(asset_id: str) -> dict[str, list[str]]:
        """The names of the parts in each chunk."""
        out: dict[str, list[str]] = {}
        for p in saturn.with_twins(saturn.assemble(saturn.VARIANTS[asset_id], saturn.EA_CIVILIAN)):
            out.setdefault(p.group, []).append(p.name)
        return out

    def test_each_box_and_each_lower_tank_is_a_chunk_of_its_own(self) -> None:
        for asset_id, boxes in BOXES.items():
            parts = self.parts(asset_id)
            self.assertEqual({c for c in parts if c.startswith("pod")}, set(boxes), asset_id)
            for chunk in boxes:
                kinds = sorted(re.sub(r"^(s\d_\d|top_|low_)|_[lr]$", "", n) for n in parts[chunk])
                self.assertEqual(kinds, ["pod", "pod_ribs"], f"{asset_id} {chunk}: the box alone")
        for asset_id, tanks in TANKS.items():
            parts = self.parts(asset_id)
            self.assertEqual({c for c in parts if c.startswith("tank")}, set(tanks), asset_id)
            for chunk in tanks:
                self.assertEqual(len(parts[chunk]), 1, f"{asset_id} {chunk}: the tank alone, {parts[chunk]}")

    def test_the_rails_arms_and_braces_stay_on_the_ship(self) -> None:
        holders = {"saturn_3_freighter": ("pod_rail", 3), "saturn_4_transport": ("pod_rail", 4), "saturn_8_transport": ("pod_rail", 8),
                   "saturn_4_tanker": ("braces", 2), "saturn_8_tanker": ("braces", 4)}  # fmt: skip
        cargo = {**BOXES, **TANKS}
        for asset_id, (kind, count) in holders.items():
            held = [(n, chunk) for chunk, names in self.parts(asset_id).items() for n in names if re.search(rf"{kind}(_[lr])?$", n) and "arm" not in n]
            self.assertEqual(len(held), count, f"{asset_id}: one {kind} a box or tank")
            for name, chunk in held:
                self.assertNotIn(chunk, cargo[asset_id], f"{asset_id}: {name} is the ship's")

    def test_the_ship_is_one_connected_piece_without_its_cargo(self) -> None:
        for asset_id, cargo in {**BOXES, **TANKS}.items():
            pieces = saturn.with_twins(saturn.assemble(saturn.VARIANTS[asset_id], saturn.EA_CIVILIAN))
            tris = np.concatenate([p.part.mesh.vertices[p.part.mesh.faces] for p in pieces if p.group not in cargo])
            self.assertEqual(floating.loose_groups(tris, 0.05), [], asset_id)

    def test_a_box_or_a_tank_leaves_its_mounts_without_passing_through_the_ship(self) -> None:
        # The cargo pods' way off the hull (``CargoFerryPlan``): a Saturn 3's box slides aft off its block and a Saturn 8's tank backs
        # out of the junction, a metre outboard on the way, then every one goes straight outboard. On its mounts a block touches
        # them; on its way it only ever comes out of them.
        for asset_id, cargo in {**BOXES, **TANKS}.items():
            pieces = saturn.with_twins(saturn.assemble(saturn.VARIANTS[asset_id], saturn.EA_CIVILIAN))
            ship = np.concatenate([sample_mesh(p.part.mesh, 0.6, np.random.default_rng(1), systematic=True).positions
                                   for p in pieces if p.group not in cargo])  # fmt: skip
            solids = [p.solid for p in pieces if p.group not in cargo and p.solid is not None]
            for chunk in cargo:
                block = next(p for p in pieces if p.group == chunk and not re.search(r"ribs(_[lr])?$", p.name))
                skin = sample_mesh(block.part.mesh, 0.6, np.random.default_rng(2), systematic=True).positions
                lo, hi = block.part.mesh.bounds()
                outboard = np.array([0.5 * (lo[0] + hi[0]), 0.5 * (lo[1] + hi[1]), 0.0])
                outboard /= np.linalg.norm(outboard)
                slide = 6.3 if asset_id == "saturn_3_freighter" else {"tanks_1": -2.25, "tanks_2": 2.25}.get(chunk[:-1], 0.0)
                slid = np.array([0.0, 0.0, slide]) + (outboard if slide else 0.0)
                clear = 0.0
                for way in (0.0, 0.25, 0.5, 1.0, 1.5, 2.0, 3.0, 4.5, 6.0, 8.0, 10.0, 12.0, 15.0):
                    length = float(np.linalg.norm(slid))
                    move = slid * (min(way, length) / length if slide else 0.0) + max(way - length, 0.0) * outboard
                    deepest = max((d for d in (0.0, 0.05, 0.1, 0.2, 0.3, 0.5, 0.75, 1.0, 1.5, 2.0) if block.solid.contains(ship - move, d).any()
                                   or any(s.contains(skin + move, d).any() for s in solids)), default=-1.0)  # fmt: skip
                    if way > 0.0:
                        self.assertLessEqual(deepest, clear, f"{asset_id} {chunk}: no deeper {way} m on its way")
                    clear = deepest
                    if way >= 2.5:
                        self.assertEqual(deepest, -1.0, f"{asset_id} {chunk}: nothing touches it {way} m on its way")

    def test_the_box_is_the_same_mesh_on_the_same_texels_on_every_saturn(self) -> None:
        reference = None
        for asset_id, boxes in BOXES.items():
            folder = build_once(asset_id)
            for chunk, turn in boxes.items():
                box = read_glb(folder / f"{asset_id}_chunk_{chunk}.glb").primitives[0]
                positions, normals = np.asarray(box.positions, dtype=float) @ turn, np.asarray(box.normals, dtype=float) @ turn
                if reference is None:
                    reference = (positions, normals, np.asarray(box.uv), np.asarray(box.indices))
                    np.testing.assert_allclose(np.ptp(positions, axis=0), BOX_M, atol=1e-3)
                    np.testing.assert_allclose(positions.max(axis=0) + positions.min(axis=0), 0.0, atol=1e-3, err_msg="centred")
                label = f"{asset_id} {chunk}"
                np.testing.assert_allclose(positions, reference[0], atol=1e-4, err_msg=label)
                np.testing.assert_allclose(normals, reference[1], atol=1e-4, err_msg=label)
                np.testing.assert_array_equal(np.asarray(box.uv), reference[2], err_msg=f"{label}: its place on the atlas")
                np.testing.assert_array_equal(np.asarray(box.indices), reference[3], err_msg=label)

    def test_the_boxs_texels_are_the_same_on_every_saturn_in_both_sets_and_no_other_part_is_on_them(self) -> None:
        reference: dict[str, np.ndarray] = {}
        for asset_id, boxes in BOXES.items():
            folder = build_once(asset_id)
            foot = max(float(np.asarray(read_glb(folder / f"{asset_id}_chunk_{chunk}.glb").primitives[0].uv)[:, 1].max()) for chunk in boxes)
            for key in ("albedo", "normal", "orm", "emissive"):
                for level in ("", "_low"):
                    image = read_png(folder / f"{asset_id}_{key}{level}.png")
                    rows = image[: int(np.ceil(foot * image.shape[0]))]
                    np.testing.assert_array_equal(rows, reference.setdefault(key + level, rows), err_msg=f"{asset_id} {key}{level}")
            for chunk in set(DESIGN[asset_id]["chunks"]) - set(boxes):
                own = np.concatenate([np.asarray(p.uv).reshape(-1, 2) for p in read_glb(folder / f"{asset_id}_chunk_{chunk}.glb").primitives])
                self.assertGreater(float(own[:, 1].min()), foot, f"{asset_id} {chunk}: on the hull's own texels")
        self.assertGreater(float(reference["albedo"].std()), 1.0, "the rows are painted")

    def test_the_box_wears_the_red_stripe_and_the_hazard_band(self) -> None:
        for piece in sp.transport_pod(saturn.EA_CIVILIAN):
            names = {m.name for m in piece.part.mesh.materials}
            if piece.name == "pod":
                self.assertLessEqual({"eac_stripe", "eac_hazard", "eac_hazard_dark"}, names)

    def test_a_tanks_saddle_follows_the_tank(self) -> None:
        saddle = sp.tank_saddle(saturn.EA_CIVILIAN).vertices
        depth = sp.CYLINDER_RADIUS - np.hypot(saddle[:, 0] - sp.LOWER_TANK[0], saddle[:, 1] - sp.LOWER_TANK[1])
        self.assertLess(float(depth.max()), 0.15, "it reaches just under the tank's skin")
        self.assertGreater(float(depth.max()), 0.05, "and meets it")


if __name__ == "__main__":
    unittest.main()
