"""Build-time tooling for space-combat-sim (never imported by the game)."""

from .numeric_pin import pin

pin()  # before any tool loads NumPy: the same arithmetic kernels on every machine (tools/numeric_pin.py)
