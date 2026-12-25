"""The source models of the two Drazi cruisers, the Sunhawk and the Warbird: the faces their hulls draw (``parts/drazi_hawk_hull.py``).

Both are "badhaircut55"'s print models, the same shells but for the stern, each committed as downloaded in ``assets/source/<id>/`` under Git
LFS (docs/third-party.md, "Reference-derived data"). Where a file there is still an LFS pointer (a clone without ``git lfs``), its asset
cannot be built.

Nothing is modeled here. Each shell is closed (``core/shell_close``: the holes where a part ends inside another are filled between the
corners they have), the dense ones are thinned to the class's triangles, and the corners get smooth normals. A port shell is its starboard
twin's mirror image. Which part a shell belongs to comes from the measured table (``parts/<id>_data/shells.json``, written by
``tools/refview/drazi_hawk_measure.py``).
"""

from __future__ import annotations

import dataclasses
import functools
import importlib
import json
from pathlib import Path

import numpy as np

from ..core import coplanar, shell_close, stl_clean
from ..core.context import REPO_ROOT
from ..core.curved_refine import skinned
from ..core.decimate import decimate
from .brakiri_avioki_source import missing as _missing

CREASE_DEG = 35.0  # faces that meet at more than this are shaded apart


@dataclasses.dataclass(frozen=True)
class HawkSource:
    """One cruiser's model. ``thinned`` says how many faces a shell is drawn with, by how many the model gives it (the first row it
    reaches); lighter shells stay whole."""

    asset_id: str
    file: str
    thinned: tuple[tuple[int, int], ...]

    @property
    def model_file(self) -> Path:
        return REPO_ROOT / "assets" / "source" / self.asset_id / self.file

    @property
    def data(self) -> Path:
        return Path(__file__).with_name(f"{self.asset_id}_data") / "shells.json"

    def missing(self) -> str:
        """Why the model cannot be read here, or an empty string."""
        return _missing(self.model_file)

    @functools.lru_cache(maxsize=2)  # noqa: B019
    def table(self) -> dict:
        return json.loads(self.data.read_text(encoding="utf-8"))

    def reference(self) -> tuple[np.ndarray, np.ndarray]:
        """The whole model in the ship's frame, and each triangle's shell."""
        if reason := self.missing():
            raise FileNotFoundError(reason)
        measure = importlib.import_module(f"tools.refview.{self.asset_id}_measure")
        return measure.hawk.ship(measure.CRUISER)

    def faces_for(self, count: int) -> int:
        """How many faces a shell of ``count`` is drawn with."""
        return next((few for least, few in self.thinned if count >= least), count)

    def _shell(self, entry: dict) -> np.ndarray:
        tris, labels = self.reference()
        whole = shell_close.closed(tris[labels == entry["id"]])
        few = self.faces_for(entry["faces"])
        if few >= len(whole):
            return whole
        points, faces = stl_clean.welded(whole)
        points, faces = decimate(points, faces, few)
        return shell_close.closed(points[faces], stl_clean.WELD_M)

    @functools.lru_cache(maxsize=2)  # noqa: B019
    def shells(self) -> dict[str, tuple[np.ndarray, ...]]:
        """Each part's shells as drawn, (n, 3, 6): each corner's place and its smooth normal. Faces of two shells in one plane are set apart."""
        entries = [e for e in self.table()["shells"] if e["faces"] > 2]  # a shell of the Sunhawk's is two loose triangles inside a claw
        apart = coplanar.separate_pieces([self._shell(e) for e in entries])
        out: dict[str, list[np.ndarray]] = {}
        for entry, soup in zip(entries, apart, strict=True):
            out.setdefault(entry["part"], []).append(np.concatenate(skinned(soup, CREASE_DEG, by_area=True).corners(), axis=2))
        return {part: tuple(own) for part, own in out.items()}


__all__ = ["CREASE_DEG", "HawkSource"]
