# `brakiri_avioki` (M10-T31)

The Brakiri Avioki-class cruiser at **1 000 m** (Q67), drawn from its source model's own shape (the STL path,
`docs/research/stl-as-the-model.md`). A capital by its budget class. The plan and the decisions are in `docs/milestones/m10/T31.md`,
the shape in `docs/design-references.md` ("Brakiri Avioki cruiser").

| What | Where |
|---|---|
| Generator | `tools/procgen/assets/brakiri_avioki.py` (`GENERATOR_VERSION` 1, no options of its own) |
| The model in the ship frame, its long facets rounded | `tools/procgen/parts/brakiri_avioki_source.py`, on `tools/procgen/core/stl_clean.py` and `core/curved_refine.py` |
| Sections, guns, engines, their lights, collision | `tools/procgen/parts/brakiri_avioki_hull.py` |
| Brick courses, bands, emblem, windows | `tools/procgen/parts/brakiri_avioki_paint.py` |
| Colors and finish | `tools/procgen/styles/brakiri_avioki.py` |
| Measured table and its script | `tools/procgen/parts/brakiri_avioki_data/shells.json`, `tools/refview/brakiri_avioki_measure.py` |
| Source model (Git LFS; credit in `docs/third-party.md`) | `assets/source/brakiri_avioki/Brakiri_Avioki_cruiser.stl` |
| Tests | `tools/procgen/tests/test_brakiri_avioki.py` |

### Measurements

| | |
|---|---|
| Length, span, height | 1 000, 694, 1 306 m (with the running lights 999.9, 696.1, 1 307.9) |
| Triangles (capital budget 100 000) | 98 972 |
| Far mesh | 3 000 triangles, 1 024 px, from 7.9 km |
| Atlas | 4 096 px, 52.7 cm a texel, 78 % filled |
| Textures, high and low set | 56 and 16 MB by the manifest; about 77 and 21 MB as imported, for the paint's and the lights' better compression |
| Collision shapes | 100 |
| Build | about 13 minutes on the older development machine; its tests take about 7.5 minutes there |

The source model maps `--right=+y --up=+z --aft=+x`. Frame: the body's origin is the center of mass; the bow is at z -639.5 m, the
pods' middle at y -123.6 m.

Outline against the source model: IoU **0.986** top, **0.990** side, **0.977** front; length, span and height within 1 %.
The hull is one piece with no flicker or bleed by its own test.

### What is drawn and how

The model is light: one closed shell of 13 804 faces for the hull and 34 small shells a side at the guns, all drawn. The starboard half
is mirrored, so the port sections are true twins. `curved_refine.refined` splits the edges that stand off the curve their smooth
normals describe (by 0.15 m or 12 degrees; finer round the bow's two openings) and keeps every corner the model has;
`curved_refine.turned` gives the barrels more sides. Added: an oval engine mouth in each pod's back end, which the model leaves flat,
and a lamp 2.8 m inside each heavy barrel's mouth, which closes the bore. One corner where the bow's opening meets the spine still
shows a few straight facets at 100 m: they are the model's.

### Hardpoints

The capital contract (`docs/assets-capital/shared.md`). Places are in the generator's frame (x to starboard, y up, z aft from the bow).

| Weapon | Mounts | Where | Swing |
|---|---|---|---|
| `brakiri_pulse_laser_heavy` | `pulse_heavy_upper`, `pulse_heavy_lower`, `_r` and `_l` | x 324.3, y -46.8 and -61.8; muzzles at z 419.5 | none: straight ahead, the shots crossing |
| `brakiri_pulse_laser` | `pulse_light_upper`, `pulse_light_lower`, `_r` and `_l` | x 331.0, y -43.4 and x 325.1, y -69.7; muzzles at z 502.7 and 486.9 | 15 degrees each way round an axis that leans 16 degrees out |

- The eight guns are the model's own barrels, each with a `seats[]` entry on it. **The light guns' axis leans** out to the flank, and up
  for the upper gun or down for the lower one: they reach 31 degrees on the free side and just short of straight ahead on the other,
  so no shot crosses a heavy barrel.
- The thin rods in the heavy barrels' muzzle housings are not guns. The model shows no interceptor, turret or bay, so there are none.
- `engines[]`: one in each pod's back end, half the thrust each, no retro. `lights[]`: green to starboard and red to port on the pods'
  flanks, white on the upper fin's tip, an orange beacon on the lower one's. `jump_point`: its own, 1 500 m ahead of the bow, mouth
  radius 800 m. The cockpit camera stands just ahead of the upper fin's leading edge, where the bridge is to be built.

### Sections

Fourteen, each one break-up chunk and one collision piece: `bow`, `spine`, `reactor` (the spine's after end and its cone; the one that
blows up), `ring`, `fin_top` (the bridge), `fin_keel`, and a `rail`, a `strut`, a `wing` and a `pod` (an engine and four guns) each
side. Coverage: covered 1.0 at 8 m, within reach 1.0 at 36 m. The bow's two openings stay open: 30 m clear of any shape along their
middle.

### Surface (Q191): grey-green hull, warm yellow bands, dark brown guns

Read off the show's and the fan renders' images; nothing of them is copied. Three looks were shown; the maintainer took the hull of A
(the show's grey-green), the yellow of B (the light render's) and the guns of C (the dark renders').

| Part | Paint |
|---|---|
| plates | #51685F, about a quarter of them thinly in a second olive #445950; each plate its own tone |
| bands: one on the upper fin, two on the lower, one round each pod | yellow #B4B044 |
| emblem (our own drawing: a square loop with a doubled top) on the upper band, its whole side to the bow | dark disc #24262C |
| barrels, collars and fins, mount plate | #454E44, #525B50, #2C3228 |
| windows | near white #F2F6FF, in loose clusters on both flanks |
| engines | a tall yellow slit #FFB428 in a red glow #E03006 that goes to black-red at the rim |
| heavy muzzles | a small yellow lamp #FFC832 in a black bore behind a thin lip |

- **Courses** (`paint.chart_of`): staggered plates 28 by 6 m that lie level round the bow and the fins, run along the spine, the rails,
  the struts and the pods, and follow the ring hull's outline out along the wings. They turn the bow's and the fins' edges without a
  break, and fade out where two directions meet (`paint.calm`).
- **Finish:** the sheen layer with every effect off and 0.4 of the clear coat (`Sheen(coat=0.4)`): no hard glint. The throats and the
  bores are black metal, because even black paint gives back some of the sun.
- **Core options it brought:** `Marking.glow` (light of any shape) and `Marking.window_cells` (single lit windows), and the style key
  `clean_edges`: a texel beside a chart takes its nearest face's paint, which keeps dots off the bands' edges. A style that does not
  set it bakes as before.

### In the game

`assets/ships/brakiri_avioki.tres`, catalog id the same, capital class `destroyer` (its 90 s jump recharge), `also_civilian`: the
ship line-up parks it once, at the head of the Brakiri military row (`data/scenarios/ship_showcase.json`). Sounds are the other
capitals' placeholders: `gun_heavy`, `gun_medium`, `explosion_capital`.

| | Avioki |
|---|---|
| Hull points | 19 000 |
| Heavy pulse lasers (`capitals_only`) | 4, fixed straight ahead, each a burst of 3 x 41 every 10 s: 49.2 a second |
| Light pulse lasers (`spread_targets`, role `af`) | 4, 15 deg each way round their outward-leaning axes, each 6 every 0.6 s: 40 a second |
| Interceptors, fighters, mines | none |
| Jump | its own point, 1 500 m ahead of the bow |
| Mass, inertia | 4.27e8 kg (the manifest's), a solid box's |
| Ahead, braking on its weak retros, sideways and up | 0.75, 0.075, 0.10 m/s2 |
| Turn build-up: pitch, yaw, roll | 3, 3, 0.228 deg/s2 |
| Top turn rate; a 180 deg turn (yaw) | 20 deg/s (roll 2); 18.4 s from rest to rest |

- **Handling:** the Hyperion's per unit of mass and inertia, the nearest capital in size; balance is its own task. It
  comes about as the Nova does (Q200, `tests/integration/test_warship_turns.gd`), its bow never past the heading. Its retros are too
  weak to stop on, so an AI turns about to brake.
- **The heavy lines:** the pods hold the guns 648 m apart and 116 and 131 m below the middle. The helm turns the bow onto the
  target's middle and the shots turn side to side to cross there (`docs/architecture/capital-ships/weapons.md` §22.7, "Locked
  ahead"), no nearer than the bow itself (640 m ahead of the ship's middle, 38 degrees in). Their height does not
  change, so they run about 123 m below the bow's own line. Its AI pitches the hull up to lay them on the target (Q198; 1.7 degrees at
  the 4.2 km it holds, `docs/architecture/capital-ships/brain-carriers-orders.md` §22.10); a pilot aims above it by hand.
- **The light guns** cannot fire straight ahead past the pods: their own hull stands in the line. They cover the cones their axes
  lean into.
- **Tests:** `tests/integration/test_brakiri_avioki.gd`.
