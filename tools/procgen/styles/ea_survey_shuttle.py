"""The survey shuttle's look, an original one: warm white over a sand-gray keel, slate machinery, and ochre survey bands, in the
``ea_civilian`` language at a small craft's scale."""

from __future__ import annotations

from .ea_shuttle import Look, _style

ENGINE_GLOW_SURVEY = 0x9FE0D0  # a pale green-white
OCHRE = 0xC9862B
SURVEY_LOOK = Look(
    _style("ea_survey_shuttle", {"hull": 0xD6D0C0, "hull_panel": 0xA79F8D, "hull_dark": 0x3A4450, "stripe": OCHRE, "band_light": 0xE4E1D8},
           ENGINE_GLOW_SURVEY, edge_wear=0.3, grime=0.09, streaks=0.16),
    bands=((14.6, 0.5, OCHRE), (15.5, 1.3, OCHRE), (27.6, 0.5, OCHRE)), plate_tone=0.07,
)  # fmt: skip
