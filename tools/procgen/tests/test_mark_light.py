"""A lamp's light on a painted name: the game's shader (``assets/shaders/mark_light.gdshaderinc``) and the pool baked into the hull round
it (``core/hull_decals.py``) are the same light. The shader's own text is read and worked out here, so neither can change alone."""

from __future__ import annotations

import re
import unittest
from collections.abc import Callable
from pathlib import Path
from typing import Any

import numpy as np

from tools.procgen.core.hull_decals import flood_light
from tools.procgen.core.markings import FLOOD_GREY

SHADER = Path(__file__).resolve().parents[3] / "assets/shaders/mark_light.gdshaderinc"
LAMP = {"lamp": [0.0, 22.0, 24.0], "direction": [0.0, -0.78, -0.62], "outer_deg": 76.0, "inner_deg": 5.0, "range_m": 105.0, "colour": [0.9, 0.87, 0.81], "strength": 2.4}
ASIDE = {"lamp": [16.0, 30.0, 12.0], "direction": [-0.4, -0.8, -0.45], "outer_deg": 40.0, "inner_deg": 20.0, "range_m": 60.0, "colour": [1.0, 0.8, 0.6], "strength": 0.9}


class Vec(np.ndarray):
    """A shader's vector: an array with the parts it is asked for by name."""

    x, y, z = (property(lambda self, k=k: float(self[k])) for k in range(3))


def _vec(*parts: Any) -> Vec:
    return np.concatenate([np.atleast_1d(np.asarray(p, dtype=float)) for p in parts]).view(Vec)


def shader_light(text: str, glow: dict[str, Any]) -> tuple[Callable[[Any, Any], Any], dict[str, Any]]:
    """The shader's ``lit`` for one lamp, its lines turned into Python's, and every name it sees."""
    direction = np.asarray(glow["direction"], dtype=float)
    names: dict[str, Any] = {"vec3": _vec, "length": np.linalg.norm, "dot": np.dot, "sqrt": np.sqrt, "max": np.maximum, "min": np.minimum, "clamp": np.clip,
                             "lamp": _vec(glow["lamp"]), "direction": _vec(direction / np.linalg.norm(direction)), "range_m": glow["range_m"],
                             "cos_outer": np.cos(np.radians(glow["outer_deg"])), "cos_inner": np.cos(np.radians(glow["inner_deg"])),
                             "light_color": _vec(glow["colour"]), "emission_energy": glow["strength"]}
    lines = []
    for line in re.sub(r"//.*", "", text).splitlines():
        if uniform := re.match(r"uniform \w+ (\w+)", line):
            assert uniform.group(1) in names, f"the lamp has no {uniform.group(1)}"
            continue
        line = re.sub(r"^(?:float|vec\d) (\w+)\((.*)\) \{$", lambda m: f"def {m.group(1)}({re.sub(r'vec[0-9] |float ', '', m.group(2))}):", line)
        lines.append(re.sub(r"^(\s*)(?:const )?(?:float|vec\d) (\w+ =)", r"\1\2", line).rstrip().rstrip(";}"))
    exec("\n".join(lines), names)  # noqa: S102 - our own shader's few lines
    return names["lit"], names


class MarkLightTests(unittest.TestCase):
    def test_the_games_light_on_a_name_is_the_pool_baked_round_it(self) -> None:
        text = SHADER.read_text(encoding="utf-8")
        rng = np.random.default_rng(7)
        points = np.stack([rng.uniform(-60.0, 60.0, 300), rng.uniform(-70.0, 30.0, 300), np.zeros(300)], axis=1)
        paint = rng.uniform(0.0, 0.7, (300, 3))
        for glow in (LAMP, ASIDE):
            lit, names = shader_light(text, glow)
            self.assertEqual(names["FLOOD_GREY"], FLOOD_GREY, "paint gives back the light alike")
            baked = np.minimum(flood_light(points, paint, glow, FLOOD_GREY), 1.0) * glow["strength"]
            game = np.array([lit(_vec(c), _vec(p[:2])) for p, c in zip(points, paint, strict=True)])
            np.testing.assert_allclose(game, baked, atol=1e-6)
            self.assertGreater(float(baked.max()), 0.3)
            self.assertTrue((baked.sum(axis=1) == 0.0).any(), "points in the light and out of it")

    def test_the_light_is_brightest_under_the_lamp_and_dark_print_stays_dark(self) -> None:
        lit, _ = shader_light(SHADER.read_text(encoding="utf-8"), LAMP)
        gray, black = _vec([0.09, 0.09, 0.09]), _vec([0.003, 0.003, 0.003])
        along = [float(lit(gray, _vec([x, 0.0]))[0]) for x in (0.0, 15.0, 30.0, 45.0, 60.0)]
        self.assertEqual(along, sorted(along, reverse=True))
        self.assertLess(along[3], 0.3 * along[0], "it falls off along a long name")
        self.assertLess(float(lit(black, _vec([0.0, 0.0])).max()), 0.03)


if __name__ == "__main__":
    unittest.main()
