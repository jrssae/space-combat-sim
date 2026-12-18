"""Build-time tooling for space-combat-sim (never imported by the game)."""

import os as _os

# NumPy's AVX-512 loops round exp, log, tan, power and its sorts differently from its AVX2 ones, and most CI runners have
# AVX-512 while the machines the fixtures are recorded on mostly do not: every tool runs on the AVX2 loops. This only takes
# while NumPy is not loaded yet; tools.numpy_check reports a NumPy that loaded first.
NUMPY_AVX512 = ("X86_V4", "AVX512_ICL", "AVX512_SPR")
_os.environ["NPY_DISABLE_CPU_FEATURES"] = " ".join(
    dict.fromkeys(_os.environ.get("NPY_DISABLE_CPU_FEATURES", "").split() + list(NUMPY_AVX512)))
