"""The same generated assets on every x86-64 machine with AVX2: CI's runners and the machines the parity fixtures are recorded on.

NumPy and its bundled OpenBLAS choose their arithmetic kernels by the CPU they load on: AVX-512 where the CPU has it, AVX2 where
it does not, and OpenBLAS a kernel set (and block sizes) per CPU family. Kernels that round differently move the last bits of
sums and products, and the generators turn those bits into different choices: a far mesh's decimation, the order of a hull's
corners, which of two equally flat spots a mount takes. CI's assets then differed from the local ones the parity recordings
were made with. ``pin`` fixes the kernels: no AVX-512 dispatch in NumPy, OpenBLAS on its Haswell kernels with one thread.

Both libraries read these settings when they load, so ``pin`` runs from ``tools/__init__.py``, before any generator imports
NumPy. ``pinned`` tells whether it took effect.
"""

from __future__ import annotations

import ctypes
import glob
import os
import sys

# NumPy's dispatch groups above AVX2 (NumPy 2.5's names: an unknown name only draws an ImportWarning).
NUMPY_OFF = ("X86_V4", "AVX512_ICL", "AVX512_SPR")
BLAS_CORE = "Haswell"  # OpenBLAS's AVX2 and FMA kernels, the ones it picks on the AVX2 machines it was measured on
CPUINFO = "/proc/cpuinfo"


def _cpu_flags() -> set[str]:
    """The CPU's feature flags where the system lists them (Linux), else none."""
    try:
        with open(CPUINFO, encoding="utf-8") as f:
            for line in f:
                if line.startswith("flags"):
                    return set(line.split(":", 1)[1].split())
    except OSError:
        pass
    return set()


def blas_core_wanted() -> str | None:
    """The OpenBLAS kernel set to force, or None on a CPU that could not run it (forcing it there would crash)."""
    return BLAS_CORE if {"avx2", "fma"} <= _cpu_flags() else None


def pin() -> None:
    """Set the kernels before NumPy loads; once it has loaded, this changes nothing (``pinned`` then says so)."""
    if "numpy" in sys.modules:
        return
    os.environ["NPY_DISABLE_CPU_FEATURES"] = " ".join(NUMPY_OFF)
    os.environ["OPENBLAS_NUM_THREADS"] = "1"
    core = blas_core_wanted()
    if core:
        os.environ["OPENBLAS_CORETYPE"] = core


def blas_core() -> str | None:
    """The kernel set NumPy's bundled OpenBLAS runs (None where it cannot be asked, e.g. NumPy on another BLAS)."""
    import numpy

    for path in glob.glob(os.path.join(os.path.dirname(numpy.__file__) + ".libs", "*openblas*")):
        try:
            lib = ctypes.CDLL(path)
        except OSError:
            continue
        for name in ("scipy_openblas_get_corename64_", "scipy_openblas_get_corename", "openblas_get_corename"):
            if hasattr(lib, name):
                fn = getattr(lib, name)
                fn.restype = ctypes.c_char_p
                return fn().decode()
    return None


def problems() -> list[str]:
    """What keeps the kernels from being the pinned ones; empty when ``pin`` took effect."""
    from numpy._core import _multiarray_umath as umath

    out = [f"NumPy dispatches {name}" for name in umath.__cpu_dispatch__ if name in NUMPY_OFF and umath.__cpu_features__.get(name)]
    if os.environ.get("OPENBLAS_NUM_THREADS") != "1":
        out.append("OpenBLAS may use more than one thread")
    wanted, core = blas_core_wanted(), blas_core()
    if wanted and core is not None and core != wanted:
        out.append(f"OpenBLAS runs its {core} kernels, not {wanted}")
    return out


def pinned() -> bool:
    return not problems()


__all__ = ["BLAS_CORE", "NUMPY_OFF", "blas_core", "blas_core_wanted", "pin", "pinned", "problems"]
