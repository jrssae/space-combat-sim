"""The Drazi Sunhawk's source model (Thingiverse thing:4287565, CC BY-NC-SA), read as ``parts/drazi_hawk_source.py`` says."""

from __future__ import annotations

from .drazi_hawk_source import HawkSource

THINNED = ((11000, 1900), (10000, 5200), (4000, 2800), (2800, 1900), (2700, 900), (900, 800), (840, 320), (760, 110), (450, 220), (287, 170))
SOURCE = HawkSource("drazi_sunhawk", "Drazi_Sunhawk_cruiser.stl", THINNED)
MODEL_FILE, DATA = SOURCE.model_file, SOURCE.data
missing, table, reference, faces_for, shells = SOURCE.missing, SOURCE.table, SOURCE.reference, SOURCE.faces_for, SOURCE.shells

__all__ = ["DATA", "MODEL_FILE", "SOURCE", "faces_for", "missing", "reference", "shells", "table"]
