# `shadow_battlecrab`, `shadow_battlecrab_1500` and `shadow_battlecrab_2000` (M10-T35)

The Shadows' battlecrab at **1 000 m**, **1 500 m** and **2 000 m** across its limbs: one shape at three sizes (Q223). The shape
is measured from the source model and built again as one smooth body with 20 round limbs; the skin is a shader of its own.
The decisions are Q223 (the setup answers), Q232 and Q302 (the look), and Q224 (the jump point weapon, M10-T185).

| What | Where |
|---|---|
| Generator of all three | `tools/procgen/assets/shadow_battlecrab.py` (`GENERATOR_VERSION` 1; options `cell_m`, `body_triangles`) |
| Sections, hardpoints, the body's field and its collars | `tools/procgen/parts/shadow_battlecrab_hull.py` |
| The body: the model's middle as one closed, softened field | `tools/procgen/parts/shadow_battlecrab_body.py` |
| The limbs: round skins, rounded tips, collision | `tools/procgen/parts/shadow_battlecrab_limbs.py` |
| The body's collision | `tools/procgen/parts/shadow_battlecrab_collision.py` |
| The skin's numbers | `tools/procgen/styles/shadow_battlecrab.py` (the manifest's `shadow_skin` entry) |
| The skin's shaders | `assets/shaders/hull_shadow_skin.gdshaderinc`, `hull_shadow_skin.gdshader`, `hull_shadow_skin_phase.gdshader` |
| Measured table and its script | `tools/procgen/parts/shadow_battlecrab_data/limbs.json`, `tools/refview/battlecrab_measure.py` |
| Score, gun sheet, look sheet shots | `tools/refview/battlecrab_score.py`, `tools/refview/battlecrab_beams.py`, `scripts/shadow_battlecrab_sheet_node.gd` |
| The skin in the game: its material from the manifest, `vein_glow` and `phase` per ship | `src/rendering/shadow_skin_material.gd` (`ShadowSkinMaterial`) |
| Source model (Git LFS; "VGer", CC BY-SA; credit in `docs/third-party.md`) | `assets/source/shadow_battlecrab/Shadow_Battlecrab_3_sizes.stl` |
| Tests | `tools/procgen/tests/test_shadow_battlecrab.py`, `tests/integration/test_shadow_battlecrab.gd`, `tests/unit/test_shadow_skin_material.gd` |

### Measurements

| | 1 000 m | 1 500 m | 2 000 m |
|---|---|---|---|
| Span, length, height | 996, 426, 205 m | 1 494, 639, 308 m | 1 993, 852, 410 m |
| Triangles (capital budget 100 000) | 78 752 | the same | the same |
| Far mesh | 3 000 triangles, from 3.4 km; outline 0.97, 0.97, 0.98 | from 5.0 km | from 6.7 km |
| Atlas | 2 048 px (one black and the bake's shading; the pattern is the shader's) | the same | the same |
| Textures, high and low set | 13.3 and 3.3 MB | the same | the same |
| Collision shapes | 142 (crown 42, core 56, limbs 44) | the same | the same |
| Collision's worst stand-off from the skin | 5.8 m | 8.7 m | 11.5 m |
| Hull points (Q232) | 52 000 | 61 000 | 79 000 |
| Build | about 10 min, 5.2 GB | the same | the same |

Frame: x starboard, y up, z aft; the authored frame's z is 0 at the foremost tip and its y 0 at the middle of the model's
box. The body's origin in the game is the centroid (`centroid_offset` 0, 56.9, 316.1 m at 1 000 m). The source model maps
`--right=+x --up=+z --aft=-y`. The size named is the span: bow to stern is 0.427 of it.

### The limbs (starboard; port mirrors x; authored frame, 1 000 m)

| Limb | What | Length (m) | Shoulder, inside the body (x, y, z) | Tip (x, y, z) | Shoulder half sizes (m) | Mid half sizes (m) | Tip half sizes (m) | Collision hulls | Section |
|---|---|---|---|---|---|---|---|---|---|
| 1 | crossbar arm | 350 | 112, 87, 404 | 462, 87, 400 | 16.3 x 9.7 | 9.7 x 6.1 | 4.74 x 4.28 | 1 | `spines_r` |
| 2 | long forward spine | 398 | 68, 86, 310 | 318, 77, 0 | 10.9 x 9.8 | 5.8 x 5.4 | 0.95 x 0.56 | 1 | `spines_r` |
| 3 | forward spine | 258 | 71, 87, 262 | 164, 87, 22 | 9.1 x 5.6 | 4.8 x 3.4 | 1.12 x 1.03 | 1 | `spines_r` |
| 4 | short side spine | 194 | 110, 87, 370 | 263, 79, 253 | 16.0 x 9.4 | 7.5 x 5.9 | 3.23 x 2.57 | 1 | `spines_r` |
| 5 | long curved arm | 466 | 74, 53, 395 | 498, -88, 315 | 17.8 x 15.0 | 6.4 x 6.0 | 3.37 x 3.33 | 5 | `arm_r` |
| 6 | forward spine | 286 | 63, 52, 323 | 187, 13, 73 | 10.5 x 9.1 | 5.0 x 4.5 | 0.93 x 0.88 | 3 | `claws_r` |
| 7 | forward spine | 206 | 70, 51, 271 | 114, 18, 73 | 8.3 x 5.5 | 3.5 x 2.7 | 1.10 x 0.66 | 2 | `claws_r` |
| 8 | leg | 218 | 88, 51, 367 | 240, -8, 241 | 12.4 x 10.1 | 7.1 x 5.4 | 2.47 x 1.88 | 5 | `legs_r` |
| 9 | leg | 122 | 90, 28, 306 | 146, -26, 212 | 7.3 x 4.4 | 4.5 x 3.0 | 1.37 x 1.14 | 1 | `legs_r` |
| 10 | lowest leg | 246 | 65, 28, 367 | 216, -101, 228 | 9.9 x 8.3 | 4.9 x 3.6 | 3.31 x 1.94 | 2 | `legs_r` |

Each limb's center line and its two half sizes are read from the model every 4 m, tip to shoulder (`battlecrab_measure.walk`).
The model's limbs are eight-sided and end in a flat cut; the build's are round (16 sides, with the swept surface's own normals)
and end in half an ellipsoid two tip half sizes long that stops where the model's limb does: rounded off, never cut flat and
never a needle (Q223). The limbs never move.

### The body

The model's middle is two shells with a slit between them and stubs where the limbs start. The build makes one body of it: the
shells are filled on a 1 m grid, closed over 11 m (which fills every slit up to 22 m wide), softened, and meshed at 1.5 m to
52 000 triangles in two damage sections, `crown` above y 70.5 and `core` below. Where a limb leaves, the body carries the
limb's exact section as a collar and the limb's skin starts buried in it, so the hull is one piece (no part further than 5 cm
from the rest). Outboard of the handover the collar sinks into the limb over most of a half size (`SINKS`) and its normals are
those of a limb that goes on (`shading_field`), so no edge of it rings the limb.

### Hardpoints (authored frame, 1 000 m)

| Name | Kind | Where | Rest direction | Notes |
|---|---|---|---|---|
| `beam_a` | beam | 0, 66.0, 283.3: 15 m ahead of the skin of the body's front, on the middle line | ahead | asks for 175 degrees each way; 9 m aperture |
| `beam_b` | beam | 0, 20.9, 330.0: on the skin of the underside's middle (0.4 m off it) | down | the same |
| `collapse_ball` | mark, role `muzzle` | 0, 94.0, 257.7: 26 m off the crown's front edge | ahead | where the jump point weapon's ball forms (15 m radius); 38 m from `beam_a`, a place of its own |
| `fighter_0..2_r`, `_l` | mark, role `fighter_exit` | x 30, 30, 60; z 300, 335, 362; on the underside's skin | down | the fighters pass out through the skin and are taken back in; no bay, door or hatch |

No engine, no light, no jump point: the ship is gravitic, dark, and leaves by fading (`phase`).

Mouth A's beam starts ahead of the skin on purpose (Q232), in the glow at its mouth (the show's still 02 has a ball of light
there): it sits in a notch of the body's front, and from the skin itself the body takes most of its swing.
`beam_checks.KNOWN_M` lists it with that reason; mouth B keeps to the skin.

**What the hull leaves of the beams' swing** (`battlecrab_beams`, rays against the drawn hull):

| Mouth | Free share of its 175 degree swing | Clear all round to | From the skin itself, it was |
|---|---|---|---|
| A, 15 m ahead of the skin | 39.5 % | 31 degrees off straight ahead | 21.8 % |
| B, on the skin (rays every 5 degrees) | 44 % | 70 degrees off straight down | the same |

The body, not the limbs, is what stands in the way (the limbs take under 1.5 % each mouth). Between them the two mouths
cover ahead and below; nothing above or behind, so the ship has to turn.

### Collision

The limbs carry hulls along their length (one for a straight spine, up to five for the bent ones; 44 on both sides); the body's
hulls end where those begin, short of the drawn collars' ends. The
body is hollow between its lobes, above all on the underside, so its hulls are cut where a hull would stand off the skin
and joined again where the body is solid (`shadow_battlecrab_collision`): a few big hulls in the middle, small ones round
the hollows, the port side the mirror of the starboard. What a tolerance costs, in hulls for the body:

| The body's hulls may stand off | 12 m | 10 m | 8 m | 6 m (built) |
|---|---|---|---|---|
| Body hulls | 22 | 34 | 65 | 98 |
| With the limbs' 44 | 66 | 78 | 109 | 142 |

Before, 44 body hulls stood off up to 21 m (`core_00`). `BODY_TOLERANCE_M` in `shadow_battlecrab_hull.py` picks the row;
the fight bench has not been run with any of them.

### Sections

`crown` (bridge, 0.20), `core` (reactor, 0.28: its blast takes the whole ship, a placeholder energy until the hull's points
are set), and each side `spines` (limbs 1 to 4, 0.06), `arm` (limb 5, 0.05), `claws` (limbs 6 and 7, 0.05), `legs` (limbs 8
to 10, 0.10). The ship never breaks into hulks (Q223): the sections are for damage only.

### Skin

Black, drawn by the shader in the hull's own space: no texel, no seam, no repeat. At rest it is wet hide (Q302): glossy
plates in a matte net, never mirrors, and nothing on it glows.

| | |
|---|---|
| Plates (the cells) | black, domed a little and leaning a little. Two lobes of shine light them in bands that follow the body: a broad one (roughness 0.45) and the film's tighter, wet one (0.2), the film thin in patches of 11 m |
| Net | the borders between the plates, a matte cool gray (0.0083, 0.0086, 0.0125) with a fifth of the shine: dark inside a highlight, fainter than any vein but lighter than the plates outside it |
| Highlights | bent under `shine_limit`, so none goes white; slow swells of the flesh (15 m) break them up |
| Color | the shine is neutral, a shade cool, so it is not warmer than the star that lights it; the violet of the stills is the beam's light |
| Fill light | the skin takes a fifth of the scene's fill light |
| Cell size | 5 m on the body's middle, then 3.4, 2.3 and 1.6 m outward along the limbs, each size passing softly into the next. The same in meters on all three hulls |
| Far | the net's paint fades from about 300 m (limbs) to 1.5 km (body), so the far hull is black; slopes too small to draw widen the shine (no crawl, no sparkle) |
| `vein_glow` | per ship, 0 at rest to 1 firing: a coarser net (22 m meshes) of thick, smoky, broken veins lights up pale violet over the body, strongest within 170 m of `collapse_ball`, gone a short way up the limbs, which keep a thin rim of light (`JumpCollapser` drives it) |
| `phase` | per ship, 1 here to 0 gone: sideways ripples up to 18 m, the outline draws in, the limbs go from their tips and smooth 45 m wisps thin out to nothing (`hull_shadow_skin_phase.gdshader`) |

The limbs' roots stay solid at rest and while the weapon fires (Q223): nothing but `phase` makes any of the hull
transparent.

Measured on the look sheet's shots: 0.2 % of the pixels at 300 m and 50 m are brighter than 200 of 255 (0.7 to 1.1 % with the
mirrors before). Turning at 1.5 km, a lit patch jumps 3 % about its own course from frame to frame (7 % before).

### In the game

`assets/ships/shadow_battlecrab.tres`, `_1500` and `_2000`, catalog ids the same (class `destroyer`, the two larger ones
`dreadnought`). All three stand in the Shadows' row of `ship_showcase`, and free flight offers them. Sounds are the other
capitals' placeholders.

| | 1 000 m | 1 500 m | 2 000 m |
|---|---|---|---|
| Hull points (Q232) | 52 000 | 61 000 | 79 000 |
| Beams (`ancient_slicer`) | 2, each 875 points/s for 4 s every 10 s, to 8 km, times 1.2 | the same, times 1.4 | the same, times 1.6 |
| Turrets, interceptors, pulse, missiles, mines, stealth | none | none | none |
| Shadow fighters, in waves of six through the six `fighter_exit` marks (`SkinBays`); one lost grows again in 5 minutes | 6 | 12 | 18 |
| Its handling against the White Star's, but for the larger two's turning (Q331) | 80 % | 73 % | 67 % |
| Drive, gravitic: ahead; back, sideways, and up | 24; 12 m/s2 | 22; 11 | 20; 10 |
| Top turn rate on every axis; a 180 deg turn by its AI | 48 deg/s (roll 72); 4.8 s | 42 (63); 5.3 s | 35 (52.5); 6.2 s |

The handling is one row a size in `data/capitals/handling.json`; `scripts/capital_handling.py` writes it into the `.tres`. The beams'
numbers are placeholders for the fight bench (M10-T90). Captains converge on a shared target and keep apart on the way
([§22.28](../../architecture/capital-ships/apart.md)): three abreast do not touch, 2 km or 1.3 km apart.

- **No engine:** its hardpoints name none, so the whole hull is one drive at its center of mass (`CapitalPropulsion`,
  [framework-hulls-damage.md](../../architecture/capital-ships/framework-hulls-damage.md)). It holds its bow while it slides or
  brakes, no hit takes its drive, and it slows only as its reactor fails. No plume and no lamp.
- **Beams:** an emitter that swings 175 degrees can point at its own ship, so it takes no target behind its hull and goes off
  when it sweeps onto it ([weapons.md](../../architecture/capital-ships/weapons.md)). With an enemy over its back neither mouth
  bears, and its brain turns it until one does.
- **It heals** and goes into **shock** when a section is lost (Q297, Q307, Q313): all three ids are in `healing.hulls` of
  `data/capitals/capitals.json`; shock goes by the faction.
- **Its end:** always destroyed, never a hulk (`never_hulk`), and nothing of it is left: its parts vanish inside the fireballs
  (`breakup.no_pieces`).
- **The veins are dark in play**, its beams firing or not. `ShadowSkinMaterial.set_vein_glow` lights them, for the jump point
  weapon's shot alone (Q224): up over 2 s with the ball, and faded 2 s after it is away.
- **It shoots down jump points**: a ball of energy from `collapse_ball` into an enemy's point or gate vortex, from 9 km or less
  ([vortex-traffic.md](../../architecture/world/vortex-traffic.md) §19.16, "Shot down from outside"; all three ids are in `jump_collapser.hulls`).
- **No jumpgate and no jump point** takes it: it fades out of normal space and into it
  ([phase-transit.md](../../architecture/capital-ships/phase-transit.md)).

### Scores (`battlecrab_score`, the 1 000 m build against the model)

| Check | Result | Bar | |
|---|---|---|---|
| Outline, top, side, front | 0.922, 0.904, 0.931 | 0.90 | pass |
| Length, width, height against the model | 0.997, 0.996, 0.992 | within 10 % | pass |
| Limb mid sections, all ten | 0.929 to 0.967 | 0.90 | pass |
| Limb tip sections: 1, 4, 5, 6, 8, 10 | 0.958, 0.934, 0.919, 0.909, 0.910, 0.931 | 0.90 | pass |
| Limb tip sections: 2, 3, 7, 9 | 0.889, 0.806, 0.842, 0.806 | 0.90 | **fail**, as meant |
| Body sections: z 300, z 320, z 345, x 0, x 60 | 0.757, 0.850, 0.895, 0.792, 0.804 | 0.90 | **fail**, as meant |
| The same sections, the share of the model's material the build holds | 0.995, 0.995, 0.995, 0.996, 0.999 | 0.90 | pass |
| The same, what the build adds, as a share of the model's | 0.314, 0.170, 0.112, 0.258, 0.243 | | the filled slits |
| Depth, missing and extra: top, under, front, side | 0.017 / 0.055, 0.020 / 0.093, 0.027 / 0.227, 0.056 / 0.183 | | the extra is the filled slits |
| One hull, bleed, flicker | one piece, 0, 0 | | pass |
| Far mesh outline, top, side, front | 0.970, 0.962, 0.973 | | |
| Collision | covers all; worst gap 1.2 m; worst stand-off 5.8 m | 3 m, 8 m | pass |

The two failing rows are where the build leaves the model on purpose (Q223). The four tips are the thinnest (1 to 2 m
across, a handful of the section's 0.25 m pixels): the model ends them in a flat eight-sided cut and the build in a dome,
which the show's frames ask for (`references/show/m10/shadow_battlecrab/web_quadrant37_body_and_limbs.png`: the tips taper
and round off). The body sections fail because the model's body is two shells with slits between them and the build is one
body with them filled: scored for the material the build holds of the model's, they pass, so a real loss would show. The controls hold: against the body a box scores 0.009, a stack of boxes 0.062, a slab 0.039 and the
build 0.634 (bar 0.6); against limb 5 the build scores 0.894 and a box 0.003; a limb moved 5 m off is found as floating.
