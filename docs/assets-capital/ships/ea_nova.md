# `ea_nova` (M10-T167)

The Earth Alliance Nova-class dreadnought at **1 455 m** (Q188), drawn from its older source model's own shape (the STL path,
`docs/research/stl-as-the-model.md`), with 18 gun pairs the model does not have (Q189, Q190). A capital by its budget class. The plan
and the decisions are in `docs/milestones/m10/T167.md`, the shape in `docs/design-references.md` ("EA Nova-class dreadnought"). It
replaces the M10-T23 and T67 build, which blended two models in the Omega's parts. Earth Alliance and the renegades (their red X
marks, as the Omega's).

| What | Where |
|---|---|
| Generator | `tools/procgen/assets/ea_nova.py` (`GENERATOR_VERSION` 4; option `lightness`: `a2`, the default, `a` and `today`) |
| The model in the ship frame, its round parts given more sides | `tools/procgen/parts/ea_nova_source.py`, on `tools/procgen/core/stl_clean.py` and `core/curved_refine.py` |
| Sections, engines, the chin's retro plates, lights, collision | `tools/procgen/parts/ea_nova_hull.py` |
| The gun pairs, their carriages and the turning pairs' rigs | `tools/procgen/parts/ea_nova_guns.py` |
| Name, emblem and their flood lamps | `tools/procgen/parts/ea_nova_marks.py` |
| Colors and finish | `tools/procgen/styles/ea_nova.py` |
| Measured table and its script | `tools/procgen/parts/ea_nova_data/shells.json`, `tools/refview/ea_nova_measure.py` |
| Source model (Git LFS; credit in `docs/third-party.md`) | `assets/source/ea_nova/EA_Nova_class_destroyer.stl` |
| Tests | `tools/procgen/tests/test_ea_nova.py`, `tests/integration/test_ea_nova.gd` |

### Measurements

| | |
|---|---|
| Length, span, height | 1 455, 275.4, 432.1 m |
| Triangles (capital budget 100 000) | 73 941 without the turning pairs; the swivel pair's rig 1 828, the interceptor pair's 1 840, the hangar pair's 2 512 |
| Atlas | 4 096 px, 68 cm a texel, 60 % filled; color and glow maps BC7 |
| Textures, high and low set | 67 and 27 MB by the manifest |
| Collision shapes | 252 in ten sections (at most 60 a section), 7 more on each swivel or interceptor pair and 2 on each hangar pair; covered 1.0 at 1.5 m, within reach 1.0 at 9 m |
| Build | about 19 minutes and 6 GB on the older development machine; its tests take about 12 minutes there |

The source model maps `--right=-x --up=+z --aft=+y`. Outline against it: IoU **0.997** top, **0.995** side, **0.997** front. The hull
is one piece with no flicker or bleed by its own test.

### What is drawn and how

The model's 1 154 shells are drawn where it has them, but for two nothing can see; none is mirrored, since the bow's two sides differ.
Eight shells the model leaves open where the hole shows (the wedge blocks by the brackets, the hangar's finned fittings; `ea_nova_source.OPEN`) are filled
(`core/shell_close.py`).
Faces of two shells in one plane are set a little apart, a few small parts that hang free are seated, and the round parts (canisters,
tanks, booms, domes, the engine bells) get more sides; every other corner stays the model's. Added: a plate with three nozzle rings
in each of the chin's two retro ovals, a dark engine mouth in each of the four bells (the light of thrust is the game's, `CapitalPlumes`), the name and the emblem on
the bow's plates with their flood lamps, and the gun pairs.

**Guns (Q189, Q190):** one gun model, a single 69 m barrel 14.4 m across in a faceted housing on a mast, **120 m** from muzzle to tail
(the barrel as the references have it, the housing as short as the show's, in two blocks round a narrower neck with a band round the fore one), always in pairs side by side, 20 m apart and 39 m wide.
Eighteen pairs, nine a side, at the gun sheet's places (`reports/M10-T167/guns.jpg`, option B): fixed ones ahead on the command
block's flanks and the wing blocks; swivel pairs on the fore and aft brackets and interceptor pairs on the mid ones, which turn on the bracket's plate
through 180 degrees on the outboard side and tilt from a little below level up to 45 degrees away from it, about a pin at the housing's back; and the hangar
block's pairs (one a side), their own model of two barrels one above the other in an open frame, hinged at the back to turn level
through 180 degrees.

**The swivel pairs' dip (Q537).** They may dip 5 degrees; their stand has room for 1. At 1.5 the housings touch the ring they turn on, at every
bearing and on all eight pairs, while the hull and the base are clear down to 3 (`SWIVEL_DIP_DEG`). At the 2.8 km at which capitals fight, 1 degree
lowers a shot by 49 m, enough to hit a ship level with the Nova. The hangar pairs hinge on upright pins and stay level.

**The interceptors' stand (Q206, Q208, Q209).** The interceptor pairs dip below level to meet fire from a ship at their own height, so their
round base is 23 m wide, not the swivel pairs' 39 m, and the guns stand 2 m higher, on a crossbeam behind the turning ring (`STANDS`).
They dip 10 degrees from 8 to 155 degrees off the bow and less ahead and astern, where the hull is in the way (`FLOOR_DEG`): 5 degrees
dead ahead, 2.5 dead astern. `tools/refview/dip_sweep.py` measures it: 1 m or more to the hull and to the pair's own base at every bearing.
Without the 2 m the bracket's own plate stops them at 7 to 8.5 degrees.

Sweeps of the generator's own meshes (stepped 3 degrees, every 5 degrees of tilt, 0.5 m clear) find no pose of a swivel or hangar
pair inside its limits that touches the hull. Of a mid pair and the aft pair beside it, only one at a time turns past abeam toward the
other, which keeps 100 degrees away; within 40 degrees of its neighbor's direction the turning pair tilts 30 degrees or more (the
neighbor rule, `arc.neighbor`). None of 600 random legal poses touches; without the rule, about one in six does.

### Hardpoints

The capital contract (`docs/assets-capital/shared.md`), the counts `data/capitals/loadouts.json`'s. No beams (Q71).

| Weapon | Mounts | Where | Swing |
|---|---|---|---|
| `ea_pulse_cannon_fixed` | `pulse_bow`, `pulse_wing`, `_r` and `_l` | the command block's flanks (muzzles 45 m past the bow), the wing blocks | none: straight ahead, the shots crossing |
| `ea_pulse_cannon_swivel` | `pulse_hangar_r`, `_l` | the hangar block's flanks, just ahead of the middle | turns level, 180 degrees outboard |
| `ea_pulse_cannon_swivel` | `pulse_fore_top`, `pulse_fore_low`, `_r` and `_l` | the fore brackets; at rest they face ahead | 180 degrees outboard, 1 below level to 45 of tilt |
| `ea_pulse_cannon_swivel` | `pulse_aft_top`, `pulse_aft_low`, `_r` and `_l` | the aft brackets; at rest they face astern | 180 degrees outboard, 1 below level to 45 of tilt |
| `ea_interceptor_pod` | `interceptor_mid_top`, `interceptor_mid_low`, `_r` and `_l` | the mid brackets; at rest they face ahead | 180 degrees outboard, 10 below level (less ahead and astern) to 45 of tilt |

- **The fixed pairs** turn their shots side to side to cross at the target's range (`docs/architecture/capital-ships/weapons.md`
  §22.7, "Locked ahead"), no nearer than 1 152 m ahead of the body's origin, 474 m past the bow (5.9 to
  7.1 degrees in): there the wing blocks' shots, thrown 1.5 degrees wide, just clear the hull.
- **The turning pairs** follow their mounts' `arc` in play (`docs/architecture/capital-ships/turning-guns.md` §22.17): the hull has only
  their bases and frames, and each pair is a model of its own with a moving body, collision and picture. An interceptor pair cannot meet
  a shot that comes in steeper than its 45 degrees of tilt, or from further below its bracket than it dips. The hull's far mesh does not have them.
- `seats[]`: one on each pair. `engines[]`: the four bells, a quarter of the thrust each. `lights[]`: the bay's light, the
  navigation lights on the flanks, roof, keel, bow and stern, the name's two floods, and 13 `tip` points (`CapitalTipLights`) where the references light a
  tip: red on the four masts, the boom, the long roof aerial and the three keel aerials, pale on the four probes round the bay. `bays[]`: the launch bay facing the bow, `craft` `starfury_ally`, `capacity` 24 (Q71, Q73).
  `jump_point`: none of its own; it uses gates and other ships' points (Q171).

### Sections

Ten, each one break-up chunk: `bow`, `bridge`, `fuel` (the tanks and the chin's retro ovals), `spine_fore`, `hangar`, `spine_mid`,
`spine_aft`, `reactor` (the engine housing), `engine_r` and `engine_l`. The hangar's mouth, its berths and the launch path ahead are
checked at 1 455 m.

### Surface (Q193): today's warm grey, half a step lighter

| Part | Paint |
|---|---|
| plates (look `a2`) | today's grey-brown taken half of look A's step toward the Omega's grey, its warm hue kept; worn plates of two tones, each plate its own |
| canisters | red #8D1913 with a metal's finish, each in a dark square seat, light frames #85837C painted on the wall between the seats |
| nacelle bands, the tank's ring | red #6C1712, the bells' inner red #7A1814 |
| the chin's trim, the hangar barrels' band | yellow #9A8420 |
| retro ovals | walls #26272A, plate #5A5C5F with grey rings #8E9092 and dark holes #141416, faintly lit |
| guns | the hull's paint on their housings, black bores |
| engines | dark; blue-white under thrust, drawn by the game (`CapitalPlumes`) |

- **Finish:** the hull band material's clear coat, a quarter of it on the Nova (`src/rendering/hull_edge_band_material.gd` takes a
  surface's own share since this ship and the Vorchan).
- **Markings:** the name and the Earth Alliance emblem on the bow, lit by a flood lamp 20 m out on an arm over each name, whose light falls on the plate, the name's board and the emblem; the hull letter as the Omega's
  (`HullMarks`).

### In the game

`assets/ships/ea_nova.tres`, catalogue `ea_nova`, capital class `dreadnought` (heard 100 km out; gates and other ships' points
only, Q171), 45 000 hull points (T90). `CapitalShip` builds it; destroyed, it leaves play through the destruction director.
`capital spawn ea_nova` names it from the list (`EAS Schwarzkopf`, `EAS Nimitz`, ...).

**Handling:** by its size, 7 m/s2 ahead on four mains and 3.2 to the side
(`data/capitals/handling.json`). It turns at up to 18 degrees a second, a half turn from rest to rest in 13.7 s, and brakes on
its two retro ovals, which give three fifths of full ahead together (Q731). Flown in `tests/integration/test_capital_handling.gd` and `test_warship_turns.gd`.
