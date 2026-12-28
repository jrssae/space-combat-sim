"""The construction tender's claw (``claw_grip``, ``claw_release``): a heavy servo closes it, it meets the hull with a dull knock, and
its lock bites twice; letting go is the same machine run backwards. Every knock is dry: nothing in it rings on after the blow.
Part of ``sfx_combat``."""

from __future__ import annotations

from collections.abc import Callable

import numpy as np

from tools.procgen.core import audio

SERVO_S = 1.05
LOW_HZ, TOP_HZ = 70.0, 210.0  # the motor's note at rest and at full speed
TEETH_S = 15.0  # gear teeth that pass in a second at full speed
GRIP_S, RELEASE_S = 1.55, 1.42
SEED = 323  # the approved take's noise, whatever the build's seed


def _knock(rng: np.random.Generator, t: np.ndarray, at_s: float, cutoff_hz: float, thump_hz: float, gain: float) -> np.ndarray:
    """Heavy metal set down on metal and held there: a short burst of noise and one low thump that sags and is gone in 0.1 s."""
    x = np.maximum(t - at_s, 0.0)
    on = t >= at_s
    burst = audio.lowpass(audio.white_noise(rng, len(t)) * on * np.exp(-x / 0.009), cutoff_hz)
    thump = np.sin(2.0 * np.pi * thump_hz * (x + 0.012 * (1.0 - np.exp(-x / 0.02)))) * np.exp(-x / 0.028) * on
    return gain * (2.2 * burst + 0.8 * thump)


def _servo(rng: np.random.Generator, t: np.ndarray, start_s: float, pitch: Callable[[np.ndarray], np.ndarray],
           level: Callable[[np.ndarray], np.ndarray]) -> np.ndarray:
    """A geared motor: a whine with its gears' harmonics, a hiss of brushes, and the teeth passing. Both curves run over 0..1."""
    u = np.clip((t - start_s) / SERVO_S, 0.0, 1.0)
    hz = pitch(u)
    phase = audio.phase_from_frequency(hz)
    whine = sum(gain * np.sin(k * phase + turn) for k, gain, turn in ((1.0, 1.0, 0.0), (2.0, 0.55, 0.4), (3.02, 0.4, 0.0), (6.0, 0.25, 1.0), (11.0, 0.12, 0.0)))
    hiss = audio.bandpass(audio.white_noise(rng, len(t)), 1800.0, 6500.0)
    hiss /= max(float(np.sqrt(np.mean(hiss**2))), 1e-12)
    teeth = np.abs(np.sin(np.pi * np.cumsum(TEETH_S * hz / TOP_HZ) / audio.SAMPLE_RATE)) ** 14
    on = (t >= start_s) & (t <= start_s + SERVO_S)
    return on * level(u) * (0.5 * whine * (1.0 + 0.25 * np.sin(phase / 6.0)) + hiss * (0.10 + 0.35 * teeth))


def _ends(u: np.ndarray, rise: float, fall: float) -> np.ndarray:
    return np.clip(u / rise, 0.0, 1.0) * np.clip((1.0 - u) / fall, 0.0, 1.0)


def claw_grip(_rng: np.random.Generator) -> np.ndarray:
    """The motor runs up and strains as the claw meets the hull; the knock, and the lock's two bites."""
    rng = np.random.default_rng(SEED)
    t = audio.time_axis(GRIP_S)
    out = _servo(rng, t, 0.02, lambda u: LOW_HZ + (TOP_HZ - LOW_HZ) * np.clip(u / 0.45, 0.0, 1.0) ** 0.7 * (1.0 - 0.42 * np.clip((u - 0.8) / 0.2, 0.0, 1.0) ** 1.5),
                 lambda u: _ends(u, 0.06, 0.03) * (0.75 + 0.5 * np.clip((u - 0.75) / 0.25, 0.0, 1.0)))
    out += _knock(rng, t, 0.0, 1500.0, 110.0, 0.4) + _knock(rng, t, SERVO_S + 0.02, 1300.0, 62.0, 2.1)
    out += _knock(rng, t, SERVO_S + 0.17, 2400.0, 130.0, 0.8) + _knock(rng, t, SERVO_S + 0.29, 2400.0, 120.0, 0.9)
    return audio.fade(out, 0.002, 0.05)


def claw_release(_rng: np.random.Generator) -> np.ndarray:
    """The lock snaps back twice, the grip gives, and the motor runs the claw open, falls away, and stops with a small knock."""
    rng = np.random.default_rng(SEED + 1)
    t = audio.time_axis(RELEASE_S)
    out = _servo(rng, t, 0.23, lambda u: LOW_HZ + (TOP_HZ - LOW_HZ) * (0.58 + 0.42 * np.clip(u / 0.15, 0.0, 1.0)) * (1.0 - np.clip((u - 0.3) / 0.7, 0.0, 1.0) ** 1.4),
                 lambda u: _ends(u, 0.03, 0.12) * (1.15 - 0.55 * u))
    out += _knock(rng, t, 0.0, 2400.0, 120.0, 0.9) + _knock(rng, t, 0.09, 2400.0, 130.0, 0.8) + _knock(rng, t, 0.21, 1400.0, 70.0, 2.0)
    out += _knock(rng, t, 0.23 + SERVO_S + 0.01, 1200.0, 85.0, 0.9)
    return audio.fade(out, 0.002, 0.05)
