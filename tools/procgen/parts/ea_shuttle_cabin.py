"""What the crew shuttle's hull and its cockpit interior share: the pilot's eye, the window it looks through, the ten slots of the upper chines
and the space inside. The hull (``ea_shuttle.py``) opens the slots into that space and names its faces that stand in it; the interior
(``ea_shuttle_cockpit.py``) stands there. The craft's authored frame: x to starboard, y up, z aft from the nose.
"""

from __future__ import annotations

import numpy as np

EYE = (-1.05, 2.365, 5.84)  # the pilot's eye in the port seat, behind that half of the hood's window
HOOD_PANE, HOOD_MOUTH_Z = ((0.236, 1.863), (2.170, 2.585), 5.453), 5.206  # the window's starboard half: x, y and the glass; its mouth ahead of it
# A slot's floor under the starboard chine, its lower and its upper edge (x, y), and where each of the five begins and ends.
SLOT_FLOOR = ((5.47, 1.46), (3.81, 2.53))
SLOT_Z = ((13.75, 14.63), (15.66, 16.55), (17.57, 18.46), (19.49, 20.37), (21.40, 22.29))
# The cabin and the hold behind it as boxes: half width, height and length. The hold's walls lean in like the chines.
CABIN, HOLD = (2.2, (1.55, 2.87), (5.2, 6.76)), (5.9, (1.0, 2.87), (6.74, 24.7))
HOLD_LEAN = (3.80, 2.53, 1.55)  # the hold's wall: this far out at this height, and further by this much for each meter down
# The upper chine between and behind the slots (off the middle, height, length): from the seat the slots are seen so flat that it would
# stand behind them.
CHINE = ((3.75, 7.2), (1.45, 3.0), (11.2, 26.2))
CABIN_ROLE = "canopy_hull"  # the hull's own paint, under a name the cockpit view leaves out
WELL_ROLE = "canopy_well"  # the dark space seen through a slot
WELL_LIP_M, WELL_DEEP_M, WELL_WIDER_M = 0.10, 0.7, (0.20, 0.12)  # the opening's thickness, the space behind it, and its reach past the opening
SAMPLES = 24


def in_cabin(tris: np.ndarray) -> np.ndarray:
    """Which triangles run through the space the interior stands in, or lie in the chine beside it."""
    a, b = (g.reshape(-1) for g in np.meshgrid(np.linspace(0.0, 1.0, SAMPLES), np.linspace(0.0, 1.0, SAMPLES)))
    a, b = a[a + b <= 1.0], b[a + b <= 1.0]
    points = np.einsum("kc,tcx->tkx", np.column_stack([1.0 - a - b, a, b]), tris)
    x, y, z = np.abs(points[..., 0]), points[..., 1], points[..., 2]
    lean = HOLD_LEAN[0] + HOLD_LEAN[2] * (HOLD_LEAN[1] - y)
    inside = np.zeros(x.shape, dtype=bool)
    for (wide, (y0, y1), (z0, z1)), wall in ((CABIN, CABIN[0]), (HOLD, lean)):
        inside |= (x < np.minimum(wide, wall)) & (y > y0) & (y < y1) & (z > z0) & (z < z1)
    (x0, x1), (y0, y1), (z0, z1) = CHINE
    inside |= (x > x0) & (x < x1) & (y > y0) & (y < y1) & (z > z0) & (z < z1)
    return inside.any(axis=1)


def floors(tris: np.ndarray, slots: np.ndarray, out: np.ndarray) -> np.ndarray:
    """Which of the ``slots``' faces are their floors, parallel to the chine they are cut into (``out``: its normal, starboard)."""
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    normal /= np.maximum(np.linalg.norm(normal, axis=1), 1e-12)[:, None]
    side = np.sign(tris.mean(axis=1)[:, 0])
    return slots & (np.abs(normal - np.column_stack([side * out[0], np.full(len(tris), out[1]), np.full(len(tris), out[2])])).max(axis=1) < 0.05)


def wells() -> np.ndarray:
    """The space behind each slot's opening as triangles facing out through it, both sides: the opening's own thickness, then a wider room."""
    (xl, yl), (xh, yh) = SLOT_FLOOR
    up = np.array([xh - xl, yh - yl, 0.0])
    up /= np.linalg.norm(up)
    inward = np.array([-abs(up[1]), -abs(up[0]), 0.0])
    aft = np.array([0.0, 0.0, 1.0])
    quads = []
    for z0, z1 in SLOT_Z:
        mouth = np.array([(xl, yl, z0), (xl, yl, z1), (xh, yh, z1), (xh, yh, z0)])
        inner = mouth + WELL_LIP_M * inward
        wide, tall = WELL_WIDER_M
        grown = inner + np.array([(-1, -1), (1, -1), (1, 1), (-1, 1)]) @ np.array([wide * aft, tall * up])
        far = grown + WELL_DEEP_M * inward
        quads += [[a[i], a[j], b[j], b[i]] for a, b in ((mouth, inner), (grown, far)) for i, j in ((0, 1), (1, 2), (2, 3), (3, 0))]
        quads.append(list(far))
    q = np.array(quads)
    middle = np.repeat(np.array([[0.5 * (xl + xh), 0.5 * (yl + yh), 0.5 * (a + b)] for a, b in SLOT_Z]) + 0.05 * inward, 9, axis=0)
    turned = np.einsum("ij,ij->i", np.cross(q[:, 1] - q[:, 0], q[:, 3] - q[:, 0]), middle - q.mean(axis=1)) < 0.0
    q[turned] = q[turned][:, ::-1]
    tris = q[:, [0, 1, 2, 0, 2, 3]].reshape(-1, 3, 3)
    return np.concatenate([tris, (tris * [-1.0, 1.0, 1.0])[:, ::-1]])


__all__ = ["CABIN_ROLE", "EYE", "HOOD_MOUTH_Z", "HOOD_PANE", "SLOT_FLOOR", "SLOT_Z", "WELL_ROLE", "floors", "in_cabin", "wells"]
