"""``ea_omega`` (M10-T68): the Omega's spec has no problems in any look, and the looks and the renegade livery hook. Each look builds
its own modules (about a minute each), so this file holds only the checks that need every look (split from ``test_ea_omega_build``
to stay under about 5 minutes a file).
"""

from __future__ import annotations

import unittest

from tools.procgen.assets import ea_omega as eo
from tools.procgen.core import capital as cap
from tools.procgen.styles.ea_capital import DEFAULT_LOOK, LOOKS, ea_capital
from tools.procgen.tests import omega_fixture as fx


def setUpModule() -> None:  # noqa: N802 - unittest's hook
    fx.cache_modules()


def tearDownModule() -> None:  # noqa: N802 - unittest's hook
    fx.uncache_modules()


class OmegaLookTests(unittest.TestCase):
    def test_the_spec_has_no_problems_in_any_look(self) -> None:
        for look in LOOKS:
            self.assertEqual(cap.problems(eo.spec(look)), [], look)

    def test_the_looks_and_the_livery_hook(self) -> None:
        self.assertEqual(sorted(LOOKS), ["a", "b", "c"])
        self.assertIn(DEFAULT_LOOK, LOOKS)
        plain = ea_capital(DEFAULT_LOOK).style
        marked = ea_capital(DEFAULT_LOOK, livery={"stripe": 0x101010}).style
        self.assertNotEqual(plain.material("stripe").albedo, marked.material("stripe").albedo, "the livery repaints its role")
        self.assertEqual(plain.material("hull").albedo, marked.material("hull").albedo, "and only that role")
        self.assertNotEqual(plain.material("stripe").name, marked.material("stripe").name, "under its own material name")
        with self.assertRaises(ValueError):
            ea_capital("d")
        with self.assertRaises(ValueError):
            ea_capital(DEFAULT_LOOK, livery={"no_such_role": 0})


if __name__ == "__main__":
    unittest.main()
