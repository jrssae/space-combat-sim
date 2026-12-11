"""The Omega's fidelity check against its reference (M10-T68; docs/agent-workflow.md, "STL fidelity"): the Agamemnon model (Chris Kuhn's,
Creative Commons per the maintainer), the source of truth for the Omega class since the maintainer's round 4 (Q103; the four-part
print kit of Q63, ``tools/refview/kits/ea_omega.json``, stays a secondary reference). Its triangles in the ship's frame at
1 714.3 m, the rotating section's arms up and down, are at ``references/Agamemnon_B5_FBX/agamemnon_ship_frame.npy`` (gitignored,
like the model; never copied into the game).

Frame: the generator's (x to starboard, y up from the spine's axis, z aft from the probe's tip). A window is (u0, u1, v0, v1) in the
plane's (u, v). Most planes compare outlines (each row filled between its outermost edges): the Agamemnon's faces carry greebles
the build's plating paints. The housing's first plane fills its rings as they are (its ribs stand between open bays).

The launch bay runs back to its wall at 413 m in both the Agamemnon and the build; the face's sweeps and depth map close both halls
there (:data:`BAY_PLUG`, added to both meshes), so a sweep reads the hall as the open bay it is.
"""

from __future__ import annotations

from tools.refview.sections import SectionPlane

REFERENCE = "Agamemnon_B5_FBX/agamemnon_ship_frame.npy"  # under references/
SPINE = (-80.0, 80.0, -75.0, 75.0)
ARM_TOP, ARM_LOW = (-115.0, 115.0, 75.0, 320.0), (-115.0, 115.0, -320.0, -75.0)
BOW = (-110.0, 110.0, -200.0, 105.0)


def _z(name: str, z: float, window: tuple[float, float, float, float], **kw: object) -> SectionPlane:
    return SectionPlane(f"{name}_z{z:.0f}", 2, z, window, **kw)


PLANES: dict[str, list[SectionPlane]] = {
    "bow_face": [_z("face", z, BOW, outline=True) for z in (190.0, 210.0)],
    "bow_block": [_z("bow_block", z, BOW, outline=True) for z in (255.0, 285.0)],
    # The bay: its frame at the face, and its hall as the bow sees it.
    "fore_bay": [_z("bay_frame", 191.0, (-50.0, 50.0, -30.0, 25.0), outline=True), _z("bay", 240.0, (-50.0, 50.0, -30.0, 30.0), outline=True)],
    "tankage": [_z("tank_r", 250.0, (0.0, 70.0, -150.0, -28.0), outline=True)],
    "retro_thrusters": [_z("retro_r", z, (5.0, 35.0, -130.0, -60.0), outline=True) for z in (190.0, 200.0)],
    "command_section": [_z("command", z, (-80.0, 80.0, -75.0, 100.0), outline=True) for z in (300.0, 340.0)],
    "forward_spine": [_z("spine_fore", z, SPINE, outline=True) for z in (380.0, 423.0, 470.0)],
    "collars": [_z("collar", z, (-100.0, 100.0, -100.0, 100.0)) for z in (525.0, 895.0)],
    "drum_arms": [*(_z("arm_top", z, ARM_TOP, outline=True) for z in (620.0, 717.0, 820.0)),
                  *(_z("arm_low", z, ARM_LOW, outline=True) for z in (620.0, 717.0, 820.0))],
    "drum_hub": [_z("hub", z, (-80.0, 80.0, -75.0, 75.0), outline=True) for z in (620.0, 717.0, 820.0)],
    "aft_spine": [_z("spine_aft", z, SPINE, outline=True) for z in (950.0, 1010.0, 1060.0, 1100.0, 1142.0, 1180.0, 1225.0)],
    "engine_housing": [_z("housing", 1260.0, (-120.0, 120.0, -120.0, 120.0)),
                       *(_z("housing", z, (-120.0, 120.0, -120.0, 120.0), outline=True) for z in (1320.0, 1380.0))],
    "engines": [_z("engines", z, (-115.0, 115.0, -115.0, 115.0), outline=True) for z in (1440.0, 1480.0, 1540.0, 1600.0, 1640.0)],
}
# Planes a part may fail, each with its reason (put to the maintainer with the round-4 look sheet, M10-T68).
EXEMPT: dict[str, str] = {
    "bay_z240": "the Agamemnon's bay holds decks across its hall; the build keeps its hall open for its 32 Starfuries to launch",
}

# The bow face (T66's sweeps, as the Nova's): cuts every ``step`` metres across ``span``, in ``window`` (None: both meshes), and the
# front depth map over FACE_BOX. The z sweep starts at the bay's frame (ahead of it stands only the probe); the x cuts are scored by
# face depth (each line filled from its first surface aft), the z and y cuts by outline.
FACE_SWEEPS: dict[str, tuple[tuple[float, float], float, tuple[float, float, float, float] | None]] = {
    "z": ((182.0, 450.0), 4.0, None),
    "x": ((-70.0, 70.0), 5.0, (150.0, 380.0, -200.0, 105.0)),
    "y": ((-190.0, 100.0), 5.0, (-75.0, 75.0, 150.0, 380.0)),
}
FACE_BY_DEPTH = {"z": False, "x": True, "y": False}
FACE_BOX = (-75.0, 75.0, -195.0, 100.0, 150.0, 450.0)
BAY_PLUG = ((-35.0, -18.0, 413.0), (35.0, 18.0, 417.0))  # across both halls at their back wall, for the face's scores
# The floors the face holds against the Agamemnon (the maintainer's bar is 0.90 a slice; under it: the bay's decks, the
# greebles on every face and the turret mounts' fittings, docs/assets-capital.md): each sweep's mean IoU, and the depth map's
# share within 2 m and its mean difference (m).
FACE_MEAN_IOU = {"z": 0.91, "x": 0.75, "y": 0.91}
FACE_DEPTH = {"within_tolerance": 0.38, "mean_abs_depth_diff_m": 18.0}

__all__ = ["BAY_PLUG", "EXEMPT", "FACE_BOX", "FACE_BY_DEPTH", "FACE_DEPTH", "FACE_MEAN_IOU", "FACE_SWEEPS", "PLANES", "REFERENCE"]
