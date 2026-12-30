"""``starfury_aurora``'s hardpoints: the schema, the pods, the centre of mass, the muzzles and camera, the RCS nozzles, the
collision shapes and their agreement with the surface, the break-up chunks (their parts, offsets and joints) and the running
lights."""

from __future__ import annotations

import json
import unittest

import numpy as np

from tools.procgen.assets import starfury_aurora as ship
from tools.procgen.core.obj import read_obj
from tools.procgen.tests import starfury_fixture as fx
from tools.procgen.tests.build_cache import shared_build
from tools.procgen.tests.test_cockpit import first_hit
from tools.procgen.tests.starfury_fixture import CHUNK_NAMES, POD_NAMES, SPEC, SYM_TOL, mirrored

PILOT_TERMS = {
    "sway_left", "sway_right", "heave_up", "heave_down", "pitch_up", "pitch_down",
    "yaw_left", "yaw_right", "roll_left", "roll_right",
}  # fmt: skip


class StarfuryHardpointTests(fx.StarfuryBuildCase):
    """The generated ``hardpoints.json`` read against the hull's surface samples."""

    # --- hardpoints -------------------------------------------------------------------------
    def test_hardpoints_schema(self) -> None:
        hp = self.hp
        for key in (
            "frame", "units", "length_m", "center_of_mass", "cockpit_camera", "chase_anchor",
            "muzzles", "pods", "rcs", "collision", "mass_kg", "screens",
        ):  # fmt: skip
            self.assertIn(key, hp)
        self.assertEqual((hp["frame"], hp["units"]), ("godot", "m"))
        self.assertTrue(
            9.0 < hp["length_m"] < 11.0
        )  # design reference: 9-10 m with the claws
        self.assertTrue(
            13.0 < hp["span_m"] < 17.0
        )  # about 13 m across the pods, more with the claws
        self.assertTrue(6.5 < hp["height_m"] < 9.0)  # about 8 m
        self.assertGreater(
            hp["span_m"], 1.6 * hp["height_m"]
        )  # the X is wider than tall
        self.assertEqual(hp["chase_anchor"]["position"], list(ship.CHASE_ANCHOR))
        self.assertEqual(hp["cockpit_camera"]["forward"], [0.0, 0.0, -1.0])
        self.assertEqual(hp["mass_kg"], 48000.0)

    def test_four_pods_two_per_side_symmetric_about_x_and_y(self) -> None:
        pods = {p["name"]: p for p in self.hp["pods"]}
        self.assertEqual(list(pods), list(POD_NAMES))
        self.assertEqual(
            [p["side"] for p in self.hp["pods"]], ["right", "right", "left", "left"]
        )
        ur = pods["ur"]
        self.assertEqual(ur["center"][0], SPEC.pod_center[0])  # x exact, y less the centroid's
        self.assertAlmostEqual(
            ur["center"][1], SPEC.pod_center[1] - self.manifest["centroid_offset"][1], places=4
        )
        axis = self.axis_y()
        self.assertGreater(
            ur["center"][0], 2.0 * ur["center"][1]
        )  # struts about 20 deg off horizontal
        for name, axes in (("lr", "y"), ("ul", "x"), ("ll", "xy")):
            other = pods[name]
            np.testing.assert_allclose(
                other["center"], mirrored(ur["center"], axes, axis), atol=2e-5
            )
            for nozzle in ("main", "retro"):
                np.testing.assert_allclose(
                    other[nozzle]["position"],
                    mirrored(ur[nozzle]["position"], axes, axis),
                    atol=2e-5,
                )
                np.testing.assert_allclose(
                    other[nozzle]["exhaust"], ur[nozzle]["exhaust"], atol=SYM_TOL
                )
                self.assertEqual(other[nozzle]["radius"], ur[nozzle]["radius"])
        for p in self.hp["pods"]:
            self.assertEqual(p["main"]["exhaust"], [0.0, 0.0, 1.0])
            self.assertEqual(p["retro"]["exhaust"], [0.0, 0.0, -1.0])
            self.assertGreater(p["main"]["position"][2], p["center"][2])
            self.assertLess(p["retro"]["position"][2], p["center"][2])
            self.assertEqual(
                p["main"]["position"][:2], p["center"][:2]
            )  # on the nozzle axis
            self.assertEqual(p["retro"]["position"][:2], p["center"][:2])
            self.assertEqual(p["main"]["radius"], SPEC.pod.main.exit_r)
            self.assertEqual(p["retro"]["radius"], SPEC.pod.retro.exit_r)

    def test_center_of_mass_is_on_the_thrust_axis(self) -> None:
        com = self.hp["center_of_mass"]
        self.assertEqual(com[0], 0.0)
        self.assertAlmostEqual(com[1], self.axis_y(), places=4)  # trimmed onto the pods' centre line
        self.assertLess(abs(com[2]), 1.0)
        inertia = self.hp["inertia_estimate_kg_m2"]
        self.assertTrue(all(1e5 < i < 2e6 for i in inertia), inertia)
        self.assertLess(
            inertia[0], inertia[1]
        )  # pods far out in x, close in y: pitch is the easy axis

    def test_muzzles_and_camera(self) -> None:
        muzzles = self.hp["muzzles"]
        self.assertEqual([m["name"] for m in muzzles], ["left", "right"])
        np.testing.assert_allclose(
            muzzles[0]["position"], mirrored(muzzles[1]["position"], "x"), atol=SYM_TOL
        )
        self.assertAlmostEqual(
            muzzles[1]["position"][0], SPEC.gun_mount.barrel_x, delta=SYM_TOL
        )
        cam = np.array(self.hp["cockpit_camera"]["position"])
        for m in muzzles:
            self.assertEqual(m["direction"], [0.0, 0.0, -1.0])
            self.assertLess(m["position"][1], cam[1] - 1.0)  # under the nose
            # Nothing of the hull lies ahead of a muzzle within 30 cm of its line of fire.
            ahead = self.godot_xyz[:, 2] < m["position"][2] - 0.05
            near = np.hypot(*(self.godot_xyz[:, :2] - np.array(m["position"][:2])).T) < 0.3
            self.assertFalse(np.any(ahead & near), m["name"])
        self.assertEqual(cam[0], 0.0)
        self.assertLess(cam[2], self.hp["center_of_mass"][2] - 2.0)  # well forward
        # Inside the cockpit, behind the front pane and clear of the hull's surface.
        glass = self.glass
        self.assertLess(float(self.godot_xyz[glass, 2].min()), cam[2] - 0.5)
        self.assertGreater(
            float(np.linalg.norm(self.godot_xyz - cam, axis=1).min()), 0.2
        )

    def test_the_jets_leave_the_pods_own_nozzles_with_pilot_term_tags(self) -> None:
        rcs = {r["name"]: r for r in self.hp["rcs"]}
        self.assertEqual(len(rcs), 16)  # per pod two side nozzles and a small burn in each bell
        self.assertEqual({n.split("_")[0] for n in rcs}, set(POD_NAMES))
        for name, r in rcs.items():
            self.assertTrue(set(r["tags"]) <= PILOT_TERMS, name)
            self.assertAlmostEqual(float(np.linalg.norm(r["exhaust"])), 1.0, places=6)
            self.assertEqual(
                sorted(abs(c) for c in r["exhaust"]), [0.0, 0.0, 1.0], name
            )  # axis-aligned
            self.assertIn(r["pod"], POD_NAMES)
            self.assertEqual(
                name,
                f"{r['pod']}_{'p' if max(r['exhaust']) > 0 else 'n'}{'xyz'[int(np.argmax(np.abs(r['exhaust'])))]}",
            )
        self.assertEqual(
            set(rcs["ur_px"]["tags"]), {"sway_left", "roll_left"}
        )  # level with the centre of mass: no yaw
        self.assertEqual(
            set(rcs["ul_nx"]["tags"]), {"sway_right", "roll_right"}
        )
        self.assertEqual(
            set(rcs["ur_py"]["tags"]), {"heave_down", "roll_right"}
        )
        self.assertEqual(
            set(rcs["lr_ny"]["tags"]), {"heave_up", "roll_left"}
        )
        self.assertEqual(set(rcs["lr_pz"]["tags"]), {"pitch_up", "yaw_left"})
        self.assertEqual(set(rcs["ur_nz"]["tags"]), {"pitch_up", "yaw_right"})
        np.testing.assert_allclose(
            rcs["ur_px"]["position"],
            mirrored(rcs["ul_nx"]["position"], "x"),
            atol=SYM_TOL,
        )
        np.testing.assert_allclose(
            rcs["ur_py"]["position"],
            mirrored(rcs["lr_ny"]["position"], "y", self.axis_y()),
            atol=2e-5,
        )
        np.testing.assert_allclose(
            rcs["ur_px"]["position"],
            mirrored(rcs["ll_nx"]["position"], "xy", self.axis_y()),
            atol=2e-5,
        )
        # A side nozzle's jet starts in the middle of its bell's lip, a turning one inside the bell it borrows; none is wider than its mouth.
        pods = {p["name"]: p for p in self.hp["pods"]}
        for name, r in rcs.items():
            pos, pod = np.array(r["position"]), pods[r["pod"]]
            if name.endswith("z"):
                bell = pod["main" if name.endswith("pz") else "retro"]
                self.assertEqual(r["exhaust"], bell["exhaust"], name)
                self.assertLessEqual(r["radius"], bell["radius"], name)
                self.assertEqual(r["position"][:2], bell["position"][:2], name)
                self.assertLess(abs(r["position"][2] - bell["position"][2]), SPEC.pod.main.length, name)
            else:
                surface = self.part(f"pod_{r['pod']}")
                self.assertAlmostEqual(float(np.linalg.norm(surface - pos, axis=1).min()), r["radius"], delta=0.03, msg=name)
                self.assertLess(float(((surface - pos) @ np.array(r["exhaust"])).max()), 0.005, f"{name}: nothing of the pod is ahead of its mouth")
                self.assertAlmostEqual(r["position"][2], self.hp["center_of_mass"][2], delta=0.05, msg=name)

    def test_every_move_burns_jets_that_serve_it_and_nothing_else(self) -> None:
        com = np.array(self.hp["center_of_mass"])
        # The push and the turn each pilot term asks for (Godot's axes: +x nose up, +y nose left, +z roll left).
        wanted = {f"{term}_{way}": (kind, axis, sign) for kind, axis, term, ways in (
            ("push", 0, "sway", ("right", "left")), ("push", 1, "heave", ("up", "down")), ("turn", 0, "pitch", ("up", "down")),
            ("turn", 1, "yaw", ("left", "right")), ("turn", 2, "roll", ("left", "right"))) for way, sign in zip(ways, (1.0, -1.0))}
        self.assertEqual(set(wanted), PILOT_TERMS)
        for move, (kind, axis, sign) in wanted.items():
            total = {"push": np.zeros(3), "turn": np.zeros(3)}
            burning = [r for r in self.hp["rcs"] if move in r["tags"]]
            self.assertGreaterEqual(len(burning), 2, f"{move} shows its jets")
            for r in burning:
                push = -np.array(r["exhaust"])
                one = {"push": push, "turn": np.cross(np.array(r["position"]) - com, push)}
                self.assertGreater(sign * one[kind][axis], 0.3, f"{move}: {r['name']} serves it")
                for key in total:
                    total[key] += one[key]
            # Together they do the move alone: no drift with a turn, no turn with a slide, no turn about another axis.
            rest = np.concatenate([np.delete(total[kind], axis), total["turn" if kind == "push" else "push"]])
            np.testing.assert_allclose(rest, 0.0, atol=0.05, err_msg=move)

    def test_collision_primitives(self) -> None:
        shapes = {c["name"]: c for c in self.hp["collision"]}
        names = ["fuselage", "gun_mount"] + [
            f"{p}_{n}" for p in ("pod", "strut", "claw") for n in POD_NAMES
        ]
        self.assertEqual([c["name"] for c in self.hp["collision"]], names)
        pods = {p["name"]: p["center"] for p in self.hp["pods"]}
        for name in POD_NAMES:
            cap = shapes[f"pod_{name}"]
            self.assertEqual(
                (cap["type"], cap["radius"], cap["axis"]),
                ("capsule", SPEC.pod.collision_radius, "z"),
            )
            self.assertAlmostEqual(cap["height"], SPEC.pod.capsule_height, places=5)
            self.assertGreater(
                cap["height"], SPEC.pod.length
            )  # the caps wrap the flat end faces
            self.assertEqual(cap["position"], pods[name])
        for c in shapes.values():
            basis = np.array([c["basis"][k] for k in ("x", "y", "z")]).T
            np.testing.assert_allclose(basis.T @ basis, np.eye(3), atol=1e-4)
            self.assertAlmostEqual(float(np.linalg.det(basis)), 1.0, places=3)
            if c["type"] == "box":
                self.assertTrue(all(v > 0.0 for v in c["size"]), c["name"])
        # Rotated boxes: along the swept strut (out, up and aft), and along the claw's outboard
        # prongs, which lie nearly level with the pod (out and aft).
        x_col = shapes["strut_ur"]["basis"]["x"]
        self.assertTrue(all(abs(v) > 0.2 for v in x_col), x_col)
        x_col = shapes["claw_ur"]["basis"]["x"]
        self.assertTrue(abs(x_col[0]) > 0.2 and abs(x_col[2]) > 0.2, x_col)
        # Every primitive wraps its part: the surface samples of that part lie inside (5 cm slack). The claw
        # box wraps the outboard pincer, about half the claw; the inboard blade and the thruster
        # blocks hug the pod. The pod's dome and sensor bulb stand out of its capsule.
        for name, minimum in (
            ("fuselage", 0.999),
            ("gun_mount", 0.999),
            ("pod_ur", 0.88),  # its two side nozzles, bells and all, stand out of the capsule
            ("strut_ur", 0.99),
            ("claw_ur", 0.45),
        ):
            c = shapes[name]
            basis = np.array([c["basis"][k] for k in ("x", "y", "z")]).T
            local = (self.part(name) - np.array(c["position"])) @ basis
            if c["type"] == "box":
                inside = np.all(
                    np.abs(local) <= 0.5 * np.array(c["size"]) + 0.05, axis=1
                )
            else:
                half = 0.5 * c["height"] - c["radius"]
                along = np.clip(local[:, 2], -half, half)
                inside = (
                    np.linalg.norm(
                        local
                        - np.column_stack(
                            [np.zeros_like(along), np.zeros_like(along), along]
                        ),
                        axis=1,
                    )
                    <= c["radius"] + 0.05
                )
            self.assertGreaterEqual(float(inside.mean()), minimum, name)

    def test_hardpoints_agree_with_the_surface(self) -> None:
        xyz = self.godot_xyz

        def nearest(point: list[float]) -> float:
            return float(np.linalg.norm(xyz - np.array(point), axis=1).min())

        for m in self.hp["muzzles"]:
            self.assertLess(
                nearest(m["position"]), 0.08
            )  # the bore disc sits 6 cm behind the lip
        for p in self.hp["pods"]:
            own = self.part(f"pod_{p['name']}")
            # Nothing is buried in the pod (strut tips, claw roots and bell walls inside are dropped).
            self.assertGreater(nearest(p["center"]), SPEC.pod.rear_radius - 0.01)
            # The bell lips are sampled rings in the exit planes, centred on the exhaust anchors.
            for key, nozzle in (("main", SPEC.pod.main), ("retro", SPEC.pod.retro)):
                d = own - np.array(p[key]["position"])
                r = np.hypot(d[:, 0], d[:, 1])
                lip = (
                    (np.abs(d[:, 2]) < 0.03)
                    & (r > nozzle.exit_r - 0.01)
                    & (r < nozzle.exit_r + nozzle.wall + 0.01)
                )
                self.assertGreater(int(lip.sum()), 35, (p["name"], key))  # the retro's rim has room for about 45
                np.testing.assert_allclose(
                    d[lip, :2].mean(axis=0), [0.0, 0.0], atol=0.06
                )  # a ring of about a hundred samples: its mean wanders a few centimetres
            # The main exit is the rearmost point of the pod: the visible end of the nozzle.
            self.assertAlmostEqual(
                float(own[:, 2].max()), p["main"]["position"][2], delta=0.002
            )
            self.assertAlmostEqual(
                float(own[:, 2].min()), p["retro"]["position"][2], delta=0.002
            )

    # --- chunks -----------------------------------------------------------------------------
    def test_each_chunk_sits_at_its_samples_centroid(self) -> None:
        chunks = self.hp["chunks"]
        self.assertEqual([c["name"] for c in chunks], list(CHUNK_NAMES))
        self.assertEqual(self.manifest["chunks"], list(CHUNK_NAMES))
        parts = self.chunk_xyz()
        for entry in chunks:
            name = entry["name"]
            self.assertEqual(set(entry), {"name", "obj", "offset", "mesh", "joint"}, name)
            self.assertEqual(entry["obj"], f"starfury_aurora_chunk_{name}.obj")
            # Pinned: the centre as measured when the battles were recorded, within a few centimetres of the samples' centroid now.
            np.testing.assert_allclose(entry["offset"], parts[name].mean(axis=0), atol=0.04)
        self.assertEqual(sum(len(v) for v in parts.values()), len(self.godot_xyz), "the chunks share out every sample")

    def test_chunks_are_the_cabin_and_four_arms(self) -> None:
        chunks = {c["name"]: c for c in self.hp["chunks"]}
        parts = self.chunk_xyz()
        cabin = chunks["cabin"]["offset"]
        self.assertEqual(cabin[0], 0.0)  # on the centre line by symmetry
        self.assertLess(cabin[1], self.axis_y())  # the chin hangs below the pods' centre line
        self.assertLess(cabin[2], -1.0)  # the fuselage is ahead of the X
        # The cabin is the fuselage and the gun pod, inside DamageZones' cabin band (|x| <= 2 m).
        self.assertLess(float(np.abs(parts["cabin"][:, 0]).max()), 2.0)
        pods = {p["name"]: np.array(p["center"]) for p in self.hp["pods"]}
        axis = np.array([0.0, self.axis_y()])
        for pod in POD_NAMES:
            arm, sign = parts[f"arm_{pod}"] - np.array([0.0, axis[1], 0.0]), np.sign(pods[pod][:2] - axis)
            # Every sample of an arm outside the cabin band is on its pod's side of both centre
            # planes (the deck reaches the centre line and the upper brace dips under the pods'
            # centre line by the fuselage's shoulder), from the fuselage's flank to the claw tips ...
            outside = np.abs(arm[:, 0]) > 2.0
            self.assertTrue(np.all(arm[outside, :2] * sign > 0.0), pod)
            self.assertLess(float(np.abs(arm[:, 0]).min()), 1.7, pod)
            self.assertGreater(
                float(np.abs(arm[:, 0]).max()), abs(pods[pod][0]) + 1.5, pod
            )
            # ... and its centroid lies between the cabin and the pod.
            offset = np.array(chunks[f"arm_{pod}"]["offset"])[:2] - axis
            self.assertTrue(np.all(offset * sign > 0.0), pod)
            self.assertTrue(np.all(np.abs(offset) < np.abs(pods[pod][:2] - axis)), pod)
        for right, left in (("ur", "ul"), ("lr", "ll")):
            self.assertEqual(len(parts[f"arm_{right}"]), len(parts[f"arm_{left}"]))
            np.testing.assert_allclose(
                chunks[f"arm_{left}"]["offset"], mirrored(chunks[f"arm_{right}"]["offset"], "x"), atol=SYM_TOL
            )

    def test_chunk_joints_are_where_each_part_meets_the_body(self) -> None:
        """Every chunk names its detachment point, in the body frame, beside its offset."""
        chunks = {c["name"]: c for c in self.hp["chunks"]}
        for entry in chunks.values():
            self.assertEqual(len(entry["joint"]), 3, entry["name"])
        # An arm leaves the fuselage at its flank, on its own side of both centre planes.
        axis = np.array([0.0, self.axis_y(), 0.0])
        pods = {p["name"]: np.array(p["center"]) for p in self.hp["pods"]}
        for pod in POD_NAMES:
            joint = np.array(chunks[f"arm_{pod}"]["joint"])
            self.assertAlmostEqual(abs(joint[0]), 1.0, delta=0.15, msg=pod)
            self.assertEqual(np.sign(joint[0]), np.sign(pods[pod][0]), pod)
            self.assertEqual(np.sign(joint[1] - axis[1]), np.sign(pods[pod][1] - axis[1]), pod)
            # Inside the fuselage's height, well inboard of the arm's own centroid.
            self.assertLess(abs(joint[0]), abs(chunks[f"arm_{pod}"]["offset"][0]))
        # The cabin leaves the body on the centre line, at the strut roots' middle.
        cabin = np.array(chunks["cabin"]["joint"])
        self.assertEqual(cabin[0], 0.0)
        arms = np.array([chunks[f"arm_{pod}"]["joint"] for pod in POD_NAMES])
        np.testing.assert_allclose(cabin[1:], arms[:, 1:].mean(axis=0), atol=SYM_TOL)
        for right, left in (("ur", "ul"), ("lr", "ll")):
            np.testing.assert_allclose(
                chunks[f"arm_{left}"]["joint"], mirrored(chunks[f"arm_{right}"]["joint"], "x"), atol=SYM_TOL
            )

    def test_chunk_objs_are_the_hull_split_by_chunk(self) -> None:
        vertices = []
        for entry in self.hp["chunks"]:
            obj = read_obj(self.dir_a / entry["obj"])
            self.assertGreater(len(obj.faces), 0, entry["name"])
            self.assertTrue(np.all(np.isfinite(obj.vertices)))
            self.assertLess(int(obj.faces.max()), len(obj.vertices))
            self.assertEqual(obj.mtllib, entry["obj"].replace(".obj", ".mtl"))
            chunk = self.chunk_xyz()[entry["name"]] - np.array(entry["offset"])
            lo, hi = obj.vertices.min(axis=0), obj.vertices.max(axis=0)
            self.assertTrue(
                np.all(chunk.min(axis=0) >= lo - 0.2)
                and np.all(chunk.max(axis=0) <= hi + 0.2),
                entry["name"],
            )
            vertices.append(obj.vertices + np.array(entry["offset"]))
        # Back at their offsets they are the hull's mesh: the same vertex count and bounds.
        body = np.concatenate(vertices)
        self.assertEqual(len(body), len(self.obj.vertices))
        np.testing.assert_allclose(
            body.min(axis=0), self.obj.vertices.min(axis=0), atol=0.01
        )
        np.testing.assert_allclose(
            body.max(axis=0), self.obj.vertices.max(axis=0), atol=0.01
        )
        cabin = read_obj(self.dir_a / "starfury_aurora_chunk_cabin.obj")
        self.assertIn("ef_canopy_glass", cabin.materials)
        arm = read_obj(self.dir_a / "starfury_aurora_chunk_arm_ur.obj")
        self.assertIn("ef_nozzle", arm.materials)
        self.assertNotIn("ef_canopy_glass", arm.materials)


class StarfuryNavLightTests(unittest.TestCase):
    """Running lights: read from a generated ``hardpoints.json``, never from typed-in positions."""

    @classmethod
    def setUpClass(cls) -> None:
        out = shared_build("starfury_aurora", ship.build).out_dir
        cls.hp = json.loads((out / ship.HARDPOINTS_NAME).read_text(encoding="utf-8"))
        cls.nav = cls.hp["nav_lights"]
        cls.pods = {pod["name"]: pod for pod in cls.hp["pods"]}

    def test_port_is_the_ships_left_and_starboard_its_right(self) -> None:
        # -X is the ship's left (DamageZones: +X right, +Y up, -Z forward). Pod sides are the generator's own labels.
        self.assertEqual(self.pods["ul"]["side"], "left")
        self.assertEqual(self.pods["ur"]["side"], "right")
        self.assertLess(self.nav["port"][0], -4.0, "port is on the left upper pod")
        self.assertGreater(self.nav["starboard"][0], 4.0, "starboard on the right one")
        self.assertEqual(self.nav["port"], [-self.nav["starboard"][0], *self.nav["starboard"][1:]], "a mirrored pair")

    def test_the_side_lights_sit_on_the_upper_arms_clear_of_the_hull(self) -> None:
        for key, pod in (("port", "ul"), ("starboard", "ur")):
            centre = self.pods[pod]["center"]
            self.assertGreater(self.nav[key][1], centre[1], f"{key}: above the upper pod, where a claw cannot hide it")
            self.assertLess(abs(self.nav[key][0] - centre[0]), 1.0, f"{key}: on the pod, not floating off it")
            self.assertLess(self.nav[key][1] - centre[1], 2.0, f"{key}: on the pod, not floating over it")

    def test_the_side_lights_are_clear_of_the_nozzles_and_their_jets_and_seen_from_around(self) -> None:
        obj = read_obj(shared_build("starfury_aurora", ship.build).out_dir / ship.OBJ_NAME)
        hull = obj.vertices[obj.faces]
        for key, out in (("port", -1.0), ("starboard", 1.0)):
            lamp = np.array(self.nav[key])
            for r in self.hp["rcs"]:
                along = float((lamp - r["position"]) @ np.array(r["exhaust"]))
                across = float(np.linalg.norm(lamp - r["position"] - along * np.array(r["exhaust"])))
                self.assertTrue(along < 0.0 and across > 0.9 or across > 1.0, f"{key}: beside {r['name']}'s jet")
            seen_from = np.array([(0.0, 0.0, -1.0), (0.0, 0.0, 1.0), (out, 0.0, 0.0), (0.0, 1.0, 0.0)])
            distance, _ = first_hit(lamp, seen_from, hull)
            self.assertFalse(np.isfinite(distance).any(), f"{key}: seen from ahead, astern, outboard and above")

    def test_the_top_light_is_behind_the_canopy_on_the_centre_line(self) -> None:
        top, eye = self.nav["top"], self.hp["cockpit_camera"]["position"]
        self.assertEqual(top[0], 0.0)
        self.assertGreater(top[1], eye[1], "above the pilot")
        self.assertGreater(top[2], eye[2], "behind the pilot: +Z is aft")
        self.assertGreater(top[1], 1.4, "clear of the struts' root, the highest hull on the centre line")

    def test_the_top_lamp_stands_over_the_cabin_top_and_reaches_it(self) -> None:
        lamp, top = self.nav["top_lamp"], self.nav["top"]
        self.assertEqual(lamp[0], 0.0)
        self.assertGreater(lamp[1], top[1], "it shines down on the section")
        self.assertGreater(self.nav["top_lamp_range_m"], lamp[1] - top[1], "the section is within its range")

    def test_the_cabin_glow_is_in_the_cockpit(self) -> None:
        cabin, eye = self.nav["cabin"], self.hp["cockpit_camera"]["position"]
        self.assertEqual(cabin, eye)
        self.assertLess(self.nav["cabin_range_m"], 3.0, "it stays in the cabin section: the arms are outside it")


if __name__ == "__main__":
    unittest.main()
