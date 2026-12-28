"""The resized EA craft through Babylon 5's main docking bay (M10-T70, the Panama T71), and the Centauri shuttle and the Minbari
Flyer that dock there (M10-T58, Q99): each hull's real collision boxes, swept along the mouth's axis (the same x, y silhouette all
the way), must stay clear of the mouth's outline with a margin to spare. The Centauri shuttle flies in with its wings folded. The
outline is the one the game keeps its list of docking ships by (`DockingBayFit.LIST_OPENING`), tighter than the station's mouth."""
from __future__ import annotations

import itertools
import json
import re
import unittest
from pathlib import Path

import numpy as np

REPO = Path(__file__).resolve().parents[3]
ROOT = REPO / "assets" / "generated"
FOLDS = REPO / "data" / "ships" / "wing_folds.json"
BAY_FIT = REPO / "src" / "world" / "docking_bay_fit.gd"
# Craft id -> least clearance (m) wanted when flown level and centred, and when off by the offsets below.
CRAFT = {"ea_shuttle": (9.0, 7.0), "ea_atmo_shuttle": (5.0, 2.0), "ea_construction_tender": (12.0, 10.0),
         "ea_panama": (6.0, 3.5),  # the Panama at 20 m tall (M10-T71)
         # The shuttle folded (Q99); since T97 its wings are the reference's, which rise to the tips and fold 1.2 m taller than
         # the first build's flat ones (4.2 and 2.1 m). The Flyer as it flies.
         "centauri_shuttle": (4.0, 2.0), "minbari_flyer": (10.5, 8.5),
         "ea_survey_shuttle": (5.5, 3.5)}  # its poles and wires pulled in; the pipes along its roof come nearest
# Craft that enter with their wings folded up by their `wing_folds.json` angle.
FOLDED = ("centauri_shuttle",)
OFFSETS = [(dx, dy) for dx in (-2.0, 0.0, 2.0) for dy in (-2.0, 0.0, 2.0)]
ROLLS_DEG = (-2.0, 0.0, 2.0)


def list_opening() -> np.ndarray:
    """The outline of the bay that keeps the list of ships that dock, from the game's source: x across, y up."""
    listed = re.search(r"const LIST_OPENING: Array\[Vector2\] = \[(.*?)\]\n", BAY_FIT.read_text(encoding="utf-8"), re.S)
    if listed is None:
        raise AssertionError(f"no LIST_OPENING in {BAY_FIT.name}")
    return np.array([[float(x), float(y)] for x, y in re.findall(r"Vector2\(([-\d.]+), ([-\d.]+)\)", listed[1])])


def contains(outline: np.ndarray, x: float, y: float) -> bool:
    """Whether a point lies inside an outline (even-odd)."""
    inside = False
    for (x0, y0), (x1, y1) in zip(outline, np.roll(outline, -1, axis=0), strict=True):
        if (y0 > y) != (y1 > y) and x < x0 + (y - y0) * (x1 - x0) / (y1 - y0):
            inside = not inside
    return inside


def fold_deg(craft: str) -> float:
    return float(json.loads(FOLDS.read_text(encoding="utf-8"))[craft]["fold_deg"])


def slides(craft: str) -> dict[str, float]:
    """How far up (m) each chunk of a craft slides for a bay."""
    parts = json.loads(FOLDS.read_text(encoding="utf-8")).get(craft, {}).get("parts", {})
    return {name: float(part["slide"][1]) for name, part in parts.items() if "slide" in part}


def box_shadows(path: Path, fold: float = 0.0, slid: dict[str, float] | None = None) -> list[np.ndarray]:
    """Each collision box seen from ahead: its eight corners projected on x, y (the swept hull's outline pieces). ``fold``
    turns the wings' boxes up about their root joints by that many degrees (`WingFold.wing_turn`), ``slid`` moves the named chunks' up."""
    shadows = []
    data = json.loads(path.read_text())
    joints = {c["name"]: np.array(c["joint"][:2]) for c in data.get("chunks", []) if c["name"].startswith("wing_") and "joint" in c}
    for c in data["collision"]:
        basis = np.array([c["basis"]["x"], c["basis"]["y"], c["basis"]["z"]]).T
        if c["type"] == "box":
            half = np.array(c["size"]) / 2.0
            corners = [np.array(c["position"]) + basis @ (half * np.array(s)) for s in itertools.product((-1, 1), repeat=3)]
            seen = np.array(corners)[:, :2]
            seen = seen + [0.0, next((up for name, up in (slid or {}).items() if c["name"].startswith(name)), 0.0)]
            wing = next((j for name, j in joints.items() if c["name"].startswith(name)), None) if fold else None
            if wing is not None:
                a = np.radians(fold) * (1.0 if wing[0] >= 0.0 else -1.0)
                seen = (seen - wing) @ np.array([[np.cos(a), -np.sin(a)], [np.sin(a), np.cos(a)]]).T + wing
            shadows.append(seen)
        elif c["type"] == "capsule":
            # Round caps seen from the side: a polygon just outside each end circle keeps the check on the safe side.
            axis = basis[:, "xyz".index(c["axis"])] * (c["height"] / 2.0 - c["radius"])
            ring = c["radius"] / np.cos(np.pi / 16) * np.array([[np.cos(t), np.sin(t)] for t in np.arange(16) * np.pi / 8 + np.pi / 16])
            centre = np.array(c["position"])
            shadows.append(np.concatenate([ring + (centre + axis)[:2], ring + (centre - axis)[:2]]))
        else:
            raise AssertionError(f"{c['name']}: {c['type']} is not handled")
    return shadows


def hull2d(points: np.ndarray) -> np.ndarray:
    """Convex hull (monotone chain), counter-clockwise."""
    p = sorted(map(tuple, points))
    def half(seq):
        h: list = []
        for q in seq:
            while len(h) >= 2 and (h[-1][0] - h[-2][0]) * (q[1] - h[-2][1]) - (h[-1][1] - h[-2][1]) * (q[0] - h[-2][0]) <= 0:
                h.pop()
            h.append(q)
        return h[:-1]
    return np.array(half(p) + half(p[::-1]))


def seg_dist(points: np.ndarray, a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """Each point's distance to each segment a-b (rows: points, columns: segments)."""
    ab = b - a
    t = np.clip(((points[:, None, :] - a) * ab).sum(2) / (ab * ab).sum(1), 0.0, 1.0)
    return np.linalg.norm(points[:, None, :] - (a + t[..., None] * ab), axis=2)


def crossing(poly: np.ndarray, outline: np.ndarray) -> bool:
    """Whether any edge of the polygon crosses an edge of the outline."""
    a1, b1, a2, b2 = poly, np.roll(poly, -1, 0), outline, np.roll(outline, -1, 0)
    def side(p, q, r):
        return (q[..., 0] - p[..., 0]) * (r[..., 1] - p[..., 1]) - (q[..., 1] - p[..., 1]) * (r[..., 0] - p[..., 0])
    d1 = side(a2[None], b2[None], a1[:, None]); d2 = side(a2[None], b2[None], b1[:, None])
    d3 = side(a1[:, None], b1[:, None], a2[None]); d4 = side(a1[:, None], b1[:, None], b2[None])
    return bool(((d1 * d2 < 0) & (d3 * d4 < 0)).any())


def clearance(shadows: list[np.ndarray], outline: np.ndarray, dx: float = 0.0, dy: float = 0.0, roll_deg: float = 0.0) -> tuple[float, np.ndarray]:
    """Least gap (m) between the silhouette and the outline (negative: it touches or crosses) and where on the craft it is."""
    r = np.radians(roll_deg)
    rot = np.array([[np.cos(r), -np.sin(r)], [np.sin(r), np.cos(r)]])
    a, b = outline, np.roll(outline, -1, 0)
    best, where = np.inf, np.zeros(2)
    for pts in shadows:
        poly = hull2d(pts @ rot.T + [dx, dy])
        inside = [contains(outline, float(x), float(y)) for x, y in poly]
        gaps = seg_dist(poly, a, b)
        gap = min(float(gaps.min()), float(seg_dist(outline, poly, np.roll(poly, -1, 0)).min()))
        if not all(inside) or crossing(poly, outline):
            gap = -gap
        if gap < best:
            best, where = gap, poly[int(np.argmin(gaps.min(1)))]
    return best, where


class TestEaCraftThroughTheMainBay(unittest.TestCase):
    def test_each_resized_craft_clears_the_mouth_with_a_margin(self) -> None:
        outline = list_opening()
        self.assertEqual(outline.shape, (16, 2))
        for craft, (centred, shifted) in CRAFT.items():
            path = ROOT / craft / "hardpoints.json"
            if not path.exists():
                self.skipTest(f"{craft} is not built")
            shadows = box_shadows(path, fold_deg(craft) if craft in FOLDED else 0.0, slides(craft))
            level, _ = clearance(shadows, outline)
            self.assertGreaterEqual(level, centred, f"{craft} flown level and centred")
            worst = min(clearance(shadows, outline, dx, dy, roll)[0] for (dx, dy), roll in itertools.product(OFFSETS, ROLLS_DEG))
            self.assertGreaterEqual(worst, shifted, f"{craft} off by up to 2 m and 2 degrees of roll")

    def test_the_centauri_shuttles_folded_wings_stand_clear_of_each_other(self) -> None:
        """Folded 110 degrees up (Q99) the tips lean in over the hull, 7 m apart: they must not cross the spine or touch it."""
        path = ROOT / "centauri_shuttle" / "hardpoints.json"
        if not path.exists():
            self.skipTest("centauri_shuttle is not built")
        self.assertEqual(fold_deg("centauri_shuttle"), 110.0)
        names = [c["name"] for c in json.loads(path.read_text())["collision"]]
        shadows = box_shadows(path, fold_deg("centauri_shuttle"))
        right = np.concatenate([s for n, s in zip(names, shadows, strict=True) if n.startswith("wing_r")])
        left = np.concatenate([s for n, s in zip(names, shadows, strict=True) if n.startswith("wing_l")])
        self.assertGreaterEqual(float(right[:, 0].min()), 0.5, "the starboard wing stays on its side of the spine")
        self.assertLessEqual(float(left[:, 0].max()), -0.5, "and the port wing on its own")
        spine_top = max(float(s[:, 1].max()) for n, s in zip(names, shadows, strict=True) if n.startswith("spine"))
        over = np.concatenate([right, left])
        self.assertGreater(float(over[np.abs(over[:, 0]) < 6.0][:, 1].min()), spine_top + 1.0, "the tips stand above the spine")


if __name__ == "__main__":
    unittest.main()
