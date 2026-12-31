"""``starfury_aurora``: files, frames, symmetry, the cockpit view and interior, OBJ validity, the texture sets and the finish, and
determinism. The hardpoints, the break-up chunks and the running lights are in ``test_starfury_hardpoints``."""

from __future__ import annotations

import hashlib
import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import starfury_aurora as ship
from tools.procgen.assets import starfury_aurora_spec as spec
from tools.procgen.core.context import BuildContext
from tools.procgen.core.image import read_png
from tools.procgen.core.obj import read_obj
from tools.procgen.parts import cockpit
from tools.procgen.core import livery
from tools.procgen.core.textures import metal_finish
from tools.procgen.styles.earthforce import EARTHFORCE, EARTHFORCE_FIGHTER, FIGHTER_FINISH
from tools.procgen.tests import starfury_fixture as fx
from tools.procgen.tests.starfury_fixture import CHUNK_NAMES, POD_NAMES, SPEC
from tools.procgen.tests.test_cockpit import first_hit, sphere

# Cockpit view (camera FOV 75 deg vertical, 16:9, M3-T29): the opening the hull's opaque surface and the cockpit mesh stay out
# of is the V, narrow at the octagon and wide above. What it records, half widths off the nose at the octagon's top edge, the horizon and
# the top bar; the elevations of that edge and the bar; and the box around the crosshair that must stay clear, 1080p pixels.
V_HALF_DEG = {"octagon": 11.2, "horizon": 15.9, "bar": 29.3}
V_ELEVATION_DEG = (-13.3, 36.7)
CROSSHAIR_CLEAR_PX = 60.0
COCKPIT = ship.STARFURY_COCKPIT
# The hull's own window, for the hull seen from outside: below this elevation the chin hides the guns.
CHIN_ELEVATION_DEG = -12.0


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def in_the_v(rel_screen: np.ndarray, margin_px: np.ndarray | float = 0.0) -> np.ndarray:
    """Which 1080p screen points (centred, Y up) lie inside the V, within ``margin_px`` of it counting as inside."""
    x, y = rel_screen[:, 0], rel_screen[:, 1]
    half = COCKPIT.opening_px_at_horizon + COCKPIT.opening_px_per_y * y
    return (np.abs(x) - margin_px < half) & (y + margin_px > COCKPIT.opening_floor_y_px) & (y - margin_px < COCKPIT.bar_y_px)


def eye_angles(
    points: np.ndarray, eye: np.ndarray
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Distance ahead (-Z), azimuth and elevation in degrees of points seen from ``eye`` looking -Z."""
    rel = np.asarray(points, dtype=float) - eye
    ahead = -rel[:, 2]
    return (
        ahead,
        np.degrees(np.arctan2(rel[:, 0], ahead)),
        np.degrees(np.arctan2(rel[:, 1], ahead)),
    )


class StarfuryAuroraTests(fx.StarfuryBuildCase):
    """The default asset, built twice with the same seed, and its surface samples (the hull's measure)."""

    @classmethod
    def setUpClass(cls) -> None:
        super().setUpClass()
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir_b = Path(cls._tmp.name) / "b"
        cls.out_b = ship.build(BuildContext(cls.dir_b, seed=42))

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()
        super().tearDownClass()

    # --- files and manifest -----------------------------------------------------------------
    def test_all_ship_files_are_written_and_listed(self) -> None:
        names = sorted(p.name for p in self.dir_a.iterdir())
        chunk_files = [
            f"starfury_aurora_chunk_{c}.{ext}"
            for c in CHUNK_NAMES
            for ext in ("mtl", "obj", "glb")  # glb: the chunk's textured mesh (M4-T30d)
        ]
        self.assertEqual(
            names,
            sorted(
                [
                    "cockpit_interior.mtl",
                    "cockpit_interior.obj",
                    "hardpoints.json",
                    "manifest.json",
                    "starfury_aurora.mtl",
                    "starfury_aurora.obj",
                    # M4-T30a: the textured mesh, its four maps and their import sidecars
                    "starfury_aurora.glb",
                    "starfury_aurora_albedo.png",
                    "starfury_aurora_albedo.png.import",
                    "starfury_aurora_normal.png",
                    "starfury_aurora_normal.png.import",
                    "starfury_aurora_orm.png",
                    "starfury_aurora_orm.png.import",
                    "starfury_aurora_emissive.png",
                    "starfury_aurora_emissive.png.import",
                    # M4-T30b: the livery's digit atlas
                    "starfury_aurora_digits.png",
                    "starfury_aurora_digits.png.import",
                ]
                # M7-T15: the low texture set (major seams only) beside the full one
                + [f"starfury_aurora_{k}_low.png{ext}" for k in ("albedo", "normal", "orm") for ext in ("", ".import")]
                + chunk_files
            ),
        )
        self.assertEqual(sorted(p.name for p in self.out_a.files), names)
        self.assertEqual(self.out_a.warnings, ())
        self.assertEqual(
            self.manifest["files"],
            {
                "obj": "starfury_aurora.obj",
                "mesh": "starfury_aurora.glb",
                "cockpit_mesh": "cockpit_interior.obj",
                "hardpoints": "hardpoints.json",
            },
        )

    def test_the_manifest_names_the_textured_mesh_and_no_level_ladder(self) -> None:
        self.assertEqual(
            (self.manifest["asset_id"], self.manifest["frame"], self.manifest["seed"]),
            ("starfury_aurora", "godot", 42),
        )
        for gone in ("lods", "hero", "paint_mesh", "counts", "sampling", "chunk_lod"):
            self.assertNotIn(gone, self.manifest)
        self.assertEqual(self.out_a.triangle_count, self.manifest["mesh"]["triangles"])
        expected = ["fuselage", "gun_mount", "fittings"] + [
            f"{p}_{n}" for p in ("pod", "strut", "claw") for n in POD_NAMES
        ]
        self.assertEqual(list(self.slices), expected)
        counts = {name: b - a for name, (a, b) in self.slices.items()}
        for prefix in ("pod", "claw"):
            self.assertEqual(len({counts[f"{prefix}_{n}"] for n in POD_NAMES}), 1, prefix)
        self.assertEqual(counts["strut_ur"], counts["strut_ul"])  # the upper struts are one pair, the lower another
        self.assertEqual(counts["strut_lr"], counts["strut_ll"])

    def test_the_samples_are_centred_within_3_cm(self) -> None:
        # The origin is pinned at the centroid measured before M10-T79 (`PINNED_OFFSET`, M10-T68), not measured again.
        self.assertLess(float(np.abs(self.godot_xyz.mean(axis=0)).max()), 0.03)
        self.assertEqual(self.manifest["centroid_offset"][0], 0.0)

    def test_the_pod_envelope_constants_match_the_hull(self) -> None:
        v = self.godot_xyz
        px, top, pz = spec.FURY_POD
        pod = v[(np.abs(v[:, 0] - px) < 0.3) & (np.abs(v[:, 2] - pz) < 0.3) & (v[:, 1] > 0.0)]
        self.assertAlmostEqual(float(pod[:, 1].max()), top, delta=0.08, msg="the upper pods' top")
        mid = top - spec.FURY_POD_R
        side = v[(np.abs(v[:, 1] - mid) < 0.3) & (np.abs(v[:, 2] - pz) < 0.3) & (v[:, 0] > 0.0)]
        self.assertAlmostEqual(float(side[:, 0].max()), px + spec.FURY_POD_R, delta=0.08, msg="the pod's outboard side")

    def test_manifest_aabb_is_the_hulls(self) -> None:
        np.testing.assert_allclose(self.obj.vertices.min(axis=0), self.manifest["aabb_min"], atol=1e-4)
        np.testing.assert_allclose(self.obj.vertices.max(axis=0), self.manifest["aabb_max"], atol=1e-4)

    def test_the_sample_set_is_exactly_mirror_symmetric_in_x_and_the_pods_in_y(
        self,
    ) -> None:
        view = "f4,f4,f4"

        def symmetric(xyz: np.ndarray, axis: int) -> bool:
            xyz = xyz.astype(np.float32)
            flipped = xyz.copy()
            flipped[:, axis] *= -1
            return bool(
                np.array_equal(
                    np.sort(xyz.view(view), axis=0), np.sort(flipped.view(view), axis=0)
                )
            )

        self.assertTrue(symmetric(self.godot_xyz, 0))
        # The pods and claws below the centre line mirror those above it, sample for sample; the
        # lower struts are their own (their brace is rooted lower on the fuselage).
        axis = self.axis_y()
        for prefix in ("pod", "claw"):
            for upper, lower in (("ur", "lr"), ("ul", "ll")):
                a, b = self.part(f"{prefix}_{upper}"), self.part(f"{prefix}_{lower}")
                np.testing.assert_allclose(a[:, [0, 2]], b[:, [0, 2]], atol=1e-6)
                np.testing.assert_allclose(a[:, 1] + b[:, 1], 2.0 * axis, atol=2e-5)

    def test_the_glass_is_the_window_at_the_nose(self) -> None:
        glass = self.glass
        self.assertTrue(0.002 < glass.mean() < 0.03, glass.mean())
        self.assertLess(float(self.albedo[glass].max()), 0.05)  # dark and neutral since Q36 (the red is the cabin's glow, not the glass)
        # The panes are the window at the nose: the fuselage's slice, ahead of its rear edge.
        a, b = self.slices["fuselage"]
        self.assertFalse(glass[:a].any() or glass[b:].any())
        window_end = (
            SPEC.fuselage.stations[SPEC.fuselage.window_end].z
            - self.manifest["centroid_offset"][2]
        )
        self.assertTrue(np.all(self.godot_xyz[glass, 2] < window_end))
        self.assertLess(
            float(np.abs(self.godot_xyz[glass, 0]).max()),
            SPEC.fuselage.stations[SPEC.fuselage.window_end].shoulder_half_width,
        )

    def test_the_base_paint_is_grey_with_no_hazard_stripes(self) -> None:
        rgb = self.albedo
        self.assertTrue(np.all(rgb >= 0.0))
        self.assertLess(float(rgb.max()), 1.0)
        yellow = (rgb[:, 2] < 0.2 * rgb[:, 0]) & (rgb[:, 1] > 0.4 * rgb[:, 0]) & (rgb[:, 0] > 0.1)
        self.assertFalse(yellow.any())  # Q41: no hazard stripes; the base hull is plain grey, colour is the livery's
        chroma = (rgb.max(axis=1) - rgb.min(axis=1)) / np.maximum(rgb.max(axis=1), 1e-9)
        grey = (chroma < 0.45) & (rgb[:, 2] >= rgb[:, 0]) & (rgb.max(axis=1) > 0.06)
        self.assertGreater(float(grey.mean()), 0.3)  # most of the hull is the blue-grey of Q37

    # --- the cockpit view -------------------------------------------------------------------
    def test_the_opening_records_the_v(self) -> None:
        """The numbers Q29 and the maintainer's change set: about +-16 deg at the horizon, narrower at the console, wider above."""
        self.assertAlmostEqual(cockpit.opening_half_deg(COCKPIT, COCKPIT.opening_floor_y_px), V_HALF_DEG["octagon"], delta=0.2)
        self.assertAlmostEqual(cockpit.opening_half_deg(COCKPIT, 0.0), V_HALF_DEG["horizon"], delta=0.1)
        self.assertAlmostEqual(cockpit.opening_half_deg(COCKPIT, COCKPIT.bar_y_px), V_HALF_DEG["bar"], delta=0.1)
        f = COCKPIT.focal_px
        self.assertAlmostEqual(float(np.degrees(np.arctan2(COCKPIT.opening_floor_y_px, f))), V_ELEVATION_DEG[0], delta=0.2)
        self.assertAlmostEqual(float(np.degrees(np.arctan2(COCKPIT.bar_y_px, f))), V_ELEVATION_DEG[1], delta=0.1)
        self.assertGreater(COCKPIT.opening_half_px(-CROSSHAIR_CLEAR_PX), CROSSHAIR_CLEAR_PX, "the crosshair's area is inside it")
        self.assertLess(COCKPIT.opening_floor_y_px, -CROSSHAIR_CLEAR_PX)

    def test_cockpit_view_is_clear_but_for_the_window_frame(self) -> None:
        """Nothing the game draws of the hull there reaches into the V (it clears every surface named for the canopy); the canopy
        covers it; the guns are below the sill line, so the chin hides them."""
        cam = np.array(self.hp["cockpit_camera"]["position"])
        ahead, az, el = eye_angles(self.godot_xyz, cam)
        opaque = ~self.canopy & (ahead > 0.0)
        rel = self.godot_xyz - cam
        front = ahead > 1e-6
        screen = np.full((len(rel), 2), 1e9)
        screen[front] = COCKPIT.focal_px * rel[front, :2] / ahead[front, None]
        intrudes = opaque & front & in_the_v(screen)
        self.assertEqual(int(intrudes.sum()), 0)
        self.assertGreater(int((self.glass & front & in_the_v(screen)).sum()), 20)
        # The canopy reaches past the V on every side (it is what the eye looks through).
        glass = self.canopy & (ahead > 0.0)
        top = V_HALF_DEG["bar"]
        self.assertLess(float(az[glass].min()), -top)
        self.assertGreater(float(az[glass].max()), top)
        self.assertLess(float(el[glass].min()), V_ELEVATION_DEG[0])
        self.assertGreater(float(el[glass].max()), V_ELEVATION_DEG[1])
        # The opaque samples that frame the view above the sill are the fuselage's (the guns are further down, behind the chin).
        lo = CHIN_ELEVATION_DEG
        near = opaque & (np.abs(az) < 53.6) & (el > lo) & (el < 37.5) & (ahead < 2.0)
        a, b = self.slices["fuselage"]
        self.assertFalse(near[:a].any() or near[b:].any())
        for m in self.hp["muzzles"]:
            _, _, muzzle_el = eye_angles(
                np.array([m["position"]]) + [0.0, SPEC.gun_mount.barrel.radius, 0.0],
                cam,
            )
            self.assertLess(float(muzzle_el[0]), lo)

    # --- meshes -----------------------------------------------------------------------------
    def test_the_obj_is_valid_and_symmetric(self) -> None:
        obj = self.obj
        self.assertGreater(len(obj.vertices), 0)
        self.assertGreater(len(obj.faces), 0)
        self.assertGreaterEqual(int(obj.faces.min()), 0)
        self.assertLess(int(obj.faces.max()), len(obj.vertices))
        self.assertEqual(obj.mtllib, "starfury_aurora.mtl")
        mtl = (self.dir_a / "starfury_aurora.mtl").read_text(encoding="ascii")
        for name in obj.materials:
            self.assertIn(f"newmtl {name}", mtl)
        for name in ("ef_canopy_glass", "ef_canopy_frame", "ef_nozzle"):
            self.assertIn(name, obj.materials)
        self.assertNotIn("ef_hazard", obj.materials)  # Q41: no hazard stripes on the base hull
        # Mirror symmetric mesh in x.
        self.assertAlmostEqual(
            float(obj.vertices[:, 0].min()), -float(obj.vertices[:, 0].max()), places=5
        )

    def test_cockpit_interior_obj_frames_the_view_without_blocking_it(self) -> None:
        obj = read_obj(self.dir_a / ship.COCKPIT_NAME)
        self.assertGreater(len(obj.faces), 50)
        self.assertLess(int(obj.faces.max()), len(obj.vertices))
        self.assertEqual(obj.mtllib, "cockpit_interior.mtl")
        cam = np.array(self.hp["cockpit_camera"]["position"])
        lo, hi = obj.vertices.min(axis=0), obj.vertices.max(axis=0)
        self.assertTrue(
            np.all(lo[:2] < cam[:2]) and np.all(hi[:2] > cam[:2])
        )  # around the pilot
        self.assertLess(float(lo[2]), cam[2])  # reaches forward to the front pane
        self.assertLess(float(np.linalg.norm(obj.vertices - cam, axis=1).min()), 1.2)
        rel = obj.vertices - cam
        ahead = -rel[:, 2]
        front = ahead > 1e-6
        screen = COCKPIT.focal_px * rel[front, :2] / ahead[front, None]
        self.assertEqual(int(in_the_v(screen, -0.5).sum()), 0, "half a pixel in: its corners lie on the edge")
        off_axis = np.degrees(np.arctan2(np.hypot(*rel[:, :2].T), ahead))
        self.assertGreater(float(off_axis[front].min()), 8.0, "the crosshair's area is clear")

    def test_the_hull_never_stands_inside_the_interior(self) -> None:
        # The cockpit camera draws the hull mesh too, with its glass and window frames cleared; whatever else of it the shell does not
        # hold out would cut into the cabin from outside.
        cam = np.array(self.hp["cockpit_camera"]["position"])
        hull = read_obj(self.dir_a / ship.OBJ_NAME)
        materials = np.array(hull.face_materials)
        kept = ~np.isin(materials, ["ef_canopy_glass", "ef_canopy_frame", "ef_canopy_shell", "ef_canopy_lining"])
        triangles = hull.vertices[hull.faces[kept]]
        triangles = triangles[np.linalg.norm(triangles - cam, axis=2).min(axis=1) < 2.2]
        interior = read_obj(self.dir_a / ship.COCKPIT_NAME)
        rays = sphere(3000)
        to_hull, _ = first_hit(cam, rays, triangles)
        to_interior, _ = first_hit(cam, rays, interior.vertices[interior.faces])
        both = np.isfinite(to_hull) & np.isfinite(to_interior)
        # Out past the walls the sill only hides what lies below the side panes: hull seen through a pane is meant to be there.
        finite = np.where(np.isfinite(to_interior), to_interior, 0.0)
        both &= np.abs(rays[:, 0] * finite) < COCKPIT.wall_x + 0.01
        self.assertGreater(int(both.sum()), 300, "the shell and the hull overlap in many directions")
        self.assertTrue(np.all(to_interior[both] < to_hull[both]), rays[both][to_interior[both] >= to_hull[both]][:5])

    # --- the console's screens (M3-T29) ---------------------------------------------------------
    def test_hardpoints_carry_the_screens_the_interior_was_built_around(self) -> None:
        screens = self.hp["screens"]
        self.assertEqual(sorted(screens), ["left", "octagon", "right"])
        eye = self.hp["cockpit_camera"]["position"]
        built = cockpit.cockpit_screens(COCKPIT, eye)
        for name, screen in screens.items():
            self.assertEqual(sorted(screen), ["center", "corner", "normal", "size", "up"], name)
            for key in ("center", "normal", "up", "size"):
                np.testing.assert_allclose(screen[key], built[name][key], atol=1e-4, err_msg=f"{name}.{key}")

    def test_port_and_starboard_screens_are_on_the_right_sides(self) -> None:
        # -X is the ship's left, as for the running lights.
        screens, eye = self.hp["screens"], self.hp["cockpit_camera"]["position"]
        self.assertLess(screens["left"]["center"][0], -0.2)
        self.assertGreater(screens["right"]["center"][0], 0.2)
        self.assertEqual(screens["octagon"]["center"][0], 0.0)
        self.assertEqual(screens["left"]["center"][1:], screens["right"]["center"][1:], "a mirrored pair")
        for name, screen in screens.items():
            self.assertLess(screen["center"][1], eye[1], f"{name}: below the eye")
            self.assertLess(screen["center"][2], eye[2], f"{name}: ahead of the pilot")

    def test_a_new_interior_leaves_the_hull_alone(self) -> None:
        # M4-T30a's version 6 added the textured mesh, M4-T30b's 7 the liveries, M4-T30d's 8 the chunk meshes and M4-T31's 9 dropped the
        # point-cloud outputs and renamed the sample stream, which moves the centring by 1.5 mm; M7-T15's 10 drew the surface layouts
        # (the maps only) and M7-T17's 11 the painted and bare metal finish (the maps and the bare faces' materials); 12 set a bell in each side
        # nozzle; the design is unchanged. The hull's OBJ has none of the interior's materials.
        self.assertEqual(ship.GENERATOR_VERSION, 12)
        hull = read_obj(self.dir_a / ship.OBJ_NAME)
        self.assertFalse([m for m in hull.materials if "ef_cockpit" in m])

    # --- surface (M7-T15) -------------------------------------------------------------------
    def test_every_surface_names_the_low_texture_set(self) -> None:
        surfaces = self.manifest["mesh"]["surfaces"]
        self.assertGreaterEqual(len(surfaces), 2, "paint and glass")
        for surface in surfaces:
            low = surface["detail"]["low"]
            self.assertEqual(low, {k: f"starfury_aurora_{k}_low.png" for k in ("albedo", "normal", "orm")})
            for file in low.values():
                self.assertTrue((self.dir_a / file).is_file(), file)
        for key in ("albedo", "normal", "orm"):
            self.assertNotEqual(sha256(self.dir_a / f"starfury_aurora_{key}_low.png"), sha256(self.dir_a / f"starfury_aurora_{key}.png"), key)

    def test_the_hull_parts_carry_their_layouts_and_twins_mirror(self) -> None:
        parts = {p.part.name: p for p in self.placed}
        drawn = {name for name, p in parts.items() if p.part.seams}
        self.assertEqual(drawn, {"fuselage"} | {f"{k}_{n}" for k in ("pod", "strut", "claw") for n in POD_NAMES})
        twins = [("strut_ur", "strut_ul"), ("strut_lr", "strut_ll")] + [(f"{k}_ur", f"{k}_{n}") for k in ("pod", "claw") for n in ("lr", "ul", "ll")]
        for right, twin in twins:
            a, b = parts[right], parts[twin]
            here = a.part.seams.evaluate(a.samples.positions, a.samples.normals, 0.02, 0.005)
            there = b.part.seams.evaluate(b.samples.positions, b.samples.normals, 0.02, 0.005)
            self.assertGreater(float(here.line.max()), 0.4, f"{right}: the samples meet its seams")
            np.testing.assert_allclose(there.line, here.line, atol=1e-9, err_msg=twin)
            np.testing.assert_allclose(there.tint, here.tint, atol=1e-9, err_msg=twin)

    # --- finish (M7-T17) --------------------------------------------------------------------
    def test_the_finish_is_painted_and_bare_metal_in_the_confirmed_colours(self) -> None:
        self.assertIs(ship.STYLE, EARTHFORCE_FIGHTER)
        style = EARTHFORCE_FIGHTER.materials
        self.assertEqual(FIGHTER_FINISH, {"hull": (0.45, 0.48), "hull_panel": (0.4, 0.55), "hull_dark": (0.6, 0.45),
                                          "canopy_frame": (0.75, 0.3), "canopy_shell": (0.45, 0.48), "nozzle": (0.9, 0.28), "barrel": (0.85, 0.26),
                                          "rcs": (0.8, 0.32)})
        for role, (metallic, roughness) in FIGHTER_FINISH.items():
            self.assertEqual((style[role].metallic, style[role].roughness), (metallic, roughness), role)
        self.assertEqual((style["bare"].metallic, style["bare"].roughness), (0.8, 0.3))
        self.assertEqual((style["bare_trim"].metallic, style["bare_trim"].roughness), (0.75, 0.32))
        # Colours unchanged: every role keeps EARTHFORCE's albedo and glow, the bare ones the paint's they replace.
        for role, material in EARTHFORCE.materials.items():
            mine = style[role]
            self.assertEqual((mine.name, mine.albedo, mine.emissive, mine.emissive_strength, mine.transmittance, mine.paneled),
                             (material.name, material.albedo, material.emissive, material.emissive_strength,
                              material.transmittance, material.paneled), role)
        self.assertEqual(style["bare"].albedo, style["hull"].albedo)
        self.assertEqual(style["bare_trim"].albedo, style["hull_panel"].albedo)
        # The glass stays glass, and the nav buoy's EARTHFORCE stays matte paint.
        self.assertEqual((style["canopy_glass"].metallic, style["canopy_glass"].roughness), (0.0, 0.08))
        self.assertEqual(EARTHFORCE.material("hull").metallic, 0.0)
        self.assertEqual(EARTHFORCE.extra["paint_roughness"], 0.86)
        # Bare metal is never under a livery.
        self.assertFalse({"ef_bare", "ef_bare_trim"} & set(ship.PAINTABLE))
        self.assertIn("ef_canopy_shell", ship.PAINTABLE)  # a painted nose runs on to the canopy's frame

    def test_the_claws_and_the_pods_rear_housings_are_bare_metal(self) -> None:
        paint = {"ef_hull", "ef_hull_panel"}
        bare = {"ef_bare", "ef_bare_trim"}
        for p in self.placed:
            mesh = p.part.mesh
            names = np.array([mesh.materials[i].name for i in mesh.face_material])
            kind = p.part.name.split("_")[0]
            if kind == "claw":
                self.assertFalse(paint & set(names), p.part.name)
                self.assertTrue(bare <= set(names), p.part.name)
            elif kind == "pod":
                pod = next(q for q in self.hp["pods"] if q["name"] == p.part.name.split("_")[1])
                z = mesh.face_centroids()[:, 2] - pod["center"][2]  # the pod's own frame: its centre at 0
                rear = z > ship.POD_HOUSING_FROM_Z + 1e-6
                self.assertFalse(np.isin(names[rear], list(paint)).any(), p.part.name)
                self.assertTrue(np.isin(names[~rear], ["ef_hull"]).any(), f"{p.part.name}: painted ahead of the housing")
                self.assertTrue(np.isin(names[rear], list(bare)).any(), p.part.name)
            else:
                self.assertFalse(bare & set(names), f"{p.part.name}: painted, not bare")

    def test_no_livery_paints_bare_metal(self) -> None:
        for p in self.placed:
            mesh = p.part.mesh
            bare = np.isin([mesh.materials[i].name for i in mesh.face_material], ["ef_bare", "ef_bare_trim"])
            if not bare.any():
                continue
            points, normals = mesh.face_centroids()[bare], mesh.face_normals()[bare]
            zones = np.full(len(points), livery.zone_of(p.part.name))
            for name, stripes in livery.PATTERNS.items():
                self.assertFalse(livery.paint_slots(stripes, points, normals, zones).any(), f"{name} on {p.part.name}")
            for name, field in livery.NUMBER_FIELDS.items():
                self.assertNotIn(int(zones[0]), field.zones, f"{name} on {p.part.name}")

    def test_both_texture_sets_vary_the_finish(self) -> None:
        for suffix in ("", "_low"):
            orm = read_png(self.dir_a / f"starfury_aurora_orm{suffix}.png").astype(float) / 255.0
            albedo = read_png(self.dir_a / f"starfury_aurora_albedo{suffix}.png")
            paint = albedo[..., 3] > 200  # the livery's paint: clean painted plating
            rough, metal = orm[..., 1][paint], orm[..., 2][paint]
            # Painted metal: moderate metal, roughness neither wet (uniform low) nor matte (uniform high), varied plate to plate.
            self.assertTrue(0.3 < float(metal.mean()) < 0.5, (suffix, float(metal.mean())))
            self.assertTrue(0.4 < float(rough.mean()) < 0.65, (suffix, float(rough.mean())))
            low, high = np.percentile(rough, [5, 95])
            self.assertGreater(high - low, 0.15, suffix)
            # Bare metal: shinier and more metallic than any clean paint.
            unpainted = albedo[..., 3] == 0
            shiny = unpainted & (orm[..., 2] > 0.7) & (orm[..., 1] < 0.4)
            self.assertGreater(int(shiny.sum()), 20_000, suffix)

    def test_hardpoints_and_manifest_only_gain_the_new_keys_at_the_end(self) -> None:
        self.assertEqual(list(self.hp)[-1], "chunks")
        self.assertEqual(list(self.manifest)[-3:], ["dimensions_m", "chunks", "mesh"])
        self.assertEqual(self.out_a.warnings, ())

    # --- determinism ------------------------------------------------------------------------
    def test_same_seed_gives_byte_identical_output(self) -> None:
        for path in self.dir_a.iterdir():
            self.assertEqual(sha256(path), sha256(self.dir_b / path.name), path.name)

    def test_a_different_seed_changes_the_wear_but_not_the_design(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            other = ship.build(BuildContext(Path(tmp), seed=7))
            albedo = "starfury_aurora_albedo.png"
            self.assertNotEqual(sha256(Path(tmp) / albedo), sha256(self.dir_a / albedo))
            self.assertEqual(other.triangle_count, self.out_a.triangle_count)
            # The origin is the sampled centroid, so it moves by millimetres with the seed;
            # the design (every pod x, every y and z difference) does not.
            hp = json.loads(
                (Path(tmp) / ship.HARDPOINTS_NAME).read_text(encoding="utf-8")
            )
            for mine, theirs in zip(self.hp["pods"], hp["pods"], strict=True):
                self.assertEqual(mine["center"][0], theirs["center"][0])
                self.assertAlmostEqual(mine["center"][1], theirs["center"][1], delta=0.005)
                self.assertAlmostEqual(
                    mine["center"][2], theirs["center"][2], delta=0.02
                )
                self.assertAlmostEqual(
                    mine["main"]["position"][2] - mine["retro"]["position"][2],
                    theirs["main"]["position"][2] - theirs["retro"]["position"][2],
                    places=4,
                )
            for mine, theirs in zip(self.hp["muzzles"], hp["muzzles"], strict=True):
                self.assertEqual(mine["position"][0], theirs["position"][0])
                self.assertAlmostEqual(
                    mine["position"][1], theirs["position"][1], delta=0.005
                )  # y-balance shift
            self.assertAlmostEqual(
                hp["muzzles"][0]["position"][2] - hp["pods"][0]["main"]["position"][2],
                self.hp["muzzles"][0]["position"][2]
                - self.hp["pods"][0]["main"]["position"][2],
                places=4,
            )


class StarfuryOptionTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.dir = Path(self._tmp.name)

    def test_invalid_options_are_rejected(self) -> None:
        for bad in (
            {"spacing": 0.0},
            {"spacing": -1.0},
            {"cockpit_spacing": 0.0},
        ):
            with self.subTest(bad), self.assertRaises(ValueError):
                ship.build(BuildContext(self.dir / "bad", seed=1, options=bad))


class MetalFinishTests(unittest.TestCase):
    """The Starfury's share of ``textures.metal_finish`` (M7-T17): a drift in the paint's roughness, and chips, seams and grime on
    the paint rougher and duller; the bare metal kept clean."""

    def test_the_starfury_finish_parameters(self) -> None:
        self.assertEqual(EARTHFORCE_FIGHTER.extra["metal_finish"], {
            "noise_m": 1.4, "noise_rough": 0.07, "dirt_rough": 0.3, "dirt_metal": 0.6, "grime_dirt": 1.0, "chip_dirt": 1.0,
            "seam_dirt": 0.5, "dirt_on_paint_only": 1.0})
        self.assertNotIn("metal_finish", EARTHFORCE.extra)  # the nav buoy stays as it was

    def test_dirt_roughens_and_dulls_and_the_drift_varies(self) -> None:
        finish = EARTHFORCE_FIGHTER.extra["metal_finish"]
        rng = np.random.default_rng(3)
        pos = rng.uniform(-3.0, 3.0, (4000, 3))
        dirt = np.where(np.arange(4000) < 2000, 1.0, 0.0)
        rough, metal = metal_finish(finish, pos, np.ones(4000, dtype=bool), np.full(4000, 0.5), np.full(4000, 0.45), dirt, 1)
        worn, clean = slice(0, 2000), slice(2000, 4000)
        self.assertAlmostEqual(float(rough[worn].mean() - rough[clean].mean()), finish["dirt_rough"], delta=0.02)
        np.testing.assert_allclose(metal[worn], 0.45 * (1.0 - finish["dirt_metal"]))
        np.testing.assert_allclose(metal[clean], 0.45)
        self.assertGreater(float(rough[clean].std()), 0.015)
        self.assertLessEqual(float(np.abs(rough[clean] - 0.5).max()), finish["noise_rough"] + 1e-9)


if __name__ == "__main__":
    unittest.main()
