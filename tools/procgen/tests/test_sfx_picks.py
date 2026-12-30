"""``sfx_picks``: every pick is its committed source file with a gain and nothing else, at the one loudness reference; the engines
and the held jump point loop without a click or a dip; the source folder documents each file and is hidden from Godot."""

from __future__ import annotations

import tempfile
import unittest
import wave
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, sfx_combat, sfx_picks, sfx_ui
from tools.procgen.core import audio, loudness, source_sounds
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.context import BuildContext

SR = audio.SAMPLE_RATE


class SfxPicksTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            sfx_picks.build(BuildContext(out, seed=42))
            cls.files = {p.name for p in out.iterdir()}
            cls.manifest = manifest_io.read_manifest(out)
            cls.wav = {name: audio.read_wav(out / f"{name}.wav")[0] for name in sfx_picks.SOUNDS}

    def test_it_is_registered_and_writes_every_pick_once(self) -> None:
        self.assertIs(ASSETS["sfx_picks"], sfx_picks.build)
        self.assertEqual(self.files, {f"{name}.wav" for name in sfx_picks.SOUNDS} | {"manifest.json"})
        self.assertEqual(len(sfx_picks.LOOPS + sfx_picks.ONE_SHOTS), len(sfx_picks.SOUNDS), "no name twice")
        for other in (sfx_combat, sfx_ui):
            self.assertFalse(set(other.SOUNDS) & set(sfx_picks.SOUNDS), f"{other.ASSET_ID}: a pick replaced it")

    def test_the_source_folder_holds_exactly_the_picks_hidden_from_godot_and_documented(self) -> None:
        folder = source_sounds.PICKS_DIR
        self.assertEqual({p.stem for p in folder.glob("*.wav")}, set(sfx_picks.SOUNDS))
        self.assertTrue((folder / ".gdignore").exists())
        readme = (folder / "README.md").read_text(encoding="utf-8")
        for name in sfx_picks.SOUNDS:
            self.assertIn(f"| `{name}` |", readme, name)
            with wave.open(str(folder / f"{name}.wav"), "rb") as f:
                self.assertEqual((f.getnchannels(), f.getsampwidth(), f.getframerate()), (1, 2, SR), name)

    def test_each_is_its_source_file_with_a_gain_at_the_reference_loudness(self) -> None:
        for name, built in self.wav.items():
            source = source_sounds.load(name, source_sounds.PICKS_DIR)
            self.assertEqual(len(built), len(source), name)
            gain = float(np.dot(built, source) / np.dot(source, source))
            self.assertLess(float(np.max(np.abs(built - gain * source))), 2.0 / audio.INT16_MAX, f"{name}: only the level changed")
            level = loudness.loudness_lufs(built, name in sfx_picks.LOOPS)
            self.assertAlmostEqual(level, loudness.TARGET_LUFS, delta=loudness.TOLERANCE_LU, msg=name)
            self.assertLessEqual(audio.peak_dbfs(built), loudness.PEAK_CEILING_DBFS + 0.01, name)

    def test_one_shots_end_at_silence(self) -> None:
        for name in sfx_picks.ONE_SHOTS:
            self.assertLess(abs(float(self.wav[name][-1])), 0.02, name)
            self.assertNotIn("loop_begin", self.manifest["sounds"][name])

    def test_the_loops_have_no_click_and_no_dip_at_the_seam(self) -> None:
        frame = SR // 10
        for name in sfx_picks.LOOPS:
            samples, entry = self.wav[name], self.manifest["sounds"][name]
            self.assertEqual((entry["loop_begin"], entry["loop_end"]), (0, len(samples)), name)
            self.assertLessEqual(abs(float(samples[0] - samples[-1])), float(np.max(np.abs(np.diff(samples)))), name)
            around = np.concatenate([samples[-5 * frame :], samples[: 5 * frame]]).reshape(-1, frame)
            whole = samples[: len(samples) // frame * frame].reshape(-1, frame)
            seam, usual = np.sqrt(np.mean(around**2, axis=1)), np.sqrt(np.mean(whole**2, axis=1))
            self.assertGreater(float(seam.min()), 0.7 * float(usual.min()), f"{name}: as loud across the seam")


if __name__ == "__main__":
    unittest.main()
