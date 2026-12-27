"""``core/textured_mesh.py`` (M4-T30a): the textured ``.glb`` contract, its four maps, the manifest section and the Starfury's own."""

from __future__ import annotations

import dataclasses
import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import starfury_aurora as starfury
from tools.procgen.core import geometry as g
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.color import linear_to_srgb
from tools.procgen.core.context import BuildContext
from tools.procgen.core.glb import read_glb
from tools.procgen.core.image import read_png
from tools.procgen.core.obj import read_obj
from tools.procgen.core.sections import cuts_from_planes
from tools.procgen.core import textured_mesh
from tools.procgen.core.textured_mesh import TexturedPart, phase_of, phase_steps, write_textured_mesh
from tools.procgen.core.uv_atlas import uv_area
from tools.procgen.styles.earthforce import EARTHFORCE
from tools.procgen.styles.raider import RAIDER
from tools.procgen.tests.build_cache import shared_build

GREY = EARTHFORCE.material("hull")
GLASS = EARTHFORCE.material("canopy_glass")


class SeamlessLodsSidecarTests(unittest.TestCase):
    def test_the_sidecar_names_the_post_import_script(self) -> None:
        sidecar = textured_mesh.seamless_lods_sidecar()
        self.assertIn('importer="scene"', sidecar)
        self.assertIn('import_script/path="res://tools/import/seamless_lods.gd"', sidecar)
        self.assertTrue((Path(__file__).resolve().parents[3] / "tools" / "import" / "seamless_lods.gd").is_file())


class StreamedSidecarTests(unittest.TestCase):
    # Every option of Godot 4.8-stable's streamed importer (editor/import/resource_importer_streamed_texture.cpp), none of the
    # plain texture importer's: an option the importer does not know is dropped, so a stale key would hide a missing one.
    OPTIONS = {"compress/high_quality", "compress/hdr_compression", "compress/normal_map", "compress/channel_pack",
               "roughness/mode", "roughness/src_normal", "streaming/min_lod_override", "streaming/max_lod_override"}

    def test_a_map_that_is_not_streamed_is_whole_and_packed_alike(self) -> None:
        for kind in ("albedo", "normal", "orm", "emissive"):
            streamed, whole = (textured_mesh.import_sidecar(kind, True, s).splitlines() for s in (True, False))
            self.assertIn('importer="texture"', whole)
            self.assertIn("compress/mode=2", whole, "VRAM compressed")
            self.assertIn("mipmaps/generate=true", whole)
            for option in ("compress/high_quality", "compress/normal_map", "compress/channel_pack"):
                self.assertEqual(*([line for line in lines if line.startswith(option + "=")] for lines in (streamed, whole)))

    def test_every_map_kind_writes_every_streamed_option(self) -> None:
        for kind in ("albedo", "emissive", "normal", "orm", "band"):
            for high_quality in (False, True):
                text = textured_mesh.import_sidecar(kind, high_quality)
                head, params = text.split("[params]")
                self.assertIn('importer="streamed_texture_2d"', head)
                self.assertIn('type="StreamedTexture2D"', head)
                keys = {line.split("=", 1)[0] for line in params.splitlines() if "=" in line}
                self.assertEqual(keys, self.OPTIONS, kind)
                self.assertIn(f"compress/high_quality={'true' if high_quality else 'false'}", params)


class PhaseTests(unittest.TestCase):
    """Each part's panel phase: pinned, since a change moves every panel line on every hull."""

    def test_pinned_steps(self) -> None:
        self.assertEqual(phase_steps("fuselage", True), (59, 65, 68))
        self.assertEqual(phase_steps("wing_l", False), (32, 78, 4))
        self.assertEqual(phase_steps("hump", False), (31, 21, 16))
        self.assertEqual(phase_steps("cruiser", False), (5, 91, 37))
        self.assertEqual(phase_steps("drum", False), (45, 43, 42))

    def test_the_starfury_shares_a_phase_per_part_kind(self) -> None:
        self.assertEqual(phase_steps("pod_ur", True), (73, 87, 94))
        self.assertEqual(phase_steps("pod_ur", True), phase_steps("pod_ll", True))
        self.assertNotEqual(phase_steps("pod_ur", False), phase_steps("pod_ll", False))

    def test_steps_stay_in_range(self) -> None:
        for name in ("fuselage", "pod_ur", "strut_lr", "cockpit", "wing_l", "hump", "nacelle_r", "frame", "carrier"):
            for base_only in (True, False):
                self.assertTrue(all(0 <= s < 97 for s in phase_steps(name, base_only)), name)

    def test_phase_in_metres(self) -> None:
        np.testing.assert_allclose(phase_of((59, 65, 68), EARTHFORCE), (59 / 97 * 0.6, 65 / 97 * 0.6, 68 / 97 * 0.6))
        np.testing.assert_allclose(phase_of((0, 48, 96), RAIDER), (0.0, 48 / 97 * 0.5, 96 / 97 * 0.5))


class WriterTests(unittest.TestCase):
    def test_the_contract_files_and_section(self) -> None:
        hull = g.box((2.0, 1.0, 3.0), GREY)
        pane = g.box((0.5, 0.3, 0.05), GLASS, center=(0.0, 0.6, -1.0))
        parts = [TexturedPart(hull, (0, 0, 0), name="hull"), TexturedPart(pane, (1, 1, 1), name="pane")]
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            paths, section = write_textured_mesh(out, "thing", parts, EARTHFORCE, atlas_px=256, texel_m=0.02, seed=3, occlusion=False)
            names = sorted(p.name for p in paths)
            self.assertEqual(names, sorted(["thing.glb", "thing_albedo.png", "thing_albedo.png.import", "thing_normal.png",
                                            "thing_normal.png.import", "thing_orm.png", "thing_orm.png.import", "thing_emissive.png",
                                            "thing_emissive.png.import"]))
            mesh = read_glb(out / "thing.glb")
            self.assertEqual([p.material for p in mesh.primitives], ["hull", "glass"])
            self.assertFalse(mesh.primitives[0].blend)
            self.assertTrue(mesh.primitives[1].blend)
            for p in mesh.primitives:
                self.assertTrue(np.all(p.uv >= 0.0) and np.all(p.uv <= 1.0))
                self.assertEqual(p.indices.dtype, np.uint32)
                tri_uv = p.uv[p.indices.reshape(-1, 3)]
                self.assertTrue(np.all(np.abs(uv_area(tri_uv)) > 1e-12))
            self.assertEqual(sum(len(p.indices) for p in mesh.primitives) // 3, hull.face_count + pane.face_count)
            for key in ("albedo", "normal", "orm", "emissive"):
                image = read_png(out / f"thing_{key}.png")
                px = 512 if key == "normal" else 256  # M4-T30b: the normal map at twice the atlas
                self.assertEqual(image.shape, (px, px, 3), key)
                sidecar = (out / f"thing_{key}.png.import").read_text()
                # Godot 4.8's streamed importer: always VRAM compressed with mipmaps.
                self.assertIn('importer="streamed_texture_2d"', sidecar)
                self.assertIn('type="StreamedTexture2D"', sidecar)
            self.assertIn("compress/normal_map=1", (out / "thing_normal.png.import").read_text())
            self.assertIn("compress/normal_map=2", (out / "thing_albedo.png.import").read_text())
            self.assertIn("compress/channel_pack=1", (out / "thing_orm.png.import").read_text())
            self.assertIn("compress/channel_pack=0", (out / "thing_albedo.png.import").read_text())
            self.assertEqual(section["file"], "thing.glb")
            self.assertEqual(section["triangles"], hull.face_count + pane.face_count)
            self.assertEqual(section["atlas_px"], 256)
            self.assertGreaterEqual(section["texel_m"], 0.02)
            self.assertEqual(len(section["mean_albedo"]), 3)
            self.assertEqual([s["name"] for s in section["surfaces"]], ["hull", "glass"])
            self.assertEqual(section["surfaces"][1]["blend"], True)
            self.assertAlmostEqual(section["surfaces"][1]["transmittance"], GLASS.transmittance)
            self.assertEqual(section["surfaces"][0]["albedo"], "thing_albedo.png")
            self.assertEqual(section["lods"], [])
            np.testing.assert_allclose(section["aabb_min"], [-1.0, -0.5, -1.5], atol=1e-4)
            np.testing.assert_allclose(section["aabb_max"], [1.0, 0.75, 1.5], atol=1e-4)
            # The section validates inside a manifest, and a broken one does not.
            manifest = manifest_io.build_manifest("thing", 1, 3, [0, 0, 0], [1, 1, 1],
                                                  [0, 0, 0], extra={"mesh": section})
            manifest_io.validate_manifest(manifest)
            broken = dict(manifest, mesh=dict(section, surfaces=[]))
            with self.assertRaises(ValueError):
                manifest_io.validate_manifest(broken)
            broken = dict(manifest, mesh=dict(section, texel_m=0.0))
            with self.assertRaises(ValueError):
                manifest_io.validate_manifest(broken)

    def test_a_whole_hulls_interior_faces_go_to_a_glb_of_their_own(self) -> None:
        """M10-T72: with no sections, the faces flagged inside (a bay's hall) leave the hull's glb for ``<id>_interior.glb``, on
        the hull's opaque material; glass stays with the hull."""
        hull = g.box((2.0, 1.0, 3.0), GREY)
        hall = g.box((1.0, 0.5, 1.0), GREY, center=(0.0, 0.0, 5.0))
        pane = g.box((0.5, 0.3, 0.05), GLASS, center=(0.0, 0.0, 5.0))
        parts = [TexturedPart(hull, (0, 0, 0), name="hull"), TexturedPart(hall, (1, 1, 1), name="hall"), TexturedPart(pane, (2, 2, 2), name="pane")]
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            paths, section = write_textured_mesh(out, "thing", parts, EARTHFORCE, atlas_px=256, texel_m=0.02, seed=3, occlusion=False,
                                                 interior=lambda p, _n: p[:, 2] > 4.0)
            self.assertIn(out / "thing_interior.glb", paths)
            self.assertEqual(section["interior_file"], "thing_interior.glb")
            self.assertEqual(section["interior_triangles"], hall.face_count)
            self.assertEqual(section["triangles"], hull.face_count + hall.face_count + pane.face_count, "the hull's count is all of it")
            inner = read_glb(out / "thing_interior.glb")
            self.assertEqual([p.material for p in inner.primitives], ["hull"])
            self.assertEqual(len(inner.primitives[0].indices) // 3, hall.face_count)
            self.assertTrue(np.all(inner.primitives[0].positions[:, 2] > 4.0))
            whole = read_glb(out / "thing.glb")
            self.assertEqual(len(whole.primitives[0].indices) // 3, hull.face_count, "the halls left the hull")
            self.assertEqual(len(whole.primitives[1].indices) // 3, pane.face_count, "glass stays")
            _, none = write_textured_mesh(out, "bare", parts, EARTHFORCE, atlas_px=256, texel_m=0.02, seed=3, occlusion=False,
                                          interior=lambda p, _n: p[:, 2] > 100.0)
            self.assertNotIn("interior_file", none, "nothing inside, nothing written")

    def test_running_lamps_go_to_a_surface_of_their_own(self) -> None:
        """M10-T97: faces of a ``lamp`` material leave the hull's opaque surface for a ``lamps`` one on the same maps and glow
        strength, so the game can put them out; a hull with no lamps keeps its two surfaces."""
        lamp = g.Material("red_lamp", (0.8, 0.1, 0.05), emissive=(1.0, 0.1, 0.05), emissive_strength=8.0, lamp=True)
        hull = g.box((2.0, 1.0, 3.0), GREY)
        lens = g.box((0.2, 0.1, 0.2), lamp, center=(0.0, 0.6, 0.0))
        pane = g.box((0.5, 0.3, 0.05), GLASS, center=(0.0, 0.0, 1.6))
        parts = [TexturedPart(hull, (0, 0, 0), name="hull"), TexturedPart(lens, (1, 1, 1), name="lens"), TexturedPart(pane, (2, 2, 2), name="pane")]
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            _, section = write_textured_mesh(out, "thing", parts, EARTHFORCE, atlas_px=256, texel_m=0.02, seed=3, occlusion=False)
            whole = read_glb(out / "thing.glb")
            self.assertEqual([p.material for p in whole.primitives], ["hull", "glass", "lamps"])
            self.assertEqual(len(whole.primitives[0].indices) // 3, hull.face_count, "the lamps left the hull")
            self.assertEqual(len(whole.primitives[2].indices) // 3, lens.face_count)
            by_name = {s["name"]: s for s in section["surfaces"]}
            self.assertEqual(set(by_name), {"hull", "glass", "lamps"})
            self.assertFalse(by_name["lamps"]["blend"])
            self.assertEqual(by_name["lamps"]["emissive"], by_name["hull"]["emissive"], "one glow map")
            self.assertEqual(by_name["lamps"]["emissive_strength"], by_name["hull"]["emissive_strength"], "at the hull's strength")
            _, plain = write_textured_mesh(out, "plain", [parts[0], parts[2]], EARTHFORCE, atlas_px=256, texel_m=0.02, seed=3, occlusion=False)
            self.assertEqual([s["name"] for s in plain["surfaces"]], ["hull", "glass"])

    def test_a_shut_door_goes_to_a_surface_of_its_own_whose_points_stay_as_written(self) -> None:
        """Skin over a bay's mouth, so the game can leave it out; packed as it is imported, it would come away from the hull beside it."""
        door = g.box((0.5, 0.5, 0.1), dataclasses.replace(GREY, name="door", door=True), center=(0.0, 0.0, 1.55))
        parts = [TexturedPart(g.box((2.0, 1.0, 3.0), GREY), (0, 0, 0), name="hull"), TexturedPart(door, (1, 1, 1), name="door")]
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            files, section = write_textured_mesh(out, "thing", parts, EARTHFORCE, atlas_px=256, texel_m=0.02, seed=3, occlusion=False)
            by_name = {p.material: p for p in read_glb(out / "thing.glb").primitives}
            self.assertEqual(len(by_name["door"].indices) // 3, door.face_count)
            self.assertIn("door", {s["name"] for s in section["surfaces"]})
            sidecar = out / "thing.glb.import"
            self.assertIn(sidecar, files)
            self.assertIn("meshes/force_disable_compression=true", sidecar.read_text(encoding="utf-8"))
            files, _ = write_textured_mesh(out, "plain", parts[:1], EARTHFORCE, atlas_px=256, texel_m=0.02, seed=3, occlusion=False)
            self.assertFalse((out / "plain.glb.import").exists(), "every other hull is imported as before")

    def test_a_drives_light_goes_to_a_surface_of_its_own_whole_and_in_its_section(self) -> None:
        """The faces a gravity drive's light is painted on, so the game can dim them with the thrust: on the hull's own maps, so what is
        painted stays as it was, in the whole mesh and in the one section that has them."""
        drive = dataclasses.replace(GREY, name="drive_light", emissive=(0.3, 0.4, 1.0), emissive_strength=2.0, drive=True)
        hull = g.box((2.0, 1.0, 8.0), GREY)
        parts = [TexturedPart(hull, (0, 0, 0), name="hull"), TexturedPart(g.box((0.5, 0.5, 0.1), drive, center=(0.0, 0.0, 4.05)), (1, 1, 1), name="drive")]
        same = [parts[0], TexturedPart(g.box((0.5, 0.5, 0.1), dataclasses.replace(drive, drive=False), center=(0.0, 0.0, 4.05)), (1, 1, 1), name="drive")]
        cuts = cuts_from_planes(("bow", "stern"), (0.0,))
        with tempfile.TemporaryDirectory() as tmp:
            out, before = Path(tmp) / "now", Path(tmp) / "before"
            sections = []
            for folder, made in ((out, parts), (before, same)):
                folder.mkdir()
                files, section = write_textured_mesh(folder, "thing", made, EARTHFORCE, atlas_px=256, texel_m=0.02, seed=3, occlusion=False, sections=cuts)
                sections.append((files, section))
            files, section = sections[0]
            whole = {p.material: len(p.indices) // 3 for p in read_glb(out / "thing.glb").primitives}
            self.assertEqual((whole["hull"], whole["drive"]), (hull.face_count, 12))
            entry = {s["name"]: s for s in section["surfaces"]}
            self.assertEqual({k: entry["drive"][k] for k in ("albedo", "emissive", "emissive_strength", "blend")},
                             {k: entry["hull"][k] for k in ("albedo", "emissive", "emissive_strength", "blend")}, "the hull's maps, at its strength")
            by_section = {s["name"]: [p.material for p in read_glb(out / s["file"]).primitives if len(p.indices)] for s in section["sections"]}
            self.assertNotIn("drive", by_section["bow"])
            self.assertIn("drive", by_section["stern"])
            stern = next(s["file"] for s in section["sections"] if s["name"] == "stern")
            for name in ("thing.glb", stern):
                self.assertIn(out / f"{name}.import", files, "its points stay on the hull's")
            for path in sorted(before.glob("*.png")):
                self.assertEqual(path.read_bytes(), (out / path.name).read_bytes(), f"{path.name}: the paint is as it was")
            self.assertNotIn("drive", {s["name"] for s in sections[1][1]["surfaces"]}, "no flag, no surface")
            self.assertFalse(list(before.glob("*.glb.import")))

    def test_fine_lines_are_flagged_in_the_vertex_color(self) -> None:
        """Faces in a paint the style names as fine lines have an alpha of 0 in COLOR_0, in the whole mesh and across a cut into sections;
        a hull that names none writes no color."""
        line = g.Material("line", (0.01, 0.01, 0.01))
        hull, strip = g.box((2.0, 1.0, 3.0), GREY), g.box((0.05, 0.05, 2.0), line, center=(0.0, 0.5, 0.0))
        parts = [TexturedPart(hull, (0, 0, 0), name="hull"), TexturedPart(strip, (1, 1, 1), name="strip")]
        style = dataclasses.replace(EARTHFORCE, extra={**EARTHFORCE.extra, "fine_line_materials": ("line",), "fine_line_axis": 1})
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            _, section = write_textured_mesh(out, "lined", parts, style, atlas_px=256, texel_m=0.02, seed=3, occlusion=False, sections=cuts_from_planes(("a", "b"), (0.2,)))
            for file, z in (("lined.glb", 0.0), *((s["file"], s["origin"][2]) for s in section["sections"])):
                p = read_glb(out / file).primitives[0]
                thin = p.colors[:, 3] < 0.5
                self.assertTrue(thin.any() and (~thin).any(), file)
                self.assertTrue((p.colors[~thin] == 1.0).all())
                way, off = 2.0 * p.colors[thin][:, :3] - 1.0, p.positions[thin] + (0.0, 0.0, z) - (0.0, 0.5, 0.0)
                self.assertTrue(np.allclose(way, off / 0.025 * (0.0, 1.0, 0.0), atol=0.02), "out of the strip, along the axis named")
                self.assertFalse((np.abs(off[:, :2]) > 0.03).any(), "and no skirt of its own behind the cut")
                self.assertEqual(len(set(map(bool, thin[p.indices.reshape(-1, 3)].sum(axis=1) % 3))), 1, "whole faces")
            write_textured_mesh(out, "bare", parts, EARTHFORCE, atlas_px=256, texel_m=0.02, seed=3, occlusion=False)
            self.assertIsNone(read_glb(out / "bare.glb").primitives[0].colors)

    def test_what_no_chart_covers_has_the_color_of_the_charts_beside_it(self) -> None:
        dark = g.box((2.0, 0.1, 0.1), g.Material("dark", (0.01, 0.01, 0.01)))
        light = g.box((2.0, 2.0, 2.0), g.Material("light", (0.8, 0.8, 0.8))).translated((0.0, 5.0, 0.0))
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            _, section = write_textured_mesh(out, "bars", [TexturedPart(dark, (1, 1, 1), name="bar"), TexturedPart(light, (1, 1, 1), name="block")],
                                             EARTHFORCE, atlas_px=256, texel_m=0.02, seed=5, occlusion=False)
            albedo = read_png(out / "bars_albedo.png")[..., :3]
            self.assertGreater(len(np.unique(albedo.reshape(-1, 3), axis=0)), 2)
            mean = np.rint(255.0 * linear_to_srgb(np.asarray(section["mean_albedo"])))
            self.assertLess(float((np.abs(albedo - mean) <= 1.0).all(axis=-1).mean()), 0.05, "the hull's mean fills nothing")

    def test_one_seed_gives_identical_bytes(self) -> None:
        hull = g.lathe([(0.0, 0.0), (0.5, 0.4), (1.5, 0.4), (2.0, 0.0)], 16, GREY)
        parts = [TexturedPart(hull, (2, 3, 4), name="pod")]
        with tempfile.TemporaryDirectory() as tmp:
            out_a, out_b = Path(tmp) / "a", Path(tmp) / "b"
            out_a.mkdir()
            out_b.mkdir()
            paths_a, _ = write_textured_mesh(out_a, "pod", parts, EARTHFORCE, atlas_px=128, texel_m=0.02, seed=5, occlusion=True)
            paths_b, _ = write_textured_mesh(out_b, "pod", parts, EARTHFORCE, atlas_px=128, texel_m=0.02, seed=5, occlusion=True)
            for a, b in zip(sorted(paths_a), sorted(paths_b), strict=True):
                self.assertEqual(a.read_bytes(), b.read_bytes(), a.name)


class StarfuryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        shared = shared_build("starfury_aurora", starfury.build)
        cls.out, cls.seconds = shared.out_dir, shared.seconds
        cls.manifest = manifest_io.read_manifest(cls.out)

    def test_the_textured_mesh_is_the_objs_triangles_and_box(self) -> None:
        section = self.manifest["mesh"]
        self.assertEqual(self.manifest["files"]["mesh"], "starfury_aurora.glb")
        self.assertEqual(section["triangles"], len(read_obj(self.out / starfury.OBJ_NAME).faces) + section["backs"], "and the backs")
        np.testing.assert_allclose(section["aabb_min"], self.manifest["aabb_min"], atol=1e-4)
        np.testing.assert_allclose(section["aabb_max"], self.manifest["aabb_max"], atol=1e-4)
        mesh = read_glb(self.out / section["file"])
        self.assertEqual([p.material for p in mesh.primitives], ["hull", "glass"])
        self.assertEqual(sum(len(p.indices) for p in mesh.primitives) // 3, section["triangles"])
        for p in mesh.primitives:
            self.assertTrue(np.all(p.uv >= 0.0) and np.all(p.uv <= 1.0))

    def test_the_maps_are_the_atlas_size_and_the_section_knows_them(self) -> None:
        section = self.manifest["mesh"]
        self.assertEqual(section["atlas_px"], starfury.ATLAS_PX)
        for surface in section["surfaces"]:
            for key in ("albedo", "normal", "orm", "emissive"):
                image = read_png(self.out / surface[key])
                channels = 4 if key == "albedo" else 3  # the albedo's alpha is where a livery may paint (M4-T30b)
                px = 2 * section["atlas_px"] if key == "normal" else section["atlas_px"]  # Q34: the fine detail at 4 096
                self.assertEqual(image.shape, (px, px, channels), key)
                self.assertEqual(section["map_px"][key], px, key)
        self.assertLess(section["texel_m"], 0.02, "about a centimetre a texel")
        emissive = read_png(self.out / section["surfaces"][0]["emissive"])
        self.assertGreater(int((emissive.max(axis=2) > 128).sum()), 500, "the nozzle throats glow")
        print(f"\n[textured_mesh] starfury_aurora built in {self.seconds:.1f} s, texel {section['texel_m'] * 100:.2f} cm, "
              f"fill {section['atlas_fill']:.2f}")

    def test_the_plain_starfury_is_all_grey(self) -> None:
        # Q41: without a livery the hull is grey, no hazard yellow anywhere; colour comes only from the livery layer.
        section = self.manifest["mesh"]
        albedo = read_png(self.out / section["surfaces"][0]["albedo"])[..., :3].astype(float) / 255.0
        emissive = read_png(self.out / section["surfaces"][0]["emissive"]).max(axis=2)
        hull = emissive == 0  # the throats and the glass glow; everything else is paint, metal or primer
        top, low = albedo.max(axis=2), albedo.min(axis=2)
        saturation = np.where(top > 0.04, (top - low) / np.maximum(top, 1e-6), 0.0)[hull]
        self.assertLess(float(np.percentile(saturation, 99.9)), 0.3, "no saturated texels on the hull")
        yellow = (albedo[..., 0] > 0.45) & (albedo[..., 1] > 0.35) & (albedo[..., 2] < 0.2) & hull
        self.assertEqual(int(yellow.sum()), 0, "no hazard yellow")

    def test_the_import_sidecars_sit_beside_the_maps(self) -> None:
        for name in ("albedo", "normal", "orm", "emissive"):
            self.assertTrue((self.out / f"starfury_aurora_{name}.png.import").is_file(), name)
        with (self.out / "hardpoints.json").open() as f:
            json.load(f)


class LiveryOutputTests(unittest.TestCase):
    """M4-T30b: with paintable materials the glb carries each vertex's zone, the albedo's alpha the paintable texels, and the digit
    atlas and the ``livery`` section are written; the section validates."""

    def test_zones_paint_alpha_digits_and_section(self) -> None:
        hull = g.box((2.0, 1.0, 3.0), GREY)
        dark = g.box((0.4, 0.4, 0.4), EARTHFORCE.material("hull_dark"), center=(0.0, 0.0, 2.0))
        pane = g.box((0.5, 0.3, 0.05), GLASS, center=(0.0, 0.6, -1.0))
        parts = [TexturedPart(hull, (0, 0, 0), name="fuselage", zone=1), TexturedPart(dark, (0, 0, 0), name="block", zone=0),
                 TexturedPart(pane, (1, 1, 1), name="pane", zone=1)]
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            paths, section = write_textured_mesh(out, "thing", parts, EARTHFORCE, atlas_px=256, texel_m=0.02, seed=3, occlusion=False,
                                                 paintable=("ef_hull",))
            names = {p.name for p in paths}
            self.assertIn("thing_digits.png", names)
            self.assertIn("thing_digits.png.import", names)
            self.assertIn("compress/mode=0", (out / "thing_digits.png.import").read_text(), "lossless: a distance field")
            mesh = read_glb(out / "thing.glb")
            hull_prim = mesh.primitives[0]
            self.assertIsNotNone(hull_prim.colors)
            zones = np.rint(hull_prim.colors[:, 0] * 255.0).astype(int)
            near_block = np.linalg.norm(hull_prim.positions - np.array([0.0, 0.0, 2.0]), axis=1) < 0.35
            self.assertTrue(np.all(zones[near_block] == 0))
            self.assertTrue(np.all(zones[~near_block] == 1))
            albedo = read_png(out / "thing_albedo.png")
            self.assertEqual(albedo.shape, (256, 256, 4))
            alpha = albedo[..., 3]
            self.assertGreater(int((alpha > 200).sum()), 1000, "the grey hull may be painted")
            # The dark block's texels may not: its UVs' centre texel has no paint.
            block_faces = np.flatnonzero(near_block[hull_prim.indices.reshape(-1, 3)].all(axis=1))
            uv = hull_prim.uv[hull_prim.indices.reshape(-1, 3)[block_faces]].mean(axis=1)
            px = np.clip((uv * 256).astype(int), 0, 255)
            self.assertTrue(np.all(alpha[px[:, 1], px[:, 0]] < 30))
            self.assertIn("livery", section)
            self.assertEqual(section["livery"]["digits"]["file"], "thing_digits.png")
            self.assertEqual(len(section["livery"]["hull_paint"]), 3)
            manifest = manifest_io.build_manifest("thing", 1, 3, [0, 0, 0], [1, 1, 1],
                                                  [0, 0, 0], extra={"mesh": section})
            manifest_io.validate_manifest(manifest)
            broken = dict(manifest, mesh=dict(section, livery=dict(section["livery"], digits={})))
            with self.assertRaises(ValueError):
                manifest_io.validate_manifest(broken)
            broken = dict(manifest, mesh=dict(section, livery=dict(section["livery"], patterns={"plain": [{"zones": [1]}]})))
            with self.assertRaises(ValueError):
                manifest_io.validate_manifest(broken)


class StarfuryAtlasTests(unittest.TestCase):
    """The T30a review's checks on the real Starfury atlas (Q34): no two charts share a texel, and the texel density is even
    across the parts and inside each part (the unwrapped curved parts stretch less)."""

    @classmethod
    def setUpClass(cls) -> None:
        from tools.procgen.core.raster import rasterize, sharp_edges
        from tools.procgen.core.textured_mesh import pack_parts

        parts = starfury.textured_parts(starfury.DEFAULT_SPEC, BuildContext(Path(tempfile.gettempdir())))
        cls.packed = pack_parts(parts, starfury.ATLAS_PX, starfury.TEXEL_M, fill_rows=True)
        mesh = cls.packed.mesh
        cls.buffers = rasterize(starfury.ATLAS_PX, cls.packed.face_uv01, mesh.vertices[mesh.faces], mesh.vertex_normals()[mesh.faces],
                                cls.packed.face_part, mesh.face_material, cls.packed.face_chart, sharp_edges(mesh))
        cls.parts = parts

    def test_no_two_charts_overlap(self) -> None:
        self.assertEqual(int(self.buffers.overlaps), 0)

    def test_texel_density_is_even_across_and_inside_the_parts(self) -> None:
        mesh = self.packed.mesh
        uv = self.packed.face_uv01 * starfury.ATLAS_PX
        px_area = np.abs(uv_area(uv))
        m_area = mesh.face_areas()
        big = m_area > 1e-4
        per_face = np.sqrt(px_area[big] / m_area[big])
        part_of = self.packed.face_part[big]
        overall = []
        for k in np.unique(part_of):
            d = per_face[part_of == k]
            overall.append(float(np.sqrt((px_area[big][part_of == k]).sum() / (m_area[big][part_of == k]).sum())))
            p5, p95 = np.percentile(d, [5, 95])
            self.assertLess(p95 / p5, 1.25, f"{self.parts[k].name}: {p5:.1f} to {p95:.1f} texels a metre")
        self.assertLess(max(overall) / min(overall), 1.15, overall)


class CoarseTrackingTests(unittest.TestCase):
    """The review's Minor 6: ``coarse_placed`` follows the target above the floor, and gives the floor below it."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.ctx = BuildContext(Path(tempfile.gettempdir()))
        cls.offset = np.zeros(3)

    def _count(self, target: int) -> int:
        placed = starfury.coarse_placed(starfury.DEFAULT_SPEC, EARTHFORCE, self.ctx, target, self.offset)
        return sum(p.part.mesh.face_count for p in placed if p.hull)

    def test_it_tracks_the_target_above_the_floor(self) -> None:
        low, high = self._count(21000), self._count(28000)
        self.assertLess(abs(low - 21000) / 21000.0, 0.06, low)
        self.assertLess(abs(high - 28000) / 28000.0, 0.06, high)
        self.assertGreater(high - low, 5000, "a higher target gives more triangles")

    def test_below_the_floor_it_gives_the_floor(self) -> None:
        floor = self._count(5000)
        self.assertGreater(floor, 15000)
        self.assertLess(floor, 21000)
        self.assertEqual(self._count(1000), floor)


class RenderTrianglesTests(unittest.TestCase):
    """Q34: ``render_triangles`` builds a coarser render mesh with the fine mesh's normals in its normal map."""

    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.out = Path(cls._tmp.name)
        starfury.build(BuildContext(cls.out, seed=42, options={"occlusion": False, "render_triangles": 20000}))
        cls.manifest = manifest_io.read_manifest(cls.out)

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_the_coarse_build_has_about_the_asked_triangles(self) -> None:
        section = self.manifest["mesh"]
        # 20 000: the round parts' segments scale down; the strut plates and fittings floor the Starfury at about 18 000.
        self.assertLess(abs(section["triangles"] - 20000) / 20000.0, 0.15, section["triangles"])
        self.assertEqual(section["render_triangles"], 20000)
        self.assertEqual(section["fine_triangles"], len(read_obj(self.out / starfury.OBJ_NAME).faces))
        mesh = read_glb(self.out / section["file"])
        self.assertEqual(sum(len(p.indices) for p in mesh.primitives) // 3, section["triangles"])
        manifest_io.validate_manifest(self.manifest)


if __name__ == "__main__":
    unittest.main()
