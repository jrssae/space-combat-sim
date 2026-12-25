"""The Starfury tests' shared fixture: one build of the default asset and its surface samples (the hull's measure), made once
per process however many classes read them, and the helpers ``test_starfury_aurora`` and ``test_starfury_hardpoints`` both
use. Not a test module itself."""

from __future__ import annotations

import json
import unittest
from functools import cache
from types import SimpleNamespace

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


@cache
def default_build() -> SimpleNamespace:
    """The default asset's build and its surface samples, made once per process: the samples cost as much as the build."""
    shared = shared_build("starfury_aurora", ship.build)
    dir_a = shared.out_dir
    spacing = ship.DEFAULT_SPACING_M
    placed, _ = ship.body_centre(ship.build_parts(SPEC, ship.STYLE, BuildContext(dir_a, seed=42), spacing,
                                                  ship.COCKPIT_SPACING_FACTOR * spacing))
    sampled = [p.samples for p in placed if p.samples is not None]
    return SimpleNamespace(
        dir_a=dir_a,
        out_a=shared.result,
        manifest=manifest_io.read_manifest(dir_a),
        placed=placed,
        godot_xyz=np.concatenate([s.positions for s in sampled]),  # centred Godot frame (the hardpoints frame)
        glass=np.concatenate([s.transmittance() for s in sampled]) > 0.0,
        canopy=np.concatenate([np.array(["canopy" in m.name for m in s.materials])[s.material] for s in sampled]),
        albedo=np.concatenate([s.albedo() for s in sampled]),
        hp=json.loads((dir_a / ship.HARDPOINTS_NAME).read_text(encoding="utf-8")),
        obj=read_obj(dir_a / ship.OBJ_NAME),
        slices=slices(placed),
    )


class StarfuryBuildCase(unittest.TestCase):
    """The default build and its surface samples on the class, shared with every class and module in the process (read only)."""

    @classmethod
    def setUpClass(cls) -> None:
        for name, value in vars(default_build()).items():
            setattr(cls, name, value)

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
