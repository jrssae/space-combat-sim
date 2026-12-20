"""The reference Babylon 5 draws no two faces that can flicker (``docs/howto-capital-ship.md`` section 10): the flicker scan
(``hull_gates.flicker_scan``) finds nothing on either piece's hull as written, on the Cobra bays' doors shut, opening and open
with the halls, carriages and lamps round them, on the docking bay's and the cargo bay's doors at every step of their slide, nor on
the far meshes where the asset is generated. The hidden-face step itself is checked on small made-up inputs."""

from __future__ import annotations

import functools
import importlib
import itertools
import unittest
from collections import Counter
from types import SimpleNamespace

import numpy as np

from tools.procgen.assets import babylon5_station_ref as station
from tools.procgen.core import coplanar, hidden_faces
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.floating import parts as connected
from tools.procgen.core.glb import read_glb
from tools.procgen.parts import grid_turret_kit as kit
from tools.procgen.parts import station_ref_cargo_doors as cargo
from tools.procgen.parts import station_ref_cobra as cobra
from tools.procgen.parts import station_ref_docking as dock
from tools.procgen.parts import station_ref_grid_bays as grid_bays
from tools.procgen.parts.station_hardpoints import _arm_turn
from tools.procgen.tests.test_babylon5_station_ref import BUILT, WHY_NOT, _built, quick_build
from tools.refview import hull_gates

OPENINGS = (0.0, 0.5, 1.0)  # how far the doors are open, of their travel
OPEN_LAMPS, SHUT_LAMPS = "cobra_hall_red", "cobra_hall_white"  # one set is drawn at a time: red while the doors are open
# A pair sharing less than this much of its smaller face, or under 10 square centimeters, only shares an edge, moved by the files'
# single precision, or is a crumb of the model's: no surface drawn twice.
SLIVER_SHARE, SLIVER_M2 = 0.01, 1e-3


def _mesh(tris: np.ndarray) -> SimpleNamespace:
    tris = np.asarray(tris, dtype=float).reshape(-1, 3, 3)
    return SimpleNamespace(vertices=tris.reshape(-1, 3), faces=np.arange(3 * len(tris)).reshape(-1, 3))


def _tris(path) -> np.ndarray:
    return np.concatenate([p.positions.astype(float)[p.indices.reshape(-1, 3)] for p in read_glb(path).primitives])


def _welded(tris: np.ndarray) -> np.ndarray:
    """Which connected piece each triangle belongs to, corners within half a millimetre joined (``connected`` rounds to the
    millimetre, so the same corner written in two section files, each in single precision about its own origin, can fall on
    either side of a rounding edge and split a surface the cut runs across)."""
    corners = tris.reshape(-1, 3)
    key = np.unique(corners.round(3), axis=0, return_inverse=True)[1].reshape(-1)
    joins = [key.reshape(-1, 3)[:, [0, 1]], key.reshape(-1, 3)[:, [0, 2]]]  # a triangle's corners
    for shift in itertools.product((0.0, 0.0005), repeat=3):  # a grid half a cell over: two corners that near share a cell on one
        if any(shift):
            cell = np.unique((corners + shift).round(3), axis=0, return_inverse=True)[1].reshape(-1)
            first = np.full(int(cell.max()) + 1, -1)
            first[cell[::-1]] = key[::-1]
            joins.append(np.stack([key, first[cell]], axis=1))
    parent = np.arange(int(key.max()) + 1)

    def find(i: int) -> int:
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    pairs = np.unique(np.concatenate([np.sort(j, axis=1) for j in joins]), axis=0)
    for a, b in pairs[pairs[:, 0] != pairs[:, 1]]:
        parent[find(int(b))] = find(int(a))
    root = np.array([find(int(k)) for k in key.reshape(-1, 3)[:, 0]])
    return np.unique(root, return_inverse=True)[1]


def _crop(tris: np.ndarray, lo: np.ndarray, hi: np.ndarray) -> np.ndarray:
    """Which of ``tris`` reach into the box from ``lo`` to ``hi``."""
    return np.all(tris.max(axis=1) > lo, axis=1) & np.all(tris.min(axis=1) < hi, axis=1)


def _hits(parts: dict[str, np.ndarray]) -> list:
    return hull_gates.flicker_scan({"LOD0": [(name, _mesh(t)) for name, t in parts.items() if len(t)]})["LOD0"]


def _cropped_hits(parts: dict[str, tuple[np.ndarray, np.ndarray]], lo: np.ndarray, hi: np.ndarray, gap_m: float = coplanar.FLICKER_GAP_M) -> list:
    """The flicker scan of ``parts`` (name: triangles, and each triangle's piece as the whole part has it) cut to a box: a piece the
    box cuts in two stays one piece."""
    pieces = []
    for name, (tris, piece) in parts.items():
        keep = np.flatnonzero(_crop(tris, lo, hi))
        if not len(keep):
            continue
        keep = keep[np.argsort(piece[keep], kind="stable")]
        labels, first = np.unique(piece[keep], return_index=True)
        pieces += [(f"{name}#{k}", _mesh(tris[group])) for k, group in zip(labels, np.split(keep, first[1:]), strict=True)]
    return coplanar.flicker_hits(pieces, gap_m)


def _drawn_twice(tris: np.ndarray, pieces: np.ndarray) -> float:
    """How much of ``tris`` one piece draws twice: the area its own same-facing triangles share nearer each other than the flicker
    scan's gap (in one plane, or one just behind the other), found by the scan's own pairing with every triangle its own part."""
    area = 0.5 * np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1)
    shared = 0.0
    for i, j, *_, both, _ in coplanar._fights(tris, np.arange(len(tris)), coplanar.FLICKER_GAP_M, measured=True):  # noqa: SLF001
        if pieces[i] == pieces[j] and both >= max(SLIVER_M2, SLIVER_SHARE * min(area[i], area[j])):
            shared += both
    return shared


@functools.cache
def _rig(asset_id: str) -> kit.Rig:
    return importlib.import_module(f"tools.procgen.assets.{asset_id}").rig()


def _posed(rig: kit.Rig, deploy: float, elevation_deg: float | None = None, azimuth_deg: float = 0.0) -> dict[str, np.ndarray]:
    """The rig's meshes posed as the game poses them (``grid_turret_kit.posed``), each head's copy named apart."""
    seen: Counter = Counter()
    out = {}
    for name, mesh in kit.posed(rig, deploy, elevation_deg, azimuth_deg):
        out[f"{name}~{seen[name]}"] = mesh.vertices[mesh.faces]
        seen[name] += 1
    return out


class GridTurretFlickerTests(unittest.TestCase):
    """The defense grid's turrets, each of its parts against the others, as they deploy, turn and lift their barrels."""

    def test_no_two_parts_of_a_grid_turret_can_flicker(self) -> None:
        for asset_id in sorted({bay.model for bay in grid_bays.BAYS.values()}):
            rig = _rig(asset_id)
            for deploy in (0.0, 0.25, 0.5, 0.75, 1.0):
                for azimuth, elevation in ((0.0, None), (45.0, None), (0.0, 20.0)):
                    posed = _posed(rig, deploy, elevation, azimuth)
                    # with the trim's margin, so a pair right at the gap fails however a mount turns it
                    hits = coplanar.flicker_hits([(k, _mesh(v)) for k, v in posed.items()], hidden_faces.GAP_M, pieces=True)
                    self.assertEqual(hits, [], f"{asset_id}: deployed {deploy:.0%}, turned {azimuth}, raised {elevation}")

    def test_no_piece_of_a_grid_turret_draws_a_surface_twice(self) -> None:
        for asset_id in sorted({bay.model for bay in grid_bays.BAYS.values()}):
            for name, tris in _posed(_rig(asset_id), 0.0).items():
                self.assertEqual(_drawn_twice(tris, connected(tris)), 0.0, f"{asset_id}: {name}")


class HiddenFaceTests(unittest.TestCase):
    @staticmethod
    def _square(x0: float, x1: float, y0: float, y1: float, z: float) -> np.ndarray:
        a, b, c, d = (x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z)
        return np.array([[a, b, c], [a, c, d]], dtype=float)

    def _trim(self, tris: np.ndarray) -> tuple[np.ndarray, dict]:
        source, weights, stats = hidden_faces.trim(tris)
        return hidden_faces.apply(weights, tris[source]), stats

    def test_a_panel_flush_on_a_plate_stays_and_the_plate_under_it_goes(self) -> None:
        plate, panel = self._square(0.0, 10.0, 0.0, 10.0, 0.0), self._square(2.0, 4.0, 2.0, 4.0, 0.0)
        out, stats = self._trim(np.concatenate([plate, panel]))
        self.assertEqual(_hits({"x": out}), [])
        self.assertAlmostEqual(stats["area_m2"], 4.0, places=6)
        self.assertAlmostEqual(float(station._areas(out).sum()), 100.0, places=6, msg="the plate less the panel, and the panel")
        np.testing.assert_array_equal(out[-2:], panel, "the panel is kept whole")

    def test_the_face_behind_loses_and_a_face_wholly_covered_goes(self) -> None:
        front, behind = self._square(0.0, 1.0, 0.0, 1.0, 0.01), self._square(0.2, 0.8, 0.2, 0.8, 0.0)
        out, stats = self._trim(np.concatenate([front, behind]))
        np.testing.assert_array_equal(out, front)
        self.assertEqual((stats["removed"], stats["trimmed"]), (2.0, 0.0))

    def test_new_corners_carry_their_triangles_values(self) -> None:
        plate, panel = self._square(0.0, 10.0, 0.0, 10.0, 0.0), self._square(2.0, 4.0, 2.0, 4.0, 0.0)
        tris = np.concatenate([plate, panel])
        source, weights, _ = hidden_faces.trim(tris)
        uv = tris[:, :, :2] / 10.0  # a planar map: a new corner's UV is where it lies
        np.testing.assert_allclose(hidden_faces.apply(weights, uv[source]), hidden_faces.apply(weights, tris[source])[:, :, :2] / 10.0,
                                   atol=1e-12)

    def test_a_repeated_triangle_goes_and_a_two_sided_one_stays(self) -> None:
        tri = self._square(0.0, 1.0, 0.0, 1.0, 0.0)[:1]
        out, stats = self._trim(np.concatenate([tri, tri[:, [1, 2, 0]], tri[:, ::-1]]))
        self.assertEqual((len(out), stats["repeats"]), (2, 1.0))

    def test_a_surface_one_piece_draws_twice_is_drawn_once_by_its_first_copy(self) -> None:
        a, b, c, d = (0.0, 0.0, 0.0), (4.0, 0.0, 0.0), (4.0, 3.0, 0.0), (0.0, 3.0, 0.0)
        first = np.array([[a, b, c], [a, c, d]])
        second = np.array([[a, b, d], [b, c, d]])  # the same quad, cut along its other diagonal: one piece with the first
        out, stats = self._trim(np.concatenate([first, second]))
        np.testing.assert_array_equal(out, first)
        self.assertEqual((stats["removed"], stats["area_m2"]), (2.0, 12.0))
        self.assertEqual(hidden_faces.self_overlaps(out, connected(out)), [])

    def test_faces_of_one_piece_that_only_share_an_edge_are_left_alone(self) -> None:
        m, corners = (2.0, 2.0, 0.0), [(0.0, 0.0, 0.0), (4.0, 0.0, 0.0), (4.0, 4.0, 0.0), (0.0, 4.0, 0.0)]
        fan = np.array([[m, corners[k], corners[(k + 1) % 4]] for k in range(4)])
        out, stats = self._trim(fan)
        np.testing.assert_array_equal(out, fan)
        self.assertEqual(stats["area_m2"], 0.0)

    def test_faces_apart_or_facing_away_are_left_alone(self) -> None:
        tris = np.concatenate([self._square(0.0, 1.0, 0.0, 1.0, 0.0), self._square(0.0, 1.0, 0.0, 1.0, 0.05),
                               self._square(0.0, 1.0, 0.0, 1.0, 0.01)[:, ::-1]])
        out, stats = self._trim(tris)
        np.testing.assert_array_equal(out, tris)
        self.assertEqual(stats["area_m2"], 0.0)


@unittest.skipIf(WHY_NOT, WHY_NOT)
class StationFlickerTests(unittest.TestCase):
    """The quick build's files, as the game draws them: each piece in its own frame, the drum at rest."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.dir = quick_build()
        cls.pieces = manifest_io.read_manifest(cls.dir)["pieces"]
        cls.hull, cls.props = {}, {}
        for name, piece in cls.pieces.items():
            origin = {s["name"]: np.asarray(s["origin"]) for s in piece["mesh"]["sections"]}
            tris = np.concatenate([_tris(cls.dir / s[key]) + origin[s["name"]] for s in piece["mesh"]["sections"]
                                   for key in ("file", "interior_file") if key in s])
            cls.hull[name] = (tris, _welded(tris))
            kinds = piece["props"]["kinds"]
            for group in piece["props"]["groups"]:
                tris = _tris(cls.dir / kinds[group["kind"]]["file"])
                labels = connected(tris)
                for k, flat in enumerate(group["transforms"]):
                    t = np.asarray(flat).reshape(4, 3).T
                    cls.props[(name, group["kind"], k)] = (tris @ t[:, :3].T + t[:, 3] + origin[group["section"]], labels, t)

    def test_no_two_pieces_of_either_hull_can_flicker(self) -> None:
        for name, (tris, pieces) in self.hull.items():
            everywhere = np.full(3, np.inf)
            self.assertEqual(_cropped_hits({name: (tris, pieces)}, -everywhere, everywhere), [], name)
        for name, piece in self.pieces.items():
            self.assertGreater(piece["hidden_faces"]["trimmed"], 0, f"{name}: the model's own overlaps were found")

    def test_no_piece_of_either_hull_or_any_prop_draws_a_surface_twice(self) -> None:
        # The props count the Cobra hall with its carriages, arms and jaws: boxes laid on boxes, as the hull's hatches.
        self.assertLessEqual({"cobra_hall", "launch_carriage", "launch_arm", "launch_jaw_xpos", "launch_jaw_xneg"},
                             set(self.pieces["drum"]["props"]["kinds"]))
        for name, (tris, pieces) in self.hull.items():
            self.assertEqual(_drawn_twice(tris, pieces), 0.0, name)
        for name, piece in self.pieces.items():
            for kind, entry in piece["props"]["kinds"].items():
                tris = _tris(self.dir / entry["file"])
                self.assertEqual(_drawn_twice(tris, connected(tris)), 0.0, f"{name}: {kind}")

    def test_the_shut_cobra_hatch_is_drawn_once_on_every_arm(self) -> None:
        # The model holds each hatch's panel twice; the six launch hatches lose theirs, the seventh keeps one copy. The panel's
        # height differs a little from arm to arm (the model's arms are not quite round the axis), so each level counts alone.
        tris, _ = self.hull["drum"]
        corners = tris + np.asarray(self.pieces["drum"]["pivot"]) + station.ORIGIN
        normals = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
        normals /= np.maximum(np.linalg.norm(normals, axis=1), 1e-12)[:, None]
        hx, hz = cobra.OPEN_HALF
        xs, zs = np.meshgrid(np.arange(-hx + 1.0, hx - 1.0, 0.25), np.arange(-hz + 1.0, hz - 1.0, 0.25))
        cells = np.stack([xs.ravel(), zs.ravel()], axis=1)
        for angle in cobra.ARMS:
            turn = _arm_turn(angle)
            local = corners @ turn  # across the arm, out from the axis, along it
            local[:, :, 2] -= cobra.FIRST_CENTRE_Z
            top = ((normals @ turn[:, 1] > 0.99) & (local[:, :, 1].min(axis=1) > cobra.PANEL_R[0])
                   & (local[:, :, 1].max(axis=1) < cobra.PANEL_R[1]) & (np.abs(local[:, :, 0]).max(axis=1) < hx + 0.1)
                   & (np.abs(local[:, :, 2]).max(axis=1) < hz + 0.1))
            faces = np.flatnonzero(top)
            height = local[faces, :, 1].mean(axis=1)
            order = np.argsort(height)
            level = np.empty(len(faces), dtype=int)
            level[order] = np.cumsum(np.diff(height[order], prepend=-np.inf) > 0.005)  # faces within 5 mm of the next share a level
            covered = []
            for r in np.unique(level):
                count = np.zeros(len(cells), dtype=int)
                for t in local[faces[level == r]][:, :, [0, 2]]:
                    side = np.array([(t[(k + 1) % 3, 0] - t[k, 0]) * (cells[:, 1] - t[k, 1])
                                     - (t[(k + 1) % 3, 1] - t[k, 1]) * (cells[:, 0] - t[k, 0]) for k in range(3)])
                    count += (np.all(side >= 0.0, axis=0) | np.all(side <= 0.0, axis=0)).astype(int)
                self.assertLessEqual(int(count.max()), 1, f"arm {angle}: a level is drawn twice")
                covered.append(float((count > 0).mean()))
            self.assertGreater(max(covered, default=0.0), 0.8, f"arm {angle}: the panel is there")  # its frame is the rest

    def test_each_prop_alone_cannot_flicker(self) -> None:
        for name, piece in self.pieces.items():
            for kind, entry in piece["props"]["kinds"].items():
                self.assertEqual(_hits({kind: _tris(self.dir / entry["file"])}), [], f"{name}: {kind}")

    def test_the_cobra_bays_cannot_flicker_shut_opening_or_open(self) -> None:
        for arm in range(len(cobra.ARMS)):
            leaves = {key: v for key, v in self.props.items() if key[1].startswith("door_leaf_") and key[2] == arm}
            corners = np.concatenate([v[0] for v in leaves.values()]).reshape(-1, 3)
            reach = cobra.LEAF_TRAVEL + 2.0
            lo, hi = corners.min(axis=0) - reach, corners.max(axis=0) + reach
            around = {f"{key[1]}@{key[2]}": v[:2] for key, v in self.props.items() if key[0] == "drum" and not key[1].startswith("door_leaf_")}
            for opening in OPENINGS:
                drawn = {k: v for k, v in around.items() if not k.startswith(SHUT_LAMPS if opening else OPEN_LAMPS)}
                drawn["drum"] = self.hull["drum"]
                for (_, kind, k), (tris, labels, t) in leaves.items():
                    side = 1.0 if kind.endswith("_r") else -1.0
                    drawn[f"{kind}@{k}"] = (tris + side * opening * cobra.LEAF_TRAVEL * t[:, 0], labels)
                self.assertEqual(_cropped_hits(drawn, lo, hi), [], f"arm {cobra.ARMS[arm]}, {opening:.0%} open")

    def test_the_docking_and_cargo_bay_doors_cannot_flicker_as_they_slide(self) -> None:
        doors = (("drum", "airlock_leaf_upper", dock.turn()[:, 1], dock.OPEN_M), ("drum", "airlock_leaf_lower", -dock.turn()[:, 1], dock.OPEN_M),
                 ("frame", "cargo_door_leaf_starboard", cargo.turn()[:, 1], cargo.OPEN_M),
                 ("frame", "cargo_door_leaf_port", -cargo.turn()[:, 1], cargo.OPEN_M))
        for piece, kind, slide, travel in doors:
            tris, labels, _ = self.props[(piece, kind, 0)]
            for opening in OPENINGS:
                moved = tris + opening * travel * slide
                lo, hi = moved.reshape(-1, 3).min(axis=0) - 1.0, moved.reshape(-1, 3).max(axis=0) + 1.0
                self.assertEqual(_cropped_hits({piece: self.hull[piece], kind: (moved, labels)}, lo, hi), [], f"{kind}, {opening:.0%} open")

    def test_the_grid_turrets_cannot_flicker_against_the_hull_they_are_set_into(self) -> None:
        frame = self.hull["frame"]
        for mount in grid_bays.mounts():
            rig = _rig(grid_bays.BAYS[mount["kind"]].model)
            axes, at = grid_bays.axes(mount), np.asarray(mount["position"], dtype=float)
            for deploy in (0.0, 1.0):
                parts = {name: (tris @ axes + at, connected(tris)) for name, tris in _posed(rig, deploy).items()}
                corners = np.concatenate([t for t, _ in parts.values()]).reshape(-1, 3)
                self.assertEqual(_cropped_hits({"frame": frame, **parts}, corners.min(axis=0) - 1.0, corners.max(axis=0) + 1.0,
                                               hidden_faces.GAP_M), [],
                                 f"{mount['name']}, deployed {deploy:.0%}")


@unittest.skipUnless(_built(), "babylon5_station_ref is not built on this machine")
class FarFlickerTests(unittest.TestCase):
    def test_the_far_meshes_cannot_flicker(self) -> None:
        manifest = _built()
        far = {name: _tris(BUILT.parent / piece["mesh"]["lods"][0]["file"]) for name, piece in manifest["pieces"].items()}
        far["drum"] = far["drum"] + np.asarray(manifest["pieces"]["drum"]["pivot"])
        self.assertEqual(hull_gates.flicker_scan({"far": [(name, _mesh(t)) for name, t in far.items()]}), {"far": []})


if __name__ == "__main__":
    unittest.main()
