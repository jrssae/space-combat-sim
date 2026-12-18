"""Whether the NumPy the asset tools run on is the one every machine shares: the version scripts/build_numpy_noblas.sh pins, built
without BLAS (docs/architecture/assets.md section 9). A NumPy with OpenBLAS picks its kernels by CPU, so its matrix products give
other last bits on another machine and the generated meshes drift.

It also checks that NumPy's AVX-512 loops are off (``tools/__init__.py``).

``python -m tools.numpy_check`` prints the problems and exits 1 if there are any; the asset build and scripts/run_tests.sh run it.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

from tools import NUMPY_AVX512

SCRIPT = Path(__file__).resolve().parent.parent / "scripts" / "build_numpy_noblas.sh"
FIX = "run scripts/build_numpy_noblas.sh --install"


def pinned_version() -> str:
    """The NumPy version scripts/build_numpy_noblas.sh builds."""
    found = re.search(r'^NUMPY_VERSION="([^"]+)"', SCRIPT.read_text(encoding="utf-8"), re.MULTILINE)
    if found is None:
        raise ValueError(f"no NUMPY_VERSION in {SCRIPT}")
    return found.group(1)


def blas_of(config: dict) -> str | None:
    """The BLAS a NumPy build links (its ``show_config`` dicts), or None without one."""
    deps = config.get("Build Dependencies", {})
    for key in ("blas", "lapack"):
        name = str(deps.get(key, {}).get("name", "none"))
        if name != "none":
            return name
    return None


def problems() -> list[str]:
    """What is wrong with the running NumPy, as messages; empty when it is the shared build."""
    import numpy as np

    out = []
    want = pinned_version()
    if np.__version__ != want:
        out.append(f"NumPy {np.__version__} is installed, the asset tools need {want} without BLAS: {FIX}")
    config = np.show_config(mode="dicts")
    blas = blas_of(config)
    if blas is not None:
        out.append(f"NumPy is built with BLAS ({blas}), whose kernels round differently per CPU: {FIX}")
    on = [name for name in config.get("SIMD Extensions", {}).get("found", []) if name in NUMPY_AVX512]
    if on:
        out.append(f"NumPy runs its AVX-512 loops ({' '.join(on)}): it loaded before the tools package could turn them off")
    return out


def main() -> int:
    found = problems()
    for line in found:
        print(f"tools.numpy_check: {line}", file=sys.stderr)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
