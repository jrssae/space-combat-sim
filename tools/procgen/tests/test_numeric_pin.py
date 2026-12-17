"""The generators run on pinned arithmetic kernels (tools/numeric_pin.py), so CI builds the same assets as the machines the parity
fixtures are recorded on."""

from __future__ import annotations

import os
import subprocess
import sys
import unittest
from pathlib import Path

import numpy as np

from tools import numeric_pin

ROOT = Path(__file__).resolve().parents[3]


class NumericPinTests(unittest.TestCase):
    def test_the_kernels_are_pinned_in_this_process(self) -> None:
        # tools/__init__.py pins them before the first NumPy import, as in every build and test run.
        self.assertEqual(numeric_pin.problems(), [])
        self.assertEqual(os.environ["OPENBLAS_NUM_THREADS"], "1")
        self.assertEqual(os.environ["NPY_DISABLE_CPU_FEATURES"].split(), list(numeric_pin.NUMPY_OFF))

    def test_the_pin_names_numpys_dispatch_groups_above_avx2(self) -> None:
        # A renamed group would only draw an ImportWarning and leave AVX-512 on: every name must be one NumPy dispatches.
        from numpy._core import _multiarray_umath as umath

        if not any(name.startswith("X86") for name in umath.__cpu_baseline__):
            self.skipTest("not an x86-64 NumPy: the assets are built on x86-64 only")
        self.assertLessEqual(set(numeric_pin.NUMPY_OFF), set(umath.__cpu_dispatch__))
        self.assertFalse(any(umath.__cpu_features__.get(name) for name in numeric_pin.NUMPY_OFF))

    def test_openblas_runs_the_pinned_kernels(self) -> None:
        if numeric_pin.blas_core_wanted() is None:
            self.skipTest("this CPU has no AVX2 and FMA, so OpenBLAS keeps its own choice")
        core = numeric_pin.blas_core()
        if core is None:
            self.skipTest(f"NumPy {np.__version__} does not use a bundled OpenBLAS here")
        self.assertEqual(core, numeric_pin.BLAS_CORE)

    def test_numpy_loaded_first_is_caught(self) -> None:
        # The pin cannot act once NumPy has loaded: problems() must say so rather than pass.
        if numeric_pin.blas_core_wanted() is None or numeric_pin.blas_core() is None:
            self.skipTest("no OpenBLAS kernel set to check on this machine")
        env = {k: v for k, v in os.environ.items() if not k.startswith(("OPENBLAS_", "NPY_"))}
        env["OPENBLAS_CORETYPE"] = "Sandybridge"
        code = "import numpy\nfrom tools import numeric_pin\nprint(numeric_pin.problems())"
        out = subprocess.run([sys.executable, "-c", code], cwd=ROOT, env=env, capture_output=True, text=True, check=True).stdout
        self.assertIn("Sandybridge", out)
        self.assertIn("more than one thread", out)


if __name__ == "__main__":
    unittest.main()
