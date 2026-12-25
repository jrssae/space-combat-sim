"""The Minbari Sharlin's shell sorted into what is painted as one: its flat bow plate, the dark walls round the drive, and the rest.

A paint drawn by place alone ends across the faces, and where one ends by a crease the texture's grid shows as teeth. So the shell is
taken apart along its creases into smooth patches (:func:`patches`), and a patch is the plate's, the drive's or the shell's as a whole
(:func:`kinds`): the edges between them are the model's own.
"""

from __future__ import annotations

import functools

import numpy as np

from . import minbari_sharlin_source as source
from .minbari_sharlin_openness import openness

SHELL, PLATE, DRIVE = "shell", "plate", "drive"
BEND_DEG, WELD_M = 25.0, 0.02  # a sharper edge parts two patches; corners this near are one
PLATE_Z = 360.0  # the bow plate lies ahead of this
PLATE_AT, PLATE_LOOKS, PLATE_OFF_M = np.array([0.0, -216.0, 317.0]), np.array([0.0, -0.28, -0.96]), 5.0  # its plane, and how near it is on it
SCRAP_M2 = 150.0  # a patch smaller than this is a scrap: the plate's if it lies on it, whichever way it looks
DRIVE_Z, DRIVE_OPEN = 835.0, 0.5  # a patch wholly astern of this that sees less than so much of the sky is the drive's
RIBS_Z, RIBS_Y, RIBS_X = 957.0, -90.0, 75.0  # ... but for the lower ribs and their web, ahead of, below and outboard of these
BELLY_Y = -330.0  # the ship's flat underside stays pale


def patches(faces: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """A number for each face, the same for all that hang together over edges bent less than :data:`BEND_DEG`."""
    _, corner = np.unique(np.round(faces.reshape(-1, 3) / WELD_M).astype(np.int64), axis=0, return_inverse=True)
    corner = corner.reshape(-1, 3)
    edge = np.sort(np.concatenate([corner[:, [0, 1]], corner[:, [1, 2]], corner[:, [2, 0]]]), axis=1)
    order = np.lexsort(edge.T)
    edge, face = edge[order], np.tile(np.arange(len(faces)), 3)[order]
    twin = (edge[1:] == edge[:-1]).all(axis=1)
    a, b = face[:-1][twin], face[1:][twin]
    flat = (normals[a] * normals[b]).sum(axis=1) > np.cos(np.radians(BEND_DEG))
    a, b = a[flat], b[flat]
    label = np.arange(len(faces))
    while True:
        least = np.minimum(label[a], label[b])
        new = label.copy()
        np.minimum.at(new, a, least)
        np.minimum.at(new, b, least)
        new = new[new]
        if (new == label).all():
            return np.unique(label, return_inverse=True)[1].reshape(-1)
        label = new


def _open(faces: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """How open to the sky each face lies, the mean of four spots on it."""
    spots = ((1 / 3, 1 / 3, 1 / 3), (0.6, 0.2, 0.2), (0.2, 0.6, 0.2), (0.2, 0.2, 0.6))
    at = np.concatenate([(faces * np.array(s)[None, :, None]).sum(axis=1) for s in spots])
    return openness(at, np.tile(normals, (len(spots), 1))).reshape(len(spots), -1).mean(axis=0)


def _sorted(label: np.ndarray, values: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The values patch by patch, and where each patch begins."""
    order = np.argsort(label, kind="stable")
    return values[order], np.unique(label[order], return_index=True)[1]


@functools.lru_cache(maxsize=1)
def kinds() -> np.ndarray:
    """What each of the shell's drawn faces belongs to."""
    faces = source.drawn()["shell"][..., :3]
    cross = np.cross(faces[:, 1] - faces[:, 0], faces[:, 2] - faces[:, 0])
    size = np.maximum(np.sqrt((cross * cross).sum(axis=1)), 1e-9)
    normal, middle = cross / size[:, None], faces.mean(axis=1)
    label = patches(faces, normal)
    whole = np.bincount(label, size)
    mean = lambda v: np.bincount(label, size * v) / whole  # noqa: E731
    first, last = np.full(len(whole), np.inf), np.full(len(whole), -np.inf)
    np.minimum.at(first, label, faces[..., 2].min(axis=1))
    np.maximum.at(last, label, faces[..., 2].max(axis=1))

    astern = (first > DRIVE_Z)[label]
    seen = np.ones(len(faces))
    seen[astern] = _open(faces[astern], normal[astern])
    belly = (mean(normal[:, 1]) < -0.8) & (mean(middle[:, 1]) < BELLY_Y)
    ribs = (last < RIBS_Z) & (mean(middle[:, 1]) < RIBS_Y) & (mean(np.abs(middle[:, 0])) > RIBS_X)
    drive = (first > DRIVE_Z) & (mean(seen) < DRIVE_OPEN) & ~belly & ~ribs

    out = np.full(len(faces), SHELL, dtype=object)
    out[drive[label]] = DRIVE
    off = np.maximum.reduceat(*_sorted(label, np.abs((middle - PLATE_AT) @ PLATE_LOOKS)))
    flat, scrap = (mean(normal[:, 2]) < -0.9) & (mean(normal[:, 1]) < 0.1), 0.5 * whole < SCRAP_M2
    out[((last < PLATE_Z) & np.where(scrap, off < PLATE_OFF_M, flat))[label]] = PLATE
    return out


__all__ = ["DRIVE", "PLATE", "SHELL", "kinds", "patches"]
