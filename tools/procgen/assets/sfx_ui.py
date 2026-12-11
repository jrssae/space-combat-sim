"""``sfx_ui``: the menu sounds (docs/architecture.md section 18, D57, M5-T02), synthesised with NumPy, and the comms squelches
(D53, M5-T06), ElevenLabs picks (``tools/procgen/sources/elevenlabs_sfx/``, ``docs/third-party.md``).

Five mono 16-bit 48 kHz WAVs, each at the reference loudness (-20 LUFS, 50 ms blocks, M8-T12) and peaking at most -1 dBFS, from seeded generators or fixed source files (the same seed gives byte-identical files).
The menu sounds are plain sine tones with a soft attack and a quick decay, so a menu sounds like part of the cockpit:

* ``ui_move`` (0.045 s): a high, quiet tick when the focus moves. Short enough for a held D-pad to stay a patter.
* ``ui_accept`` (0.16 s): two notes rising a fifth (880 then 1320 Hz).
* ``ui_back`` (0.14 s): two notes falling (1100 then 660 Hz).

The squelches frame each comms line:

* ``radio_open`` (0.18 s): a click and a short burst of static as the channel opens.
* ``radio_close`` (0.09 s): a short burst of static ending in a click as it closes.

The manifest has ``kind`` ``audio`` and a ``sounds`` object (file, samples, sample rate, duration and peak level).
"""

from __future__ import annotations

from collections.abc import Callable

import numpy as np

from ..core import audio, loudness
from ..core.context import AssetOutputs, BuildContext
from ..core.source_sounds import source

ASSET_ID = "sfx_ui"
GENERATOR_VERSION = 4


def _note(duration_s: float, freq_hz: float, tau_s: float) -> np.ndarray:
    """One soft note: a sine with a 4 ms attack and an exponential decay."""
    t = audio.time_axis(duration_s)
    tone = audio.sine(audio.phase_from_frequency(np.full_like(t, freq_hz)))
    return tone * audio.attack_decay(t, 0.004, tau_s)


def _two_notes(first_hz: float, second_hz: float, note_s: float, gap_s: float) -> np.ndarray:
    """Two notes one after the other, the second starting ``note_s + gap_s`` in."""
    start = int(round((note_s + gap_s) * audio.SAMPLE_RATE))
    second = _note(note_s, second_hz, 0.05)
    out = np.zeros(start + len(second))
    first = _note(note_s, first_hz, 0.04)
    out[: len(first)] += first
    out[start:] += second
    return out


def ui_move(_rng: np.random.Generator) -> np.ndarray:
    t = audio.time_axis(0.045)
    tick = audio.sine(audio.phase_from_frequency(np.full_like(t, 1500.0)))
    return audio.fade(tick * audio.attack_decay(t, 0.002, 0.012), 0.002, 0.012) * 0.6


def ui_accept(_rng: np.random.Generator) -> np.ndarray:
    return audio.fade(_two_notes(880.0, 1320.0, 0.07, 0.02), 0.002, 0.03)


def ui_back(_rng: np.random.Generator) -> np.ndarray:
    return audio.fade(_two_notes(1100.0, 660.0, 0.06, 0.02), 0.002, 0.03)


SOUNDS: dict[str, Callable[[np.random.Generator], np.ndarray]] = {
    "ui_move": ui_move,
    "ui_accept": ui_accept,
    "ui_back": ui_back,
    "radio_open": source("radio_open"),
    "radio_close": source("radio_close"),
}


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate every sound into ``ctx.out_dir`` at the reference loudness (``loudness.TARGET_LUFS``, M8-T12)."""
    return loudness.write_sound_set(ctx, ASSET_ID, GENERATOR_VERSION, SOUNDS)
