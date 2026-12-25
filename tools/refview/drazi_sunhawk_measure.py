"""Measures the Drazi Sunhawk's source model into the generator's table (``parts/drazi_sunhawk_data/shells.json``), as
``drazi_hawk_measure.py`` says.

    .venv/bin/python3 tools/refview/drazi_sunhawk_measure.py
"""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1].parent))

from tools.refview import drazi_hawk_measure as hawk  # noqa: E402

CRUISER = hawk.Cruiser("drazi_sunhawk", "Drazi_Sunhawk_cruiser.stl", "https://www.thingiverse.com/thing:4287565",
                       ("CC BY-NC-SA 4.0", "https://creativecommons.org/licenses/by-nc-sa/4.0/"), 197.0)  # fmt: skip


if __name__ == "__main__":
    sys.exit(hawk.main(CRUISER))
