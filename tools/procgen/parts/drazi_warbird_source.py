"""The Drazi Warbird's source model (Thingiverse thing:4287588, CC BY), read as ``parts/drazi_hawk_source.py`` says. The cowl over the
stern keeps every face, for the frames of its windows."""

from __future__ import annotations

from .drazi_hawk_source import HawkSource

COWL_FACES = 7878  # as the model gives it
WHOLE = 1_000_000
THINNED = ((COWL_FACES + 1, 7600), (COWL_FACES, WHOLE), (4000, 2800), (2800, 1900), (2700, 1300), (900, 800), (880, WHOLE), (840, 320), (760, 110), (450, 220), (287, 170))
SOURCE = HawkSource("drazi_warbird", "Drazi_Warbird_cruiser.stl", THINNED)
MODEL_FILE, DATA = SOURCE.model_file, SOURCE.data
missing, table, reference, faces_for, shells = SOURCE.missing, SOURCE.table, SOURCE.reference, SOURCE.faces_for, SOURCE.shells

__all__ = ["COWL_FACES", "DATA", "MODEL_FILE", "SOURCE", "faces_for", "missing", "reference", "shells", "table"]
