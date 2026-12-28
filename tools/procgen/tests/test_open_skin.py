"""The open skin check: no panel of a drawn hull is seen through from behind (``core/open_skin``). Made-up shapes first, open ones
found and closed ones not; then every ship built in ``assets/generated``, near and far."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.core import far_mesh, open_skin
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.glb import GlbPrimitive, write_glb
from tools.procgen.core.textured_mesh import TexturedPart, write_textured_mesh
from tools.procgen.styles.earthforce import EARTHFORCE

BUILT = Path(__file__).resolve().parents[3] / "assets" / "generated"
# Hulls still open somewhere, near or far, each at the places the full check lists (``python3 -m tools.procgen.core.open_skin <id>``).
# Close them when the hull is next built, and take it off.
STILL_OPEN: set[str] = {"ea_asteroid_base", "ea_asteroid_colony", "ea_asteroid_colony_turret", "ea_survey_shuttle"}

DOWN, UP = 2, 3  # the box's sides by number: x low, x high, y low, y high, z low, z high


def box(lo: tuple[float, ...], hi: tuple[float, ...], without: tuple[int, ...] = (), inward: bool = False) -> np.ndarray:
    """A box's triangles, facing out (or ``inward``), with some of its sides left off."""
    lo_, hi_ = np.array(lo, dtype=float), np.array(hi, dtype=float)
    out = []
    for side in range(6):
        if side in without:
            continue
        axis, high = divmod(side, 2)
        u, v = [a for a in range(3) if a != axis]
        quad = np.tile(hi_ if high else lo_, (4, 1))
        quad[:, u], quad[:, v] = [lo_[u], hi_[u], hi_[u], lo_[u]], [lo_[v], lo_[v], hi_[v], hi_[v]]
        out_way = np.cross(quad[1] - quad[0], quad[2] - quad[0])[axis] * (1.0 if high else -1.0) > 0.0
        quad = quad if out_way != inward else quad[::-1]
        out += [quad[[0, 1, 2]], quad[[0, 2, 3]]]
    return np.array(out)


def places_on(tris: np.ndarray, glass: np.ndarray | None = None) -> list[open_skin.Place]:
    return open_skin.open_places(tris, glass, px_m=0.05)


class OpenSkinTest(unittest.TestCase):
    def test_a_closed_hull_has_no_open_place(self) -> None:
        hull = np.concatenate([box((-2, -1, -5), (2, 1, 5)), box((-0.5, 0.5, -1), (0.5, 3, 1))])  # a fin sunk into a body
        self.assertEqual(places_on(hull), [])

    def test_a_box_without_its_bottom_is_seen_through_from_below(self) -> None:
        places = places_on(box((-2, -1, -5), (2, 1, 5), without=(DOWN,)))
        self.assertEqual(len(places), 1)
        self.assertGreater(places[0].looking[1], 0.0, "from below")
        self.assertGreater(places[0].area_m2, 35.0, "the whole 40 m2 underside")

    def test_a_single_sided_overhang_is_found_where_it_hangs(self) -> None:
        shelf = box((2, 0.9, -1), (4, 1.0, 1), without=(DOWN,))
        places = places_on(np.concatenate([box((-2, -1, -5), (2, 1, 5)), shelf]))
        self.assertEqual(len(places), 1)
        np.testing.assert_allclose([places[0].lo[0], places[0].hi[0]], [2.0, 4.0], atol=0.1)

    def test_a_sleeve_with_its_inner_walls_is_closed_and_glass_never_open(self) -> None:
        ends = (4, 5)
        sleeve = np.concatenate([box((-2, -2, -5), (2, 2, 5), without=ends), box((-2, -2, -5), (2, 2, 5), without=ends, inward=True)])
        self.assertEqual(places_on(sleeve), [])
        bare = box((-2, -2, -5), (2, 2, 5), without=ends)
        self.assertNotEqual(places_on(bare), [])
        self.assertEqual(places_on(bare, np.ones(len(bare), dtype=bool)), [])

    def test_only_faces_shut_in_may_be_left_out(self) -> None:
        """A block inside a tube open at one end shows five of its six sides; one inside a closed box shows none."""
        block = box((-1, -1, -1), (1, 1, 1))
        for without, seen in (((5,), 10), ((), 0)):
            shell = np.concatenate([box((-2, -2, -5), (2, 2, 5), without=without), box((-2, -2, -5), (2, 2, 5), without=(5,), inward=True)])
            tris = np.concatenate([shell, block])
            inside = np.arange(len(tris)) >= len(shell)
            found = open_skin.in_sight(tris, inside)
            self.assertFalse(found[~inside].any(), "only the candidates are named")
            self.assertEqual(int(found.sum()), seen, "every side but the one turned to the closed end" if seen else "nothing")


    def test_a_skin_with_its_backs_is_closed_on_the_same_maps(self) -> None:
        """A bare box open below shows its walls and its roof from inside. With their backs drawn it is closed, and its maps are the
        same bits."""
        tris = box((-2, -1, -5), (2, 1, 5), without=(DOWN,))
        self.assertEqual(int(open_skin.seen_behind(tris, px_m=0.05).sum()), len(tris))
        self.assertFalse(open_skin.seen_behind(box((-2, -1, -5), (2, 1, 5)), px_m=0.05).any(), "a closed one needs none")
        mesh = Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.zeros(len(tris), dtype=int), (EARTHFORCE.material("hull"),))
        with tempfile.TemporaryDirectory() as tmp:
            for name, backs in (("bare", False), ("backed", True)):
                (Path(tmp) / name).mkdir()
                _, section = write_textured_mesh(Path(tmp) / name, "box", [TexturedPart(mesh, (0, 0, 0), (), "box")], EARTHFORCE, atlas_px=256, texel_m=0.1,
                                                     occlusion=False, grid=False, backs=backs)
                self.assertEqual((section["triangles"], section.get("backs", 0)), (len(tris) * (2 if backs else 1), len(tris) * backs))
                corners, uvs, owner = far_mesh.read_piece(Path(tmp) / name / "box.glb", section["surfaces"])
                self.assertEqual(len(far_mesh.without_backs(corners, uvs, owner)[0]), len(tris), "a far mesh is cut from the fronts alone")
                self.assertEqual(places_on(*open_skin.corners_of(Path(tmp) / name / "box.glb")) == [], backs)
            for key in ("albedo", "normal", "orm"):
                self.assertEqual(*((Path(tmp) / name / f"box_{key}.png").read_bytes() for name in ("bare", "backed")), key)


    def test_a_hatch_is_shut_by_its_door_which_is_a_prop(self) -> None:
        """A piece's props stand in it at rest: a hull open where a door is drawn apart is closed, and the door turns and moves as its copy says."""
        lid = box((-2, -0.1, -5), (2, 0.1, 5)) @ np.array([[0.0, 1.0, 0.0], [-1.0, 0.0, 0.0], [0.0, 0.0, 1.0]]).T  # modeled standing on its edge
        flat = [0.0, -1.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 1.0, 3.0]  # laid down again, then up to the hull's top
        with tempfile.TemporaryDirectory() as tmp:
            for name, tris in (("hull", box((-2, -1, -5), (2, 1, 5), without=(UP,))), ("lid", lid)):
                corners = tris.reshape(-1, 3)
                write_glb(Path(tmp) / f"{name}.glb", [GlbPrimitive(corners, corners, corners[:, :2], np.arange(len(corners)), name)], name)
            piece = {"pivot": [0.0, 7.0, 0.0], "mesh": {"file": "hull.glb", "lods": [], "sections": [{"name": "aft", "origin": [0.0, 0.0, -3.0]}]}}
            for props in ({}, {"props": {"near_m": 100.0, "kinds": {"lid": {"file": "lid.glb"}}, "groups": [{"kind": "lid", "section": "aft", "transforms": [flat]}]}}):
                (Path(tmp) / "manifest.json").write_text(json.dumps({"pieces": {"hull": {**piece, **props}}}), encoding="utf-8")
                self.assertEqual(open_skin.built_open(Path(tmp))["near"] == [], bool(props))


class BuiltHullsTest(unittest.TestCase):
    def test_no_built_hull_is_seen_through(self) -> None:
        """A quick look at every built asset."""
        folders = [f.parent for f in sorted(BUILT.glob("*/manifest.json"))]
        if not folders:
            self.skipTest("nothing is generated (scripts/gen_assets.sh)")
        for folder in folders:
            if folder.name in STILL_OPEN:
                continue
            with self.subTest(folder.name):
                found = {level: [str(p) for p in places[:4]] for level, places in open_skin.built_open(folder, quick=True).items() if places}
                self.assertEqual(found, {}, "a panel is seen through from behind: give it its underside and edges and build the hull again")


if __name__ == "__main__":
    unittest.main()
