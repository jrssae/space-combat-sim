"""``sfx_ui``: the comms squelches (D53, M5-T06), ElevenLabs picks (``tools/procgen/sources/elevenlabs_sfx/``,
``docs/third-party.md``). The menu sounds are in ``sfx_picks``.

Two mono 16-bit 48 kHz WAVs at the reference loudness (-20 LUFS, 50 ms blocks, M8-T12), peaking at most -1 dBFS. They frame each
comms line:

* ``radio_open`` (0.18 s): a click and a short burst of static as the channel opens.
* ``radio_close`` (0.09 s): a short burst of static ending in a click as it closes.

The manifest has ``kind`` ``audio`` and a ``sounds`` object (file, samples, sample rate, duration and peak level).
"""

from __future__ import annotations

from collections.abc import Callable

import numpy as np

from ..core import loudness
from ..core.context import AssetOutputs, BuildContext
from ..core.source_sounds import source

ASSET_ID = "sfx_ui"
GENERATOR_VERSION = 5


SOUNDS: dict[str, Callable[[np.random.Generator], np.ndarray]] = {
    "radio_open": source("radio_open"),
    "radio_close": source("radio_close"),
}


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate every sound into ``ctx.out_dir`` at the reference loudness (``loudness.TARGET_LUFS``, M8-T12)."""
    return loudness.write_sound_set(ctx, ASSET_ID, GENERATOR_VERSION, SOUNDS)
