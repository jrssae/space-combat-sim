"""``sfx_ui`` (AC2 and AC6 of M5): the comms squelches, 48 kHz mono 16-bit, peaks at most -1 dBFS, one loudness reference (M8-T12), byte-identical
per seed. The radio open and close are the ElevenLabs picks (``tools/procgen/sources/elevenlabs_sfx/``) at that loudness."""

from __future__ import annotations

import tempfile
import unittest
import wave
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, sfx_ui
from tools.procgen.core import audio, loudness, source_sounds
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.context import BuildContext

RADIO = ("radio_open", "radio_close")
EXPECTED = RADIO
SR = audio.SAMPLE_RATE


class SfxUiTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        root = Path(cls._tmp.name)
        cls.dir_a, cls.dir_b = root / "a", root / "b"
        cls.out_a = sfx_ui.build(BuildContext(cls.dir_a, seed=42))
        cls.out_b = sfx_ui.build(BuildContext(cls.dir_b, seed=42))
        cls.manifest = manifest_io.read_manifest(cls.dir_a)

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def wav(self, name: str) -> np.ndarray:
        return audio.read_wav(self.dir_a / f"{name}.wav")[0]

    def test_it_is_registered_for_gen_assets(self) -> None:
        self.assertIs(ASSETS["sfx_ui"], sfx_ui.build)

    def test_the_two_wavs_and_an_audio_manifest_are_written(self) -> None:
        names = {p.name for p in self.dir_a.iterdir()}
        self.assertEqual(names, {f"{n}.wav" for n in EXPECTED} | {"manifest.json"})
        self.assertEqual(self.manifest["kind"], "audio")
        self.assertEqual(set(self.manifest["sounds"]), set(EXPECTED))
        self.assertEqual(self.out_a.summary, "2 sounds")
        for name in EXPECTED:
            self.assertEqual(self.manifest["files"][name], f"{name}.wav")
            self.assertNotIn("loop_begin", self.manifest["sounds"][name], "one-shots, not loops")

    def test_every_wav_is_mono_16_bit_48k_with_the_manifest_length(self) -> None:
        for name, entry in self.manifest["sounds"].items():
            with wave.open(str(self.dir_a / entry["file"]), "rb") as f:
                self.assertEqual((f.getnchannels(), f.getsampwidth(), f.getframerate()), (1, 2, 48_000), name)
                self.assertEqual(f.getnframes(), entry["samples"], name)

    def test_peaks_are_at_most_minus_one_dbfs_and_match_the_manifest(self) -> None:
        for name, entry in self.manifest["sounds"].items():
            peak = audio.peak_dbfs(self.wav(name))
            self.assertLessEqual(peak, -1.0, name)
            self.assertAlmostEqual(peak, entry["peak_dbfs"], places=2, msg=name)

    def test_every_sound_is_at_the_loudness_reference(self) -> None:
        for name, entry in self.manifest["sounds"].items():
            level = loudness.loudness_lufs(self.wav(name))
            self.assertAlmostEqual(level, loudness.TARGET_LUFS, delta=loudness.TOLERANCE_LU, msg=name)
            self.assertAlmostEqual(level, entry["loudness_lufs"], places=2, msg=name)

    def test_they_start_and_end_quietly_so_they_do_not_click(self) -> None:
        for name in EXPECTED:
            samples = self.wav(name)
            # The squelches are the picks as generated (no fades), so their opening click is allowed.
            self.assertLess(abs(float(samples[0])), 0.35, f"{name}: no hard start")
            self.assertLess(abs(float(samples[-1])), 0.02, f"{name}: ends at silence")
            self.assertGreater(float(np.std(samples)), 0.02, f"{name}: not silent")
            self.assertLess(abs(float(np.mean(samples))), 0.05, f"{name}: no DC offset")

    def test_the_squelches_frame_a_line_without_outlasting_its_start_or_end(self) -> None:
        opens, closes = len(self.wav("radio_open")) / SR, len(self.wav("radio_close")) / SR
        self.assertGreaterEqual(opens, 0.15)
        self.assertGreaterEqual(closes, 0.05)
        self.assertLessEqual(opens, 0.30)
        self.assertLessEqual(closes, 0.25)
        self.assertGreater(opens, closes, "the open is the longer, the close the short tail")

    def test_the_squelches_are_their_source_files_with_a_gain(self) -> None:
        for name in RADIO:
            source = source_sounds.load(name)
            built = self.wav(name)
            self.assertEqual(len(built), len(source), name)
            gain = float(np.dot(built, source) / np.dot(source, source))
            self.assertLess(float(np.max(np.abs(built - gain * source))), 2.0 / audio.INT16_MAX, f"{name}: only the level changed")

    def test_the_replaced_synthesis_is_gone(self) -> None:
        for name in ("radio_open", "radio_close", "_chirp", "_static", "_place", "ui_move", "ui_accept", "ui_back"):
            self.assertFalse(hasattr(sfx_ui, name), name)

    def test_the_seed_does_not_change_the_squelches(self) -> None:
        other = Path(self._tmp.name) / "other"
        sfx_ui.build(BuildContext(other, seed=7))
        for name in RADIO:
            np.testing.assert_array_equal(self.wav(name), audio.read_wav(other / f"{name}.wav")[0], err_msg=name)

    def test_same_seed_gives_byte_identical_files(self) -> None:
        for name in EXPECTED:
            self.assertEqual((self.dir_a / f"{name}.wav").read_bytes(), (self.dir_b / f"{name}.wav").read_bytes(), name)
        self.assertEqual((self.dir_a / "manifest.json").read_bytes(), (self.dir_b / "manifest.json").read_bytes())


if __name__ == "__main__":
    unittest.main()
