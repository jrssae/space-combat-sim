"""``core/chunk_groups``: each piece of a broken ship is one thing. A part that stands apart goes with what it touches, a shell breaks into
fragments with nothing lost, and every collision shape goes with the metal it stands for; on made-up parts and on every built capital."""

from __future__ import annotations

import json
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.core import chunk_groups as cg
from tools.procgen.core import chunk_pieces
from tools.procgen.core.chunk_tears import TEARS
from tools.procgen.core.chunk_walls import TORN_SURFACE
from tools.procgen.core.geometry import Material, Mesh, box
from tools.procgen.core.glb import GlbPrimitive, read_glb

BUILT = Path(__file__).resolve().parents[3] / "assets" / "generated"
MAT = Material("m", (0.5, 0.5, 0.5))
NOWHERE = np.zeros(3)
LOOSE_SHARE = 0.02  # of a piece's skin may stand apart from the rest of it: far below what an eye picks out


def part(size: tuple[float, float, float], at: tuple[float, float, float] = (0.0, 0.0, 0.0)) -> Mesh:
    mesh = box(size, MAT)
    return Mesh(mesh.vertices + np.asarray(at), mesh.faces, mesh.face_material, mesh.materials)


def skin(*parts: Mesh) -> list[GlbPrimitive]:
    """The parts as one surface with a normal and a UV per corner."""
    corners = np.concatenate([p.vertices[p.faces].reshape(-1, 3) for p in parts])
    n = len(corners)
    return [GlbPrimitive(positions=corners.astype(np.float32), normals=np.tile(np.float32([0.0, 0.0, 1.0]), (n, 1)),
                         uv=np.zeros((n, 2), dtype=np.float32), indices=np.arange(n), material="hull")]  # fmt: skip


def ball(radius: float, rings: int = 24) -> Mesh:
    """A sphere's shell about the ship's axis, as quads in two triangles, its poles left open."""
    a, z = np.linspace(0.0, 2.0 * np.pi, 2 * rings, endpoint=False), np.linspace(0.1, np.pi - 0.1, rings)
    points = np.array([[radius * np.sin(t) * np.cos(p), radius * np.sin(t) * np.sin(p), radius * np.cos(t)] for t in z for p in a])
    faces = []
    for i in range(rings - 1):
        for j in range(len(a)):
            p, q, r, s = i * len(a) + j, i * len(a) + (j + 1) % len(a), (i + 1) * len(a) + j, (i + 1) * len(a) + (j + 1) % len(a)
            faces += [[p, r, q], [q, r, s]]
    return Mesh(points, np.array(faces), np.zeros(len(faces), dtype=np.int64), (MAT,))


def dealt(shells: dict | None = None, **chunks: list[GlbPrimitive]) -> dict[str, list[cg.Fragment]]:
    out: dict[str, list[cg.Fragment]] = {}
    for f in cg.dealt_out({name: (some, NOWHERE) for name, some in chunks.items()}, shells):
        out.setdefault(f.section, []).append(f)
    return out


def spans(f: cg.Fragment, axis: int = 2) -> tuple[float, float]:
    at = f.tris.reshape(-1, 3)[:, axis]
    return round(float(at.min()), 3), round(float(at.max()), 3)


class LoosePartTests(unittest.TestCase):
    def test_a_part_that_touches_only_its_neighbor_goes_with_it(self) -> None:
        """A lattice of the hub that is fixed to the arm, the hub itself 20 m away."""
        hub, arm = part((20.0, 20.0, 60.0)), part((20.0, 20.0, 60.0), (60.0, 0.0, 0.0))
        lattice = part((2.0, 20.0, 60.0), (49.0, 0.0, 0.0))
        out = dealt(hub=skin(hub, lattice), arm=skin(arm))
        self.assertEqual({name: len(some) for name, some in out.items()}, {"hub": 1, "arm": 1})
        self.assertEqual(spans(out["hub"][0], 0), (-10.0, 10.0))
        self.assertEqual(spans(out["arm"][0], 0), (48.0, 70.0))

    def test_a_rail_that_lies_on_its_neighbor_goes_with_it_though_its_end_touches_home(self) -> None:
        fore, aft = part((40.0, 40.0, 100.0), (0.0, 0.0, -50.0)), part((40.0, 40.0, 100.0), (0.0, 0.0, 50.5))
        rail = part((2.0, 1.0, 80.0), (0.0, 21.0, 40.0))
        out = dealt(fore=skin(fore, rail), aft=skin(aft))
        self.assertEqual(spans(out["fore"][0]), (-100.0, 0.0))
        self.assertEqual(spans(out["aft"][0], 1), (-20.0, 21.5))

    def test_a_part_that_is_welded_to_its_own_stays(self) -> None:
        fore, aft = part((40.0, 40.0, 100.0), (0.0, 0.0, -50.0)), part((40.0, 40.0, 100.0), (0.0, 0.0, 50.5))
        out = dealt(fore=skin(fore), aft=skin(aft))
        self.assertEqual((spans(out["fore"][0]), spans(out["aft"][0])), ((-100.0, 0.0), (0.5, 100.5)))

    def test_two_as_large_become_two_fragments_and_a_small_one_stays_with_its_section(self) -> None:
        pair = skin(part((20.0, 20.0, 60.0), (-40.0, 0.0, 0.0)), part((20.0, 20.0, 61.0), (40.0, 0.0, 0.0)), part((3.0, 3.0, 3.0)))
        out = dealt(engines=pair)["engines"]
        self.assertEqual(len(out), 2)
        self.assertEqual(sum(len(f.tris) for f in out), 36)
        self.assertGreater(float(out[0].tris[..., 0].max()), 49.0, "the larger comes first")

    def test_what_stays_keeps_its_bytes(self) -> None:
        surface = skin(part((20.0, 20.0, 60.0)))
        alone = dealt(hub=surface)["hub"][0].drawn_from(NOWHERE)
        self.assertEqual(alone[0].positions.tobytes(), surface[0].positions.tobytes())


class ShellTests(unittest.TestCase):
    LINES = ((10.0, 3.0), (-1.0, 10.0), (-10.0, -4.0), (2.0, -10.0))

    @classmethod
    def setUpClass(cls) -> None:
        cls.whole = skin(ball(120.0), part((12.0, 12.0, 12.0), (118.0, 30.0, 0.0)))
        cls.out = dealt({"sphere": cls.LINES}, sphere=cls.whole)["sphere"]

    def test_the_shell_breaks_into_four_uneven_fragments(self) -> None:
        self.assertEqual(len(self.out), 4)
        size = np.array([cg.areas(f.tris).sum() for f in self.out])
        share = size / size.sum()
        self.assertGreater(share.min(), 0.15)
        self.assertGreater(share.max() - share.min(), 0.03)

    def test_nothing_of_it_is_lost(self) -> None:
        whole = self.whole[0]
        before = cg.areas(whole.positions[whole.indices].reshape(-1, 3, 3).astype(float)).sum()
        self.assertAlmostEqual(sum(cg.areas(f.tris).sum() for f in self.out) / before, 1.0, places=5)

    def test_a_lamp_on_a_break_stays_in_one_piece(self) -> None:
        lamps = [f for f in self.out if (np.abs(f.tris - np.array([118.0, 30.0, 0.0])).max(axis=(1, 2)) < 6.1).sum() >= 12]
        self.assertEqual(len(lamps), 1)

    def test_its_breaks_are_ragged(self) -> None:
        """The corners two fragments share lie to both sides of the straight line, meters apart."""
        corners = [{tuple(p) for p in f.tris.reshape(-1, 3).round(3).tolist()} for f in self.out]
        shared = np.array([p for p in set().union(*corners) if sum(p in some for some in corners) > 1])
        for line in self.LINES:
            way = np.array([*line, 0.0]) / np.hypot(*line)
            off = way[0] * shared[:, 1] - way[1] * shared[:, 0]
            mine = off[(shared @ way > 0.0) & (np.abs(off) < 40.0)]
            self.assertGreater(float(np.ptp(mine)), 6.0, line)

    def test_twice_gives_the_same(self) -> None:
        again = dealt({"sphere": self.LINES}, sphere=self.whole)["sphere"]
        self.assertEqual([f.tris.tobytes() for f in again], [f.tris.tobytes() for f in self.out])

    def test_what_is_stuck_in_the_shell_rides_on_the_nearest_fragment(self) -> None:
        rods = [part((4.0, 4.0, 20.0), (100.0 * np.cos(a), 100.0 * np.sin(a), 0.0)) for a in (0.9, 2.4, 4.0, 5.5)]
        loose = cg.Fragment("pins", [cg.Placed(p, NOWHERE, "pins") for p in skin(*rods)])
        riding = cg.ride(loose, self.out)
        self.assertEqual(sorted(f.rides for f in riding), [("sphere", k) for k in range(4)])
        self.assertEqual(sum(len(f.tris) for f in riding), 48)


class ShapeTests(unittest.TestCase):
    def test_a_shape_goes_with_the_metal_it_stands_for(self) -> None:
        hub, arm = part((20.0, 20.0, 60.0)), part((20.0, 20.0, 60.0), (60.0, 0.0, 0.0))
        fragments = cg.dealt_out({"hub": (skin(hub, part((2.0, 20.0, 60.0), (49.0, 0.0, 0.0))), NOWHERE), "arm": (skin(arm), NOWHERE)})
        boxes = {"hub": [(np.array([-10.0, -10.0, -30.0]), np.array([10.0, 10.0, 30.0])), (np.array([48.0, -10.0, -30.0]), np.array([50.0, 10.0, 30.0]))],
                 "arm": [(np.array([50.0, -10.0, -30.0]), np.array([70.0, 10.0, 30.0]))]}  # fmt: skip
        cg.deal_shapes(fragments, boxes)
        self.assertEqual({f.section: f.shapes for f in fragments}, {"hub": {"hub": [0]}, "arm": {"hub": [1], "arm": [0]}})


class BuiltHullTests(unittest.TestCase):
    """What stands in ``assets/generated``; a hull not built, or built before its chunks were dealt out, is left out."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.hulls = {}
        for name in chunk_pieces.hulls():
            path = BUILT / name / "hardpoints.json"
            hardpoints = json.loads(path.read_text(encoding="utf-8")) if path.is_file() else {}
            if hardpoints.get(chunk_pieces.GROUPED):
                cls.hulls[name] = hardpoints

    def bodies(self, name: str) -> list[tuple[str, dict]]:
        return [(c["name"], e) for c in self.hulls[name]["chunks"] for e in (c, *c.get("fragments", ()))]

    def test_every_piece_holds_together(self) -> None:
        """Laid in the ship's frame, as they were dealt out: what touches is told by cells there."""
        for name in self.hulls:
            for section, entry in self.bodies(name):
                if "rides" in entry:
                    continue
                with self.subTest(entry["mesh"]):
                    tris = np.concatenate([p.positions[p.indices].reshape(-1, 3, 3) for p in read_glb(BUILT / name / entry["mesh"]).primitives
                                           if not p.material.startswith(TORN_SURFACE)]).astype(float) + entry["offset"]  # fmt: skip
                    one = np.zeros(len(tris), dtype=np.int64)
                    solid = cg.solids(tris, one)
                    island = cg.Contacts(tris, solid).islands(np.zeros(int(solid.max()) + 1, dtype=np.int64))[solid]
                    size = np.bincount(island, weights=cg.areas(tris))
                    self.assertLess(1.0 - size.max() / size.sum(), LOOSE_SHARE, f"{section}: {len(size)} parts that do not touch")

    def test_every_collision_shape_goes_with_one_piece(self) -> None:
        for name in self.hulls:
            with self.subTest(name):
                manifest = json.loads((BUILT / name / "manifest.json").read_text(encoding="utf-8"))
                counts = {e["name"]: len(e["shapes"]) for e in manifest["collision"]["pieces"]}
                taken: dict[str, list[int]] = {}
                for section, entry in self.bodies(name):
                    for of, some in entry.get("shapes", {section: range(counts[section])}).items():
                        taken.setdefault(of, []).extend(some)
                tear, shapes = TEARS.get(name), {e["name"]: e["shapes"] for e in manifest["collision"]["pieces"]}
                halved = {(of, k) for of in tear.outer for k in range(counts[of]) if tear.halves(shapes[of][k])} if tear else set()
                self.assertEqual({of: sorted(some) for of, some in taken.items()},
                                 {of: [k for k in range(n) if (of, k) not in halved] for of, n in counts.items() if n})  # fmt: skip

    def test_the_spheres_break_in_four_and_the_stations_corners_in_eight(self) -> None:
        for name, sections, pieces in (("ea_asimov", ["habitat"], 4), ("ea_mining_transport", ["sphere_fore", "sphere_aft"], 4),
                                       ("centauri_station", ["upper_fore", "upper_aft", "lower_fore", "lower_aft"], 8)):  # fmt: skip
            if name in self.hulls:
                self.assertEqual(sum(section in sections for section, _ in self.bodies(name)), pieces, name)


if __name__ == "__main__":
    unittest.main()
