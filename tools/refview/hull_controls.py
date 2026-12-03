"""Negative controls for a hull's fidelity checks (M10-T99; docs/howto-capital-ship.md, section 7).

A check is only worth its pass when a crude stand-in fails it. On the Omega a limit calibrated on box proxies let boxes pass,
and the best solid box scored 0.599 against a pass mark of 0.6, which proved little. So every shaped piece's fill check is run
on four stand-ins in the piece's place, and each must miss the bar by ``CONTROL_MARGIN``:
  * the reference piece itself, which must pass (the check can be met at all);
  * a solid box, the piece's box;
  * a stack of boxes, each the piece's extent within one slice of it, along whichever axis scores best (a rough wrapped shape);
  * a slab across the box's two long sides.
The one-hull check has its own control: a group of parts moved off the hull must be reported as floating.
"""
from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from tools.procgen.core import floating
from tools.refview.hull_score import SHELL_IOU, box_triangles, shell_iou, surface_points

CONTROL_MARGIN = 0.1  # how far under the fill bar a control must score
STACK_BOXES = 3  # the box stack's boxes
SLAB_SHARE = 0.2  # the slab's thickness, as a share of the box's shortest side
FLOAT_OFFSET_M = 1.0  # how far the floating control moves its group off the hull
FLOAT_MARGIN_M = 0.5  # the floating group must be found at least this much past the one-hull check's gap


@dataclass(frozen=True)
class ControlScore:
    """One stand-in's score against its check's bar: ``should_pass`` for the reference, else it must fail by the margin."""

    name: str
    score: float
    bar: float
    should_pass: bool
    ok: bool


def solid_box(lo: np.ndarray, hi: np.ndarray) -> np.ndarray:
    """The piece's box as a closed solid."""
    return box_triangles(np.asarray(lo, float), np.asarray(hi, float))


def box_stack(piece: np.ndarray, lo: np.ndarray, hi: np.ndarray, axis: int, n: int = STACK_BOXES) -> np.ndarray:
    """``n`` boxes along one axis of the piece's box, each fitted to the piece's surface inside its slice: a rough wrapped shape."""
    lo, hi = np.asarray(lo, float), np.asarray(hi, float)
    pts = surface_points(piece, max(float((hi - lo).max()) / 200.0, 0.05))
    cuts = np.linspace(lo[axis], hi[axis], n + 1)
    boxes = []
    for a, b in zip(cuts[:-1], cuts[1:], strict=True):
        inside = pts[(pts[:, axis] >= a) & (pts[:, axis] <= b)]
        if not len(inside):
            continue
        blo, bhi = inside.min(0), inside.max(0)
        blo[axis], bhi[axis] = a, b
        boxes.append(box_triangles(blo, bhi))
    return np.concatenate(boxes) if boxes else solid_box(lo, hi)


def slab(lo: np.ndarray, hi: np.ndarray, share: float = SLAB_SHARE) -> np.ndarray:
    """A plate across the box's two longest sides, ``share`` of its shortest side thick, in its middle: a piece flattened."""
    lo, hi = np.asarray(lo, float), np.asarray(hi, float)
    thin = int(np.argmin(hi - lo))
    mid, half = 0.5 * (lo[thin] + hi[thin]), 0.5 * share * (hi[thin] - lo[thin])
    slo, shi = lo.copy(), hi.copy()
    slo[thin], shi[thin] = mid - half, mid + half
    return box_triangles(slo, shi)


def fill_controls(piece: np.ndarray, lo: np.ndarray, hi: np.ndarray, others: np.ndarray | None = None,
                  margin: float = CONTROL_MARGIN) -> list[ControlScore]:
    """The fill check (``hull_score.shell_iou`` at ``SHELL_IOU``) on the reference piece and on each stand-in in its place;
    ``others`` is the rest of the reference there, left out of both as the harness does."""
    def score(tris: np.ndarray) -> float:
        return shell_iou(piece, tris, lo, hi, others)

    stack = max(score(box_stack(piece, lo, hi, axis)) for axis in range(3))  # the stack along its best axis: the strongest stand-in
    scores = (("reference", score(piece), True), ("solid box", score(solid_box(lo, hi)), False), ("box stack", stack, False),
              ("slab", score(slab(lo, hi)), False))
    return [ControlScore(name, round(s, 3), SHELL_IOU, should_pass, s >= SHELL_IOU if should_pass else s <= SHELL_IOU - margin)
            for name, s, should_pass in scores]


def floating_control(hull: np.ndarray, group: np.ndarray, gap_m: float = 0.05, offset_m: float = FLOAT_OFFSET_M) -> list[ControlScore]:
    """The one-hull check (``core/floating.loose_groups``) on the hull with ``group`` in place, which must pass, and with the group
    moved ``offset_m`` off along its direction from the hull's middle, which must be found floating well past the gap."""
    centre = hull.reshape(-1, 3).mean(0)
    away = group.reshape(-1, 3).mean(0) - centre
    away = away / (np.linalg.norm(away) or 1.0)
    out = []
    for name, part, should_pass in (("reference", group, True), ("floating group", group + offset_m * away, False)):
        loose = floating.loose_groups(np.concatenate([hull, part]), gap_m)
        far = max((d for d, *_ in loose), default=0.0)
        ok = not loose if should_pass else far >= gap_m + FLOAT_MARGIN_M
        out.append(ControlScore(name, round(float(far), 3), gap_m, should_pass, ok))
    return out


def report(scores: list[ControlScore]) -> str:
    """One line a stand-in: its score against the bar, and whether it did what a control must."""
    lines = []
    for s in scores:
        need = "pass" if s.should_pass else "fail"
        lines.append(f"{s.name:15s} {s.score:7.3f} (bar {s.bar:.3f}, must {need}) {'OK' if s.ok else 'BROKEN'}")
    return "\n".join(lines)
