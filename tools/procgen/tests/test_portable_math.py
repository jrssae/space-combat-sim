"""The portable math (core.portable_math) agrees with the C library's to the last bits that may differ, and the generators call it
instead of the C library's hypot, cbrt and hyperbolic functions, whose last bits differ between glibc builds."""

from __future__ import annotations

import math
import re
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.core import portable_math as pm

PROCGEN = Path(__file__).resolve().parent.parent
# The C library's own: np.* calls it, math.* too but for math.hypot (CPython's code).
RAW = re.compile(r"(?<![\w.])(?:np|numpy)\.(?:hypot|cbrt|sinh|cosh|tanh|arcsinh|arccosh|arctanh)\b"
                 r"|(?<![\w.])math\.(?:cbrt|sinh|cosh|tanh|asinh|acosh|atanh)\b")


class PortableMathTest(unittest.TestCase):
    def setUp(self) -> None:
        rng = np.random.default_rng(7)
        self.x = rng.uniform(-50.0, 50.0, 5000)
        self.y = rng.uniform(-50.0, 50.0, 5000)

    def test_hypot_is_the_length_to_a_couple_of_ulps(self) -> None:
        got = pm.hypot(self.x, self.y)
        self.assertEqual(got.shape, self.x.shape)
        np.testing.assert_allclose(got, np.hypot(self.x, self.y), rtol=4e-16, atol=0.0)
        self.assertEqual(float(pm.hypot(3.0, 4.0)), 5.0)
        self.assertIsInstance(pm.hypot(3.0, 4.0), np.floating)
        np.testing.assert_array_equal(pm.hypot([0.0, -3.0], [0.0, 4.0]), [0.0, 5.0])

    def test_hypot_is_built_from_exact_operations(self) -> None:
        # The same bits as squaring, adding and taking the root by hand: nothing here can round per machine.
        np.testing.assert_array_equal(pm.hypot(self.x, self.y), np.sqrt(self.x * self.x + self.y * self.y))

    def test_tanh_matches_and_saturates_without_overflow(self) -> None:
        got = pm.tanh(self.x / 10.0)
        np.testing.assert_allclose(got, np.tanh(self.x / 10.0), rtol=1e-15, atol=1e-16)
        self.assertIsInstance(pm.tanh(0.3), float)
        self.assertAlmostEqual(pm.tanh(0.3), math.tanh(0.3), places=15)
        self.assertEqual(pm.tanh(1000.0), 1.0)
        self.assertEqual(pm.tanh(-1000.0), -1.0)
        self.assertEqual(pm.tanh(0.0), 0.0)

    def test_cbrt_is_the_real_cube_root(self) -> None:
        np.testing.assert_allclose(pm.cbrt(self.x), np.cbrt(self.x), rtol=1e-15)
        self.assertAlmostEqual(float(pm.cbrt(-27.0)), -3.0, places=14)

    def test_no_generator_calls_the_c_librarys_varying_functions(self) -> None:
        found = []
        for path in sorted(PROCGEN.rglob("*.py")):
            if "tests" in path.relative_to(PROCGEN).parts or path.name == "portable_math.py":
                continue
            for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                code = line.split("#", 1)[0]
                if RAW.search(code):
                    found.append(f"{path.relative_to(PROCGEN)}:{number}: {line.strip()}")
        self.assertEqual(found, [], "use tools/procgen/core/portable_math.py instead:\n" + "\n".join(found))

    def test_the_pattern_catches_what_it_should(self) -> None:
        for bad in ("r = np.hypot(x, y)", "t = math.tanh(a)", "c = np.cbrt(v)", "s = numpy.sinh(q)"):
            self.assertRegex(bad, RAW)
        for fine in ("r = hypot(x, y)", "d = math.hypot(a, b)", "pm.tanh(x)", "self.np.hypot_like"):
            self.assertNotRegex(fine, RAW)


if __name__ == "__main__":
    unittest.main()
