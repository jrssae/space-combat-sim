# `ea_hyperion` (M10-T22)

The Earth Alliance Hyperion-class heavy cruiser at **1 188 m** (Q213), measured off a print miniature and drawn after the show's pictures.
A capital by its budget class. Earth Alliance and the renegades (their red X marks, as the Omega's). The decisions are Q213, Q216, Q221, Q252
and Q253 (`docs/milestones/m10/decisions.md`), the task's notes `docs/milestones/m10/T22.md`, the shape `docs/design-references.md`
("EA Hyperion-class heavy cruiser").

| What | Where |
|---|---|
| Generator | `tools/procgen/assets/ea_hyperion.py` (`GENERATOR_VERSION` 4; one look, `a`): the guns' places, the damage sections |
| The structure's index | `tools/procgen/parts/ea_hyperion.py` |
| Sizes, and which picture overrules the model where | `tools/procgen/parts/ea_hyperion_dims.py` |
| Nose, forward hull, deck, keel pod, chin array, side wings | `tools/procgen/parts/ea_hyperion_fore.py` |
| Tower, fin, docking port, crown, the drums under the tower | `tools/procgen/parts/ea_hyperion_tower.py` |
| Spine, truss, hangar bump and bays, module, tanks, engines | `tools/procgen/parts/ea_hyperion_aft.py` |
| Dome turrets, roof cannons, beam emitters, torpedo covers | `tools/procgen/parts/ea_hyperion_guns.py` |
| Name, number, emblem, X marks, lamps and floods | `tools/procgen/parts/ea_hyperion_marks.py` |
| Rounded shells and small fittings any hull may use | `tools/procgen/parts/capital_lofts.py` |
| Colors and finish; the sheet-metal panels | `tools/procgen/styles/ea_hyperion.py`, `styles/panel_skin.py` |
| Measured table and its script | `tools/procgen/parts/ea_hyperion_data/stations.json`, `tools/refview/ea_hyperion_measure.py` |
| Reference model (not in the repository; credit in `docs/third-party.md`) | `references/EA Hyperion Class Heavy Cruiser.stl` |
| Tests | `tools/procgen/tests/test_ea_hyperion.py`, `test_panel_skin.py`, `tests/integration/test_ea_hyperion.gd` |

### Measurements

| | |
|---|---|
| Length, span, height | 1 188, 307.8, 340.6 m (the height with the aerials) |
| Triangles (capital budget 100 000) | 62 970 |
| Atlas | 4 096 px, 39 cm a texel, 71 % filled |
| Textures, high and low set | 67 and 27 MB by the manifest |
| Far mesh | 3 174 triangles from 9.4 km; outline 0.959 top, 0.958 side, 0.994 front |
| Collision shapes | 438 in eleven sections (at most 64 a section); covered 1.0 at 1.5 m, within reach 1.0 at 4 m |
| Build | about 3.5 minutes on an Apple laptop |

### Two sources: the model's shape, the show's details

The model maps `--right=+x --up=+z --aft=-y`. It is a print miniature that leans about 4 m to one side, so every half width is the mean of
its two sides and the hull is symmetric but for the two antenna arrays, the nose's fittings and the running lights. Its rods and bells are longer than the show's; the
table is in the ship's frame, where the body fills what the show's shorter ones leave. Where a picture of the show clearly differs from the
model, the picture wins, and the size stands in `ea_hyperion_dims.py` beside the picture's name, read with a camera fitted on the model. The
official ship guide's views are for looking at only: no size comes from them (Q221).

**Sections against the model** (`ea_hyperion_fidelity.py`, the test's floor 0.90): 26 planes over the forward hull, deck, tower, side wings,
spine, module and engine block. Eight are waived, each for the picture that overrules the model:

| Planes | What the show has |
|---|---|
| the forward hull at 99 and 158 m | a nose narrower at its face that widens faster, and the keel pod's open chin under it |
| the deck at 238 m | a rounder front than the model's square step |
| the spine at 608, 702 and 741 m | a light cover over a wider, deep dark beam, for the model's narrow bar |
| the engine block at 1 087 and 1 117 m | a deeper floor and round long edges; its width stays the model's |

### Hardpoints

The capital contract (`docs/assets-capital/shared.md`), the counts `data/capitals/loadouts.json`'s (Q216).

On each of the eight domes the hood turns all the way round and the twin barrels tilt, from 5 degrees below level (an interceptor's: level) to 85 above, and
rest 30 above it. They are models of their own by the dome's size, `ea_hyperion_dome_small`, `_deck`, and `_flank` (696 triangles each); the hull
holds the dome. No bearing or tilt brings a barrel into the hull.

| Weapon | Mounts | Where |
|---|---|---|
| `ea_plasma_heavy` | `plasma_heavy_r`, `_l` | two stacked barrels each in the well of the deck's slope, on a hinge: up and down only, from 4 degrees below level to 41 above (45 in all; any lower and the shot meets the front of the bow's roof), at rest 12 above; the ship turns to aim them. The cradle and barrels are a model of their own, `ea_hyperion_cannon`; the hull holds the cheeks |
| `ea_plasma_medium` | `plasma_flank_r`, `_l` | dome turrets on the forward hull's flanks |
| `ea_pulse_light` | `pulse_tower`, `pulse_deck`, `pulse_engines`, `pulse_keel` | dome turrets on the crown, the deck, the engine block and the aft drum under the tower |
| `ea_interceptor` | `interceptor_module`, `interceptor_keel` | dome turrets on the module and the fore drum under the tower |
| `ea_particle_cannon` | `particle_r`, `_l` | round lenses in the fronts of the stubby side wings; their lines swing in to cross at the target's range, at most parallel. The forward hull's flanks let them turn in 4.3 degrees, so they cross no nearer than about 800 m ahead of the rods' tips |
| `ea_torpedo` | `torpedo_1`, `torpedo_2`, `_r` and `_l` | four vertical tubes under round covers on the module's roof; their cone is 125 degrees round straight up, so they take a target at the ship's own height |

Her shots have their own colors (`shot_looks` in `data/capitals/loadouts.json`): the heavy and medium plasma a pale heart in a long
turquoise glow that lights the hull it leaves, the light pulse pale cream. The other Earth ships fire the same weapons in the usual orange.

- The nose's and the chin's rod arrays are antennas, straight ahead; they hold no weapon.
- `bays[]`: three single-Starfury bays in each flank of the hangar bump, each with a roll-up door 21.9 x 12.1 m (a 17.9 x 8.1 m Starfury with 2 m
  clear, whatever the hull's length) and a hall 15.5 m deep.
- `docking_ports[]`: one round port on the tower's aft face, no door. One shuttle at a time berths outside it; the ship carries none of its own (Q213).
  The way in is `data/capitals/ship_docks.json`'s: the lane starts 150 m aft of the port, between the tower and the module.
- `engines[]`: three bells, a third of the thrust each, facing aft, with their mouths' radius (32.6 m), `throat` and `housing` for the engine light (`../engine-light.md`).
  `lights[]`: the arrays' tips, the bays, the running lights, the tower's lamps and the floods. `jump_point`: 1 000 m ahead; its size is worked out from
  the hull (Q211). No capital has a bridge view (Q253).

### Sections

Eleven, each one break-up chunk: `bow`, `magazine` (the forward hull's aft part and the side wings), `bridge` (the tower), `hangar_r` and
`hangar_l`, `truss`, `reactor` (the module), `spine_aft`, `fuel_r` and `fuel_l`, `engines`.

**Render sections:** the hull is cut at 411 m, ahead of the crown's dish and aft of the painted lines, and at 812 m, inside the reactor
module, so each cut crosses closed shells only (`../../howto-capital-ship.md` section 10). `tools/procgen/tests/test_ea_hyperion_flicker.py`
holds the hull, the cannons at every tilt, the cuts and the written files free of faces that can flicker.

### Surface (Q221): painted sheet metal

- **Panels** (`styles/panel_skin.py`): panels of mixed sizes with joints that line up, whole panels a little apart in tone and gloss, fine
  streaks along them, over a near tile of chips and scratches. On the forward hull's sides the joints run through, as staggered ones read as masonry there.
- **Paint:** hull #727D8A, deck and panels #6C7582, dark parts #22252A, bands #164AB0; the beams, domes, tanks and covers are plain dark steel.
  The bands close round the nose, the bow, the forward hull's aft end and the tower, with a line along the roof and the floor between them.
- **The crown's yellow band gives light** and dims with the ship's lights, by the same path as the windows and lamps.
- **Engines:** the nozzles are dark; the game lights them and draws the tails under thrust (`../engine-light.md`).
- **Markings** (`HullMarks`): the name across the bow's roof (light, over a dark print), along the roof on each side and on the tower's flanks
  over the Earth Alliance emblem; the hull number on each flank of the forward hull, hull-gray digits in a thin black line over a black print to
  their right and below. Name and number are each ship's own (`data/ships/names.json`); a number is two characters, 01 to ZZ.
  A mark's `layer` orders prints that lie over each other. The renegades' red X stands on the tower's flanks and the deck.
- **Floods** on the crown, the emblem and the chin; each one's pool of light is baked on the parts it reaches.

### In the game

`assets/ships/ea_hyperion.tres`, catalogue `ea_hyperion` (class `destroyer`), 17 000 hull points (T03), reaction drive, opens its own
jump points. `capital spawn ea_hyperion` names it from the list (`EAS Hyperion`, `EAS Lexington`, ...).

**Handling:** by its size (`data/capitals/handling.json`): 9 m/s2 ahead, 4.5 back, 4.3 to the side, at up to 26 degrees a second, a half turn
from rest to rest in 10.3 s (`tests/integration/test_warship_turns.gd`). The mass is a set number; the inertia is this hull's, and the torques go with it.

**Weapons:** the brain keeps the bow on its target, since its heavy cannons and beams bear nowhere else. On its pilot's trigger the cannons
are the guns, then the beams and the torpedoes; the domes fire by themselves.

Look sheets (gitignored): `references/screenshots/M10-T22 Hyperion look sheet/`.

### Open for the human tester `(H)`

- The hull reads flat in shade; the maintainer left it for later.
