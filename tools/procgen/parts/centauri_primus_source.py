"""The Centauri Primus's source model, the faces its hull draws (``parts/centauri_primus_hull.py`` builds the hull).

The model is a Thingiverse print model of the Primus with its mass driver slung under the bow (docs/third-party.md, "Reference-derived
data"), committed as downloaded in ``assets/source/centauri_primus/`` under Git LFS. Where the file there is still an LFS pointer (a
clone without ``git lfs``), the asset cannot be built.

Its shells are drawn each where the model has it, but for the driver's 133, which the plain ship does not carry, and the turrets', which
``parts/centauri_primus_guns.py`` places. Faces of two shells in one plane are set a little apart so they do not flicker, and the round
parts get more sides (:data:`CURVED`); every other corner stays where it is. What each shell is comes from the measured table
(``parts/centauri_primus_data/shells.json``, written by ``tools/refview/centauri_primus_measure.py``).
"""

from __future__ import annotations

import functools
import importlib.util
import json
from pathlib import Path

import numpy as np

from ..core import coplanar, stl_clean
from ..core.context import REPO_ROOT
from ..core.curved_refine import refined, skinned

MODEL_FILE = REPO_ROOT / "assets" / "source" / "centauri_primus" / "Centauri_primus.stl"
DATA = Path(__file__).with_name("centauri_primus_data") / "shells.json"
LFS_POINTER = b"version https://git-lfs.github.com/spec/"  # how a file Git LFS has not fetched begins
FLAT_CREASE_DEG = 25.0  # faces of a flat-sided part that meet at more than this shade apart
ROUND_CREASE_DEG = 48.0
# The curved parts: how far the curve may stand off a side (m) and how much a side may turn (degrees) before it is halved.
CURVED = {"edge_tube": (0.12, 14.0), "prong": (0.12, 14.0), "strip": (0.12, 26.0), "crown": (0.10, 14.0), "tower": (0.05, 14.0),
          "stern_dome": (0.10, 14.0), "arm": (0.35, 26.0), "wing_inner": (0.15, 14.0), "wing_outer": (0.12, 16.0)}  # fmt: skip
SMOOTH = ("body", "prong_rod", "dome", "dome_knob", "fin", "fin_rod", "tip_fin", "tip_rod", "wing_rod", "nose_tube", "engine_inner", "engine_outer", "crown_lamp", "small_pad", "stern", "spike")
CRATE_M, CRATE_DOWN_M = 4.0, 0.6  # the two crates on the bow's hatch: at least this tall, and how far the model has them hang over it
PAD_GROWS = 1.00506  # how much wider the lower big pads are drawn, to meet the body's rim
LEFT_OUT = ("driver", "turret_")
# The inner wing is drawn to port as the starboard one mirrored: these shells, the last the floor of the recess at its root. The model has the
# same shape on both sides, but to port its red panel, its rim and that floor are one shell, so the rim's rounding tilts slivers of the
# flat panel out of their plane, and they lose its red.
WING = "wing_inner"
MIRRORED = (944, 945, 946, 947, 943)
# The tail fins' rods are plain bars in the model and spindles in the show: how thick they are (a share of the model's) along their
# length, fore to aft; the point stands out past the fin's trailing edge.
SPINDLE = ((-0.05, 0.0), (-0.03, 0.30), (0.0, 0.42), (0.08, 0.60), (0.25, 0.86), (0.45, 1.0), (0.95, 1.0), (1.0, 0.86), (1.07, 0.44), (1.14, 0.0))
SPINDLE_SIDES = 18


def missing(path: Path = MODEL_FILE) -> str:
    """Why the model cannot be read here, or an empty string."""
    where = path.relative_to(REPO_ROOT).as_posix() if path.is_relative_to(REPO_ROOT) else str(path)
    if not path.is_file():
        return f"its source model is not on this machine ({where})"
    with path.open("rb") as f:
        if f.read(len(LFS_POINTER)).startswith(LFS_POINTER):
            return f"its source model has not been fetched ({where} is a Git LFS pointer; run `git lfs pull`)"
    if importlib.util.find_spec("PIL") is None:
        return "Pillow, which the measure script's readers import, is not installed"
    return ""


@functools.lru_cache(maxsize=1)
def table() -> dict:
    return json.loads(DATA.read_text(encoding="utf-8"))


def entries() -> list[dict]:
    """The shells of the bare hull: without the mass driver and the turrets."""
    return [e for e in table()["shells"] if not e["name"].startswith(LEFT_OUT)]


@functools.lru_cache(maxsize=1)
def reference() -> tuple[np.ndarray, np.ndarray]:
    """The whole model in the ship's frame, and each triangle's shell."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import centauri_primus_guns as guns  # noqa: PLC0415

    return guns.ship()


def skin_of(name: str, tris: np.ndarray) -> np.ndarray:
    """A part's faces as drawn, (n, 3, 6): each corner's place and its normal."""
    if name in CURVED:
        off, turn = CURVED[name]
        skin = refined(tris, off, turn, rounds=1, crease_deg=ROUND_CREASE_DEG, least_m=1.0)
    else:
        skin = skinned(tris, ROUND_CREASE_DEG if name in SMOOTH else FLAT_CREASE_DEG)
    return np.concatenate(skin.corners(), axis=2)


def spindle(tris: np.ndarray) -> np.ndarray:
    """A bar along the ship as a round spindle in its box, (n, 3, 6): each corner's place and its normal."""
    lo, hi = tris.reshape(-1, 3).min(axis=0), tris.reshape(-1, 3).max(axis=0)
    mid, half, length = 0.5 * (lo + hi), 0.25 * float((hi - lo)[:2].sum()), float(hi[2] - lo[2])
    t, r = np.array(SPINDLE).T
    turn = 2.0 * np.pi * np.arange(SPINDLE_SIDES + 1) / SPINDLE_SIDES
    way = np.stack([np.cos(turn), np.sin(turn)], axis=1)
    slope = np.gradient(r * half, t * length)
    place = np.concatenate([mid[:2] + half * r[:, None, None] * way, np.broadcast_to((lo[2] + t * length)[:, None, None], (len(t), len(turn), 1))], axis=2)
    normal = np.concatenate([np.broadcast_to(way, (len(t), *way.shape)), np.broadcast_to(-slope[:, None, None], (len(t), len(turn), 1))], axis=2)
    normal /= np.sqrt((normal**2).sum(axis=2, keepdims=True))
    p = np.concatenate([place, normal], axis=2)
    a, b, c, d = p[:-1, :-1], p[1:, :-1], p[1:, 1:], p[:-1, 1:]
    faces = np.concatenate([np.stack([a, d, c], axis=2).reshape(-1, 3, 6), np.stack([a, c, b], axis=2).reshape(-1, 3, 6)])
    n = np.cross(faces[:, 1, :3] - faces[:, 0, :3], faces[:, 2, :3] - faces[:, 0, :3])
    faces = faces[np.sqrt((n * n).sum(axis=1)) > 1e-6]
    n = np.cross(faces[:, 1, :3] - faces[:, 0, :3], faces[:, 2, :3] - faces[:, 0, :3])
    back = (n * faces[..., 3:].mean(axis=1)).sum(axis=1) < 0.0
    faces[back] = faces[back][:, ::-1]
    return faces


def _seated(entry: dict, tris: np.ndarray) -> np.ndarray:
    """A shell without the gap the model leaves at it: the crates hang over the hatch, and the lower big pads are a hand narrower than the
    rim of the body they stand on."""
    y0, y1 = entry["box"][1], entry["box"][4]
    if entry["name"] == "hatch_fitting" and y0 > 0.0 and y1 - y0 > CRATE_M:
        return tris - np.array([0.0, CRATE_DOWN_M, 0.0])
    if entry["name"] == "big_pad" and y1 < 0.0:
        middle = 0.5 * (tris.min(axis=(0, 1)) + tris.max(axis=(0, 1)))
        return middle + (tris - middle) * np.array([PAD_GROWS, 1.0, PAD_GROWS])
    return tris


@functools.lru_cache(maxsize=1)
def drawn() -> list[tuple[dict, np.ndarray]]:
    """Every shell as drawn with its table entry, no two shells' faces left in one plane to flicker."""
    tris, labels = reference()
    order = np.argsort(labels, kind="stable")
    tris, labels = tris[order], labels[order]
    ids, first = np.unique(labels, return_index=True)
    own = {int(i): tris[a:b] for i, a, b in zip(ids, first, [*first[1:], len(labels)], strict=True)}
    kept = entries()
    pieces = coplanar.separate_pieces([stl_clean.cleaned(own[e["id"]]) for e in kept])
    out = [(e, spindle(p) if e["name"] == "fin_rod" else skin_of(e["name"], _seated(e, p))) for e, p in zip(kept, pieces, strict=True)]
    return [(e, p) for e, p in out if e["name"] != WING or e["box"][0] > 0.0] + [_to_port(e, p) for e, p in out if e["id"] in MIRRORED]


def _to_port(entry: dict, skin: np.ndarray) -> tuple[dict, np.ndarray]:
    """A starboard shell and its faces mirrored to port."""
    x0, y0, z0, x1, y1, z1 = entry["box"]
    flip = np.array([-1.0, 1.0, 1.0, -1.0, 1.0, 1.0])
    return {**entry, "box": [-x1, y0, z0, -x0, y1, z1], "section": entry["section"].replace("_r", "_l")}, (skin * flip)[:, ::-1]


__all__ = ["CURVED", "DATA", "LFS_POINTER", "MODEL_FILE", "drawn", "entries", "missing", "reference", "skin_of", "table"]
