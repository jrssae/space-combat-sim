"""Math the generators use where the C library's own gives other last bits on another machine.

glibc rewrites its ``hypot``, ``cbrt``, ``sinh``, ``cosh`` and ``tanh`` between releases, and NumPy's ``np.hypot`` and its kin
call them, so Fedora's glibc and Ubuntu's (CI's) round them differently; a generator then keeps another corner and the mesh
changes (the Skylark's pods, the reference Babylon 5's hull corners). These are built from operations that round the same
everywhere: + - * / and sqrt are exact IEEE, and ``expm1`` and ``power`` agree between those glibc builds.
``tools/procgen/tests/test_portable_math.py`` keeps the raw calls out of the generators. ``math.hypot`` is CPython's own code,
not the C library's, and may stay.
"""

from __future__ import annotations

from typing import Any

import numpy as np


def hypot(x: Any, y: Any) -> Any:
    """sqrt(x*x + y*y), elementwise, as np.hypot (an array for arrays, a NumPy scalar for scalars). Unlike np.hypot it can
    overflow past 1e154, far beyond any length here."""
    x, y = np.asarray(x), np.asarray(y)
    return np.sqrt(x * x + y * y)[()]


def tanh(x: Any) -> Any:
    """tanh, elementwise: expm1(-2|x|) gives it without overflow at either end. A float for a float."""
    a = np.abs(np.asarray(x, dtype=float))
    t = np.expm1(-2.0 * a)
    out = np.copysign(-t / (t + 2.0), x)[()]
    return float(out) if isinstance(x, (int, float)) else out


def cbrt(x: Any) -> Any:
    """The real cube root, elementwise."""
    x = np.asarray(x, dtype=float)
    return np.copysign(np.power(np.abs(x), 1.0 / 3.0), x)[()]


__all__ = ["cbrt", "hypot", "tanh"]
