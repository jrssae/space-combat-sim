"""One hull's build using another's maps (``core/shared_maps.py``)."""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path
from unittest import mock

from tools.procgen.core.context import AssetOutputs
from tools.procgen.core.shared_maps import shared_names, use_maps_of


class SharedMapsTests(unittest.TestCase):
    def test_only_the_named_parts_maps_are_the_owners(self) -> None:
        name = shared_names("inn", "barn", ("roof",))
        self.assertEqual(name("inn_roof_albedo.png"), "../barn/barn_roof_albedo.png")
        for own in ("inn_roof.glb", "inn_albedo.png", "inn_door_albedo.png", "roof"):
            self.assertEqual(name(own), own)

    def test_the_build_drops_its_copies_and_its_manifest_names_the_owners(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp) / "inn"
            folder.mkdir()
            files = [folder / f for f in ("inn_roof_albedo.png", "inn_roof_albedo.png.import", "inn_albedo.png")]
            for file in files:
                file.write_bytes(b"x")
            manifest = {"mesh": {"surfaces": [{"albedo": "inn_albedo.png"}, {"albedo": "inn_roof_albedo.png"}]}}
            with mock.patch("tools.procgen.core.shared_maps.write_manifest") as written:
                made = use_maps_of(AssetOutputs(asset_id="inn", out_dir=folder, files=tuple(files), manifest=manifest), "barn", ("roof",))
            written.assert_called_once_with(folder, made.manifest)
            self.assertEqual([f.name for f in made.files], ["inn_albedo.png"])
            self.assertFalse(files[0].exists() or files[1].exists())
            self.assertEqual([s["albedo"] for s in made.manifest["mesh"]["surfaces"]], ["inn_albedo.png", "../barn/barn_roof_albedo.png"])


if __name__ == "__main__":
    unittest.main()
