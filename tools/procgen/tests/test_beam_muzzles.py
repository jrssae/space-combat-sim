"""Every generator in ``tools/procgen/assets`` that makes a capital is asked for its modules, and each beam must start on the hull they draw
(``beam_checks.py``): a new hull is held to it with no line added here."""

from __future__ import annotations

import dataclasses
import importlib
import inspect
import pkgutil
import unittest
from collections.abc import Iterator
from pathlib import Path
from types import ModuleType

import numpy as np

from tools.procgen import assets
from tools.procgen.core import capital as cap
from tools.procgen.core.context import BuildContext
from tools.procgen.parts import capital as cp
from tools.procgen.parts import capital_solids as solids
from tools.procgen.styles.ea_capital import ea_capital
from tools.procgen.tests import beam_checks

# Hulls whose modules take a minute or more to make: checked in the test that makes them anyway.
ELSEWHERE = {"ea_omega": "test_ea_omega_modules.py", "minbari_sharlin": "test_minbari_sharlin_layout.py",
             "isa_victory": "test_isa_victory_layout.py",
             "shadow_battlecrab": "test_shadow_battlecrab.py", "drakh_raider": "test_drakh_raider.py", "drazi_sunhawk": "drazi_hawk_checks.py",
             "drazi_stormfalcon": "test_drazi_stormfalcon.py", "drazi_warbird": "drazi_hawk_checks.py", "ea_warlock": "test_ea_warlock.py"}


def capitals() -> Iterator[tuple[str, ModuleType]]:
    """The asset modules whose ``spec`` is a capital's, by name."""
    for found in pkgutil.iter_modules(assets.__path__):
        module = importlib.import_module(f"{assets.__name__}.{found.name}")
        if "CapitalSpec" in str(inspect.signature(getattr(module, "spec", lambda: None)).return_annotation):
            yield found.name, module


class BeamMuzzleTests(unittest.TestCase):
    def test_every_beam_starts_on_the_hull_as_drawn(self) -> None:
        counts = {}
        for name, module in capitals():
            if name not in ELSEWHERE:
                needs = [p for p in inspect.signature(module.spec).parameters.values() if p.default is p.empty]
                counts[name] = beam_checks.check(self, name, cap.all_modules(module.spec(*[BuildContext(Path("."), seed=42) for _ in needs])))
        self.assertEqual({n: k for n, k in counts.items() if k}, {"vorlon_destroyer": 1, "vorlon_heavy_cruiser": 1, "drakh_carrier": 1, "ea_hyperion": 2, "capital_test_cruiser": 2, "isa_whitestar": 1, "narn_gquan": 2,
                                                                    "organic_test_hull": 1, "ea_aegis": 1, "narn_jadul": 12, "narn_jastat": 10})

    def test_the_slow_hulls_are_checked_where_they_are_made(self) -> None:
        self.assertLessEqual(set(ELSEWHERE), {name for name, _ in capitals()})
        for name, file in ELSEWHERE.items():
            self.assertIn("beam_checks.check(", (Path(__file__).parent / file).read_text(encoding="utf-8"), name)

    def test_a_beam_from_between_two_bulbs_or_off_the_end_of_one_is_found_out(self) -> None:
        bulbs = [solids.box(f"bulb_{k}", (-5.0, y - 5.0, -5.0), (5.0, y + 5.0, 5.0), ea_capital().style) for k, y in enumerate((0.0, 32.0))]
        for at, twin, off in (((0.0, 16.0, 9.0), None, 11.7), ((0.0, 0.0, 9.0), None, 4.0), ((0.0, 0.0, 5.0), (0.0, 32.0, 5.0), 0.0)):
            point = cp.Hardpoint("pair", cp.BEAM, at, (0.0, 0.0, 1.0), (0.0, 1.0, 0.0), {"twin": twin} if twin else {})
            found = beam_checks.off_the_hull([dataclasses.replace(bulbs[0], hardpoints=(point,)), bulbs[1]])
            self.assertEqual(len(found), 2 if twin else 1)
            np.testing.assert_allclose(list(found.values()), off, atol=0.1)
