"""The Starfury tests' shared fixture: one build of the default asset and its surface samples (the hull's measure), and the
helpers ``test_starfury_aurora`` and ``test_starfury_hardpoints`` both read. Not a test module itself."""

from __future__ import annotations

import json
import unittest

import numpy as np

from tools.procgen.assets import starfury_aurora as ship
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.context import BuildContext
from tools.procgen.core.obj import read_obj
from tools.procgen.tests.build_cache import shared_build

SYM_TOL = 1e-6
POD_NAMES = ("ur", "lr", "ul", "ll")
SPEC = ship.DEFAULT_SPEC
CHUNK_NAMES = ("cabin", "arm_ur", "arm_lr", "arm_ul", "arm_ll")


def mirrored(v: list[float], axes: str, axis_y: float = 0.0) -> list[float]:
    """``v`` mirrored across x = 0 and/or the horizontal plane y = ``axis_y`` (the pods' centre line)."""
    out = list(v)
    for axis in axes:
        k = "xyz".index(axis)
        out[k] = 2.0 * axis_y - out[k] if axis == "y" else -out[k]
    return out


def slices(placed: list) -> dict[str, tuple[int, int]]:
    """The surface samples in placement order: each sampled part is a contiguous slice."""
    out, start = {}, 0
    for p in placed:
        if p.samples is not None:
            out[p.part.name] = (start, start + len(p.samples))
            start += len(p.samples)
    return out


class StarfuryBuildCase(unittest.TestCase):
    """Builds the default asset once for the whole class (shared with every module in the process), and its surface samples."""

    @classmethod
    def setUpClass(cls) -> None:
        shared = shared_build("starfury_aurora", ship.build)
        cls.dir_a = shared.out_dir
        cls.out_a = shared.result
        cls.manifest = manifest_io.read_manifest(cls.dir_a)
        spacing = ship.DEFAULT_SPACING_M
        cls.placed, _ = ship.body_centre(ship.build_parts(SPEC, ship.STYLE, BuildContext(cls.dir_a, seed=42), spacing,
                                                          ship.COCKPIT_SPACING_FACTOR * spacing))
        sampled = [p.samples for p in cls.placed if p.samples is not None]
        cls.godot_xyz = np.concatenate([s.positions for s in sampled])  # centred Godot frame (the hardpoints frame)
        cls.glass = np.concatenate([s.transmittance() for s in sampled]) > 0.0
        cls.albedo = np.concatenate([s.albedo() for s in sampled])
        cls.hp = json.loads(
            (cls.dir_a / ship.HARDPOINTS_NAME).read_text(encoding="utf-8")
        )
        cls.obj = read_obj(cls.dir_a / ship.OBJ_NAME)
        cls.slices = slices(cls.placed)

    def axis_y(self) -> float:
        """The pods' centre line (the cross is symmetric about it; the origin is the samples' centroid)."""
        return float(np.mean([p["center"][1] for p in self.hp["pods"]]))

    def part(self, name: str) -> np.ndarray:
        a, b = self.slices[name]
        return self.godot_xyz[a:b]

    def chunk_xyz(self) -> dict[str, np.ndarray]:
        """Each chunk's surface samples, body frame."""
        out: dict[str, list[np.ndarray]] = {}
        for p in self.placed:
            if p.samples is not None:
                out.setdefault(ship.chunk_of(p.part.name), []).append(p.samples.positions)
        return {name: np.concatenate(parts) for name, parts in out.items()}
