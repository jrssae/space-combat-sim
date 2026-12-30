"""``sfx_combat``: the project's own combat sounds (docs/architecture.md section 15.1 D29, M2-T12), synthesised with NumPy, except
one ElevenLabs pick (``tools/procgen/sources/elevenlabs_sfx/``, ``docs/third-party.md``). Most hulls play ``sfx_picks`` instead.

Eleven mono 16-bit 48 kHz WAVs, each at the reference loudness (-20 LUFS, 50 ms blocks, M8-T12) and peaking at most -1 dBFS, all from seeded generators or fixed source files (the same seed gives byte-identical files):

* ``pulse_fire`` (1.08 s): the Starfury's pulse cannon, our own match for the show's shot (M10-T87, Q82; ``sfx_gun``): shaped
  noise with a sparkle of short tones and a faint ping, approved by the maintainer's A/B.
* ``raider_fire`` (1.08 s): the same shot 3 semitones up, same length (the raiders, and every fighter not on Earth's side).
* ``turret_fire``, ``gun_light``, ``gun_medium``, ``gun_railgun``, ``gun_heavy``: the same shot pitched down and lengthened for
  the bigger guns, by ``sfx_gun.WEAPONS`` (turrets -2 semitones and x1.1, light pulse -3/x1.2, medium pulse and plasma -5/x1.4,
  railgun -7/x1.25, heavy plasma -10/x1.8). Particle cannons, beams, missiles and interceptors keep their own sounds.
* ``mine_detonate`` (1.5 s, ElevenLabs): a mine going off.
* ``main_burst`` (4.0 s, **seamless**): a main pod's roar, shaped on the reference's step roars (M5-T19, D60): noise from
  400 Hz to 16 kHz with the most energy of any octave at 4-8 kHz, a presence peak on a spectrum falling 6.5 dB per octave
  above 1 kHz (fitted over 1-16 kHz, about -5.6 dB per octave), and a slow 3 dB wander at 0.5-1.75 Hz. Nothing below 300 Hz
  (the maintainer's Q7: bright bursts only).
* ``rcs_burst`` (2.0 s, **seamless**): an attitude jet, shaped on the reference's swells: noise from 2 to 16 kHz, brightest at
  6-16 kHz, held flat. The game plays it up to an octave low while the jet spools, so its brightness follows the level.

  The game plays one burst per main pod and per cluster of RCS jets, at their place on the ship, and shapes each voice's
  attack and release from the reference's numbers (``EngineVoices``). Both loops are whole periods of their spectrum and
  wander, and the manifest gives their loop points (0 to the last sample).
* ``weld_arc`` (2.0 s, **seamless**): the construction tender's welder: a 100 Hz buzz under a sizzle from 1.5 to 9 kHz that opens
  and shuts with it, and a crackle of drops spitting off.

The manifest has ``kind`` ``audio`` and a ``sounds`` object (file, samples, sample rate, duration, peak level, loudness and, for the
loops, ``loop_begin`` / ``loop_end``).
"""

from __future__ import annotations

from collections.abc import Callable

import numpy as np

from ..core import audio, loudness
from . import sfx_gun
from ..core.context import AssetOutputs, BuildContext
from ..core.source_sounds import source

ASSET_ID = "sfx_combat"
GENERATOR_VERSION = 13
MAIN_BURST_S = 4.0
RCS_BURST_S = 2.0
WELD_S = 2.0
WELD_HUM_HZ = 100.0  # twice the mains, whole cycles in the loop
WELD_DROPS_S = 45.0  # drops spitting off a second
WANDER_CYCLES = (2, 3, 5, 7)  # the main burst's swells: whole cycles in its loop, 0.5 to 1.75 Hz
WANDER_DB = 3.0  # their peak-to-peak depth


def _band_edges(f: np.ndarray, low_hz: float, high_hz: float) -> np.ndarray:
    """Steep (8th-order) high- and low-pass edges: the noise's band, with nothing to speak of outside it."""
    f = np.maximum(f, 1e-9)
    return 1.0 / np.sqrt((1.0 + (low_hz / f) ** 16) * (1.0 + (f / high_hz) ** 16))


def main_spectrum(f: np.ndarray) -> np.ndarray:
    """The roar's amplitude per hertz: rising 6 dB per octave to 1 kHz, falling 6.5 dB per octave above it, with a 10 dB
    presence peak at 5.7 kHz that makes 4-8 kHz the loudest octave."""
    octaves = np.log2(np.maximum(f, 1e-9) / 1000.0)
    tilt_db = np.where(octaves > 0.0, -6.5 * octaves, 6.0 * octaves)
    peak_db = 10.0 * np.exp(-0.5 * (np.log2(np.maximum(f, 1e-9) / 5657.0) / 0.6) ** 2)
    return 10.0 ** ((tilt_db + peak_db) / 20.0) * _band_edges(f, 400.0, 16000.0)


def rcs_spectrum(f: np.ndarray) -> np.ndarray:
    """The jet's amplitude per hertz: a 2-16 kHz band whose level climbs 9 dB from 2 to 6 kHz and stays up to the top edge
    (set at 14 kHz so the steep roll-off is spent by 16 kHz)."""
    climb = np.clip(np.log2(np.maximum(f, 1e-9) / 2000.0) / np.log2(3.0), 0.0, 1.0)
    return 10.0 ** (9.0 * (climb - 1.0) / 20.0) * _band_edges(f, 2000.0, 14000.0)


def wander_db(t: np.ndarray, phases: np.ndarray) -> np.ndarray:
    """The main burst's slow swells, in dB from 0 to ``WANDER_DB``. Every component is whole cycles of the loop, so the swell
    repeats with it."""

    def swing(x: np.ndarray) -> np.ndarray:
        return sum(np.sin(2.0 * np.pi * cycles / MAIN_BURST_S * x + phase) for cycles, phase in zip(WANDER_CYCLES, phases))

    period = swing(audio.time_axis(MAIN_BURST_S))  # one loop, for the depth
    return WANDER_DB * (swing(np.asarray(t, dtype=float)) - period.min()) / max(float(np.ptp(period)), 1e-12)


def main_burst(rng: np.random.Generator) -> np.ndarray:
    n = int(round(MAIN_BURST_S * audio.SAMPLE_RATE))
    noise = audio.shaped_periodic_noise(rng, n, main_spectrum)
    swell = wander_db(audio.time_axis(MAIN_BURST_S), rng.uniform(0.0, 2.0 * np.pi, len(WANDER_CYCLES)))
    return noise * 10.0 ** (swell / 20.0)


def rcs_burst(rng: np.random.Generator) -> np.ndarray:
    return audio.shaped_periodic_noise(rng, int(round(RCS_BURST_S * audio.SAMPLE_RATE)), rcs_spectrum)


def weld_arc(rng: np.random.Generator) -> np.ndarray:
    """An electric arc: every part of it repeats with the loop."""
    n = int(round(WELD_S * audio.SAMPLE_RATE))
    t = audio.time_axis(WELD_S)
    hum = sum(np.sin(2.0 * np.pi * WELD_HUM_HZ * k * t + phase) / k for k, phase in enumerate(rng.uniform(0.0, 2.0 * np.pi, 9), start=1))
    gate = 0.35 + 0.65 * np.abs(np.sin(np.pi * WELD_HUM_HZ * t)) ** 1.5
    sizzle = audio.shaped_periodic_noise(rng, n, lambda f: _band_edges(f, 1500.0, 9000.0))
    drops = np.where(rng.random(n) < WELD_DROPS_S / audio.SAMPLE_RATE, rng.uniform(0.3, 1.0, n), 0.0)
    decay = np.exp(-t / 0.006)
    spits = np.fft.irfft(np.fft.rfft(drops) * np.fft.rfft(decay), n)  # wraps round, as the loop does
    crackle = audio.shaped_periodic_noise(rng, n, lambda f: _band_edges(f, 700.0, 6000.0)) * spits

    def level(x: np.ndarray, gain: float) -> np.ndarray:
        return gain * x / max(float(np.sqrt(np.mean(x**2))), 1e-12)

    return level(hum, 0.35) + level(sizzle * gate, 0.7) + level(crackle, 0.8)


def _gun(weapon: str) -> Callable[[np.random.Generator], np.ndarray]:
    """A gun of the family, always from the approved noise (``sfx_gun.APPROVED_SEED``), whatever the build's seed."""
    return lambda _rng: sfx_gun.weapon_shot(np.random.default_rng(sfx_gun.APPROVED_SEED), weapon)


## Each gun sound and the row of ``sfx_gun.WEAPONS`` it plays.
GUNS: dict[str, str] = {
    "pulse_fire": "starfury",
    "raider_fire": "raider",
    "turret_fire": "turret",
    "gun_light": "bolt_light",
    "gun_medium": "bolt_medium",
    "gun_railgun": "railgun",
    "gun_heavy": "bolt_heavy",
}

SOUNDS: dict[str, Callable[[np.random.Generator], np.ndarray]] = {
    **{name: _gun(weapon) for name, weapon in GUNS.items()},
    "mine_detonate": source("mine_detonate"),
    "main_burst": main_burst,
    "rcs_burst": rcs_burst,
    "weld_arc": weld_arc,
}
LOOPS = {"main_burst", "rcs_burst", "weld_arc"}


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate every sound into ``ctx.out_dir`` at the reference loudness (``loudness.TARGET_LUFS``, M8-T12)."""
    return loudness.write_sound_set(ctx, ASSET_ID, GENERATOR_VERSION, SOUNDS, LOOPS)
