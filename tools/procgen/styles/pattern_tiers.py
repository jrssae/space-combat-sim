"""How big a hull's surface pattern is drawn, by the hull's size (M10-T97, the Panama: "a middle ground between capital and
fighter"). A tier sizes the checker squares, the plates, the panel grid and the lines; a hull's look picks one.

The sizes in use before the tiers (for comparison; those hulls keep their own numbers):
- fighter (10-25 m): a panel grid of 0.5-0.9 m (``earthforce`` 0.6), 3 cm lines;
- small craft (8-50 m, the shuttles and the tender): plates in 1.6 x 1.0 to 2.4 x 1.5 m fields, a 0.9 m grid;
- capital (300 m and up, ``styles/capital.py``'s ``PanelMosaic``): plates in 9 x 6 m fields, frames every 7.5 m, the fine pattern in
  a 16 m world-detail tile (plates 0.8-3.2 m, 9 cm lines).

``MID_HULL`` is for hulls of about 50-300 m: the Panama (122 m), and by length the Skylark and the Brezebel (60 m), the Narn transport
(70 m), the Bokmai (80 m), the Saturn 3 (97 m), the Saturn 4s (159 m) and the Saturn 8s (259 m). Only the Panama wears it so far.
The maintainer chose its size, a third of the Panama's first repaint, from a half, a third and a quarter (2026-12-03).
"""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True)
class PatternTier:
    """One size of pattern. ``square_m``: a checker square or quilt plate (along the hull, across it); ``plate_field_m``: the
    patchwork plates' field before it is split; ``plate_scale``: the smallest plate, grime and insets as a multiple of a shuttle's;
    ``panel_m``: the style's panel grid; ``line_m``: a panel line's width (frame lines are drawn as multiples of it)."""

    name: str
    square_m: tuple[float, float]
    plate_field_m: tuple[float, float]
    plate_scale: float
    panel_m: float
    line_m: float

    def scaled(self, k: float, name: str = "") -> PatternTier:
        """The same pattern ``k`` times as big."""
        r = lambda v: round(v * k, 3)  # noqa: E731
        return PatternTier(name or f"{self.name}_x{k:g}", (r(self.square_m[0]), r(self.square_m[1])),
                           (r(self.plate_field_m[0]), r(self.plate_field_m[1])), r(self.plate_scale), r(self.panel_m), r(self.line_m))  # fmt: skip


# The Panama's first repaint (Q130): squares of 3.4 x 2.6 m, read by the maintainer as too large. The middle tier is measured
# against it.
FIRST_PANAMA = PatternTier("first_panama", (3.4, 2.6), (6.0, 4.0), 3.4, 2.6, 0.4)
# A third of the first repaint (squares 1.13 x 0.87 m): the maintainer chose it over a half and a quarter (2026-12-03).
MID_HULL = FIRST_PANAMA.scaled(1 / 3, "mid_hull")
