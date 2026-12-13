"""Sounds that come from committed source files instead of a synthesizer: the ElevenLabs picks in
``tools/procgen/sources/elevenlabs_sfx/`` (see the README there). A build reads the WAV, then ``loudness.write_sound_set``
brings it to the reference loudness like every other sound, so the output is byte-identical across builds."""

from __future__ import annotations

from collections.abc import Callable
from pathlib import Path

import numpy as np

from .audio import SAMPLE_RATE, read_wav

SOURCE_DIR = Path(__file__).resolve().parents[1] / "sources" / "elevenlabs_sfx"


def load(name: str) -> np.ndarray:
    """The samples of source file ``name`` (no extension), float in [-1, 1]."""
    samples, rate = read_wav(SOURCE_DIR / f"{name}.wav")
    if rate != SAMPLE_RATE:
        raise ValueError(f"{name}.wav is {rate} Hz, expected {SAMPLE_RATE}")
    return samples


def source(name: str) -> Callable[[np.random.Generator], np.ndarray]:
    """A ``SOUNDS`` entry that plays source file ``name`` as it is (the build's seed does not touch it)."""
    return lambda _rng: load(name)
