"""The asset tools run on the shared NumPy: the pinned version, built without BLAS (scripts/build_numpy_noblas.sh), its AVX-512
loops off, and the asset build refuses any other."""

from __future__ import annotations

import io
import platform
import unittest
from contextlib import redirect_stderr
from unittest import mock

import numpy as np

from tools import numpy_check
from tools.procgen import __main__ as cli

OPENBLAS = {"Build Dependencies": {"blas": {"name": "scipy-openblas", "found": True}, "lapack": {"name": "scipy-openblas"}}}
NONE = {"Build Dependencies": {"blas": {"name": "none"}, "lapack": {"name": "none"}}}


class NumpyCheckTest(unittest.TestCase):
    def test_a_blas_build_is_named_and_a_plain_one_passes(self) -> None:
        self.assertEqual(numpy_check.blas_of(OPENBLAS), "scipy-openblas")
        self.assertIsNone(numpy_check.blas_of(NONE))
        self.assertEqual(numpy_check.blas_of({"Build Dependencies": {"blas": {"name": "none"}, "lapack": {"name": "mkl"}}}), "mkl")

    def test_avx512_loops_are_reported(self) -> None:
        config = {**NONE, "SIMD Extensions": {"found": ["X86_V3", "X86_V4", "AVX512_ICL"]}}
        with mock.patch("numpy.show_config", return_value=config), mock.patch.object(numpy_check, "pinned_version", return_value=np.__version__):
            found = numpy_check.problems()
        self.assertEqual(len(found), 1)
        self.assertIn("X86_V4 AVX512_ICL", found[0])

    def test_the_tools_package_turns_avx512_off_before_numpy_loads(self) -> None:
        import os

        import tools

        for name in tools.NUMPY_AVX512:
            self.assertIn(name, os.environ["NPY_DISABLE_CPU_FEATURES"].split())

    def test_the_version_is_read_from_the_build_script(self) -> None:
        self.assertRegex(numpy_check.pinned_version(), r"^\d+\.\d+\.\d+$")

    @unittest.skipUnless(platform.system() == "Linux" and platform.machine() == "x86_64", "the asset tools run on Linux x86-64")
    def test_this_machine_runs_the_shared_numpy(self) -> None:
        self.assertEqual(numpy_check.problems(), [], "the asset tools need NumPy without BLAS: run scripts/build_numpy_noblas.sh --install")

    def test_the_asset_build_refuses_another_numpy(self) -> None:
        err = io.StringIO()
        with mock.patch("tools.numpy_check.problems", return_value=["NumPy is built with BLAS (x)"]), redirect_stderr(err), \
                mock.patch.object(cli, "timed_build") as build:
            self.assertEqual(cli.main(["build", "nav_buoy", "--out", "/nonexistent"]), cli.EXIT_USAGE)
        build.assert_not_called()
        self.assertIn("NumPy is built with BLAS", err.getvalue())


if __name__ == "__main__":
    unittest.main()
