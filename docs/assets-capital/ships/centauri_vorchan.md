# `centauri_vorchan` and `centauri_vorchan_ii` (M10-T26)

The Centauri's Vorchan-class warship at **304 m** and the Vorchan II at **608 m**, the same model at exactly twice the size (Q185).
Both are drawn from their source model's own shape (the STL path, `docs/research/stl-as-the-model.md`). The plan and the decisions
are in `docs/milestones/m10/T26.md`, the shape in `docs/design-references.md` ("Centauri Vorchan-class warship").

| What | Where |
|---|---|
| Generator of both | `tools/procgen/assets/centauri_vorchan.py` (`GENERATOR_VERSION` 1, no options of its own) |
| The model in the ship frame, its big shells thinned | `tools/procgen/parts/centauri_vorchan_source.py`, on `tools/procgen/core/stl_clean.py` |
| Its pipes, drums, hubs, vents and plates drawn again from their measures | `tools/procgen/parts/centauri_vorchan_fittings.py` |
| Sections, paint by shell, guns, mines, engines, collision | `tools/procgen/parts/centauri_vorchan_hull.py` |
| Planks, gold trim, emblem, lit panels | `tools/procgen/parts/centauri_vorchan_paint.py` |
| Colors, finish, the plain near-field grain | `tools/procgen/styles/centauri_vorchan.py` |
| Measured table and its script | `tools/procgen/parts/centauri_vorchan_data/shells.json`, `tools/refview/centauri_vorchan_measure.py` |
| Source model (Git LFS; credit in `docs/third-party.md`) | `assets/source/centauri_vorchan/Centauri_Vorchan_Cruiser.stl` |
| Tests | `tools/procgen/tests/test_centauri_vorchan.py`; the bolts in `tests/unit/test_centauri_sentri.gd` |

### Measurements

| | Vorchan | Vorchan II |
|---|---|---|
| Length, span, height | 303.9, 392.4, 253.6 m | 607.9, 784.7, 507.2 m |
| Triangles (cruiser budget 60 000) | 55 673 | the same |
| Far mesh | 6 746 triangles, the thin wings' backs among them, 512 px, from 2.4 km | the same triangles, 1 024 px, from 4.8 km |
| Atlas | 4 096 px, 25.2 cm a texel, 59 % filled | 50.5 cm a texel |
| Textures, high and low set | 56 and 16 MB | the same |
| Collision shapes | 124 | the same |
| Build | about 20 minutes on the older development machine, two at once; over a third of it is the collision check | the same |

The source model maps `--right=+y --up=+z --aft=+x`. Frame: the body's origin is the center of mass; the beak's tip is at z -194.2 m
(the Vorchan's), the center line at y -0.7 m.

Outline against the source model: IoU **0.996** top, **0.995** side, **0.988** front; length, span and height within 0.1 %.
The hull is one piece with no flicker or bleed by its own test.

### What is drawn and how

The model has 2 683 shells and 350 000 triangles. The wing, its frame, the fins, the beak and the humps are its own faces, thinned.
Every other shell is drawn again from its measures as the turned or simple shape it is. The liner between a wing's two skins
shows through the slots, a small share of a large shell: only that share is drawn (`source.drawn`). Left out: shells nobody can see, bolts under
0.8 m, hair-thin wires and slats. Added: the ring each turret stands on (the model leaves it a hand's breadth off the hull), and
the louvers across the engines, of which the model shows only the end lugs. The lattice over the pods' lit strips is painted, so it
fades with distance.

### Hardpoints

The capital contract (`docs/assets-capital/shared.md`). Places are in the generator's frame at 304 m (x to starboard, y up, z aft from
the beak's tip); the Vorchan II's are twice as far out.

| Weapon | Mounts | Where | Swing |
|---|---|---|---|
| `centauri_plasma_accelerator` | `accelerator_top`, `accelerator_keel`, twin barrels | x 0, y +16.2 and -16.2, z 153.7; muzzles at z 138 | none: straight ahead |
| `centauri_light_particle` | `wing_gun_1` to `_3`, `_r` and `_l` | x 95.3, 129.9, 158.6 in the wings' openings | 30 degrees each way from straight ahead |
| `centauri_guided_mine` | `mines`, one drop point | x 0, y 0, z 304, the blunt tail between the engines, straight aft (Q191) | |

- The eight guns are the model's own, each with a `seats[]` entry on it. At rest the wing guns point inboard by 12, 19 and 27
  degrees, inside their swing. The model shows no missile launcher and no tractor emitter, so there are none.
- **The keel gun's line passes through the beak's drooping tip.** Bolts skip their own ship
  (`src/combat/hit_resolver.gd`), but a fixed gun holds its fire while its line enters its own ship's collision
  (`own_hull_blocks` in `native/src/capital_gun_kernels.rs`), so the tip's collision has a slot 1 m wide (2 m on the Vorchan II) under
  y -15.9. A test holds both guns' lines free.
- `engines[]`: two, in the stern's notches, half the thrust each, no retro. `lights[]`: red to port and green to starboard on the
  wings' tips, white on the beak's hood, an orange beacon on the tail. `jump_point`: the Vorchan II's only, 700 m ahead of the beak's
  tip, mouth radius 560 m; the Vorchan uses gates.

### Sections

Twelve, each one break-up chunk and one collision piece: `beak` (the bridge), `neck`, `reactor` (the core and both
accelerators; the one that blows up), `pontoon_r` and `_l`, `pod_r` and `_l`, `wing_r` and `_l` (three light guns each), `engine`
(both engines, the humps, the tail and the mines), `fin_top` and `fin_keel`. Coverage: covered 1.0 at 1.5 m, within reach 1.0 at 7 m.

### Surface: look A, the show's muted plum (Q191)

Read off the show's stills; nothing of them is copied. The key star is warm, so the paint is bluer than it reads when lit.

| Part | Paint |
|---|---|
| planks on the wings, fins, beak, humps, pontoons | plum #622C6A, some in a second plum #48205E, about one in eight darker |
| the fins' edges, the beak's lip, a band on each hump, the burst on each wing root | dull bronze-gold #8A6A3C |
| the emblem (our own drawing: a dot over a comma) on the fins and the beak | #B48C46 |
| the core | dark blue-gray #3C4450 with steel #5C6672 and pale hubs, ribs and pipes #8E959E |
| the pods' strips, the engines' back walls | panels lit by a lamp that gives back their paint (`Marking.flood`): white 3.0, pink with a white middle 1.8; the back walls' is at full thrust, a fifth of it coasting (`../engine-light.md`) |

- **`coat`:** the surface wears half of the game's clear coat (`settings.hull_sheen`), with a softer highlight (roughness 0.7): the
  fleet's coat put a small hard white spot on the dark beak. `MeshAssets` reads it; a hull that names none is unchanged.
- **Near-field tile:** a plain grain instead of the fleet's small plates, which ran over the round pipes like brickwork.
- Looks B (a brighter maroon) and C (a darker plum) were shown and not taken.
- BC1 compression leaves faint blotches on the dark plum, seen only when looked for at 50 m; BC7 would cost about 11 MB more than
  the class's budget allows.

### Bolts (Q186, Q191)

Every Centauri bolt is orange-red (`bolt_color` 3, 1, 0.25) with a pale core and a wide soft red light: the capitals'
`assets/materials/capital_bolt_centauri.tres`, the Sentri's `fighter_bolt_sentri.tres` with the same numbers. The light is the
material's next pass (`assets/shaders/bolt_halo.gdshader`), sized by the bolt itself. Under TAA it is fainter: the additive
light loses most of itself there (the default is SMAA). The Primus's battle laser keeps its color for now.

### In the game

`assets/ships/centauri_vorchan.tres` and `centauri_vorchan_ii.tres`, catalog ids the same, capital class `cruiser` (heard 200 km
out), `centauri` doctrine. Names come from the Centauri list.

| | Vorchan | Vorchan II |
|---|---|---|
| Hull points | 7 000 | 12 600 |
| Plasma accelerators | 2, each 2 barrels x 4 shots x 100, 0.5 s apart, every 6 s: 4.5 s of rest | the same at 180 |
| Light particle guns | 6, each 2 x 6 every 2.2 s | the same at 10.8 |
| Guided mines | 4 a drop, 30 s apart, at most 12 in play, 400 each | the same at 720 |
| Nominal damage a second: accelerators, light guns | 267, 33 | 480, 59 |
| Jump | by a gate or a friend's point | its own point, 60 s of recharge |
| Mass | 7.6e7 kg | 3.04e8 kg |
| Ahead, on its weak retros, sideways and up | 4.0, 0.4, 2.2 m/s2 | 4.0, 0.4, 1.8 m/s2 |
| Turn build-up: pitch, yaw, roll | 51.3, 32.6, 64.0 deg/s2 | 42.0, 26.7, 52.4 deg/s2 |
| Top turn rate; a 180 deg turn (yaw) | 39.6 deg/s; 6.3 s | 32.4 deg/s; 7.3 s |

- **1.8 times:** the Vorchan II's loadout row names its own `weapon_damage` for every weapon; the weapon rows stay shared, so the
  light gun the Primus carries too is untouched. Its mines' blasts are scaled, not their reach.
- **Handling (Q320, in place of Q192):** 110 % of the raider carrier's turning and side thrust for the Vorchan, 90 % for the Vorchan
  II, both with its push ahead (`data/capitals/handling.json`). The mass is the skin's area at 260 kg/m2 (the Omega's rule), the inertia
  a solid box's. Its one engine sits on the center line, so the flight step counts it on both sides. With weak retros it turns about to
  brake and slides on its side thrust; the shared helm starts no turn for less than 3 m/s, so a slow stop can leave it drifting at up to that.
- **The keel gun's aim:** the beak's tip hides every point of a target from it but along its own line, so a gun with no swing takes a
  target when its barrel's line is free (`visible_point` in `native/src/capital_gun_kernels.rs`).
- **Targets (Q192):** the wing guns spread (`spread_targets`): each takes a fighter no other wing gun holds, shares one only when
  none is free (evenly, Q194: the least held, ties to the nearest), and takes a capital only with no fighter in reach. The accelerators keep to capitals (`capitals_only`), and the
  brain turns the whole ship to bring its bow, and with it their line, onto its target.
- **Sounds:** `gun_medium` and `gun_light` for the guns, as their class asks, `explosion_capital` for its death; mines, engines and the break-up have no event yet.
- **Line-up:** both stand in the Centauri row of `ship_showcase`, behind the Sentri.
- **Tests:** `tests/integration/test_centauri_vorchan.gd` (spawn, flight, the bursts and both guns' hits, the swing, mines, its brain's
  fight, the gate and the own point, death), the loadout rows in `test_capital_loadouts.py`.

Not done: balance (its own task), free flight (capitals cannot be flown yet).
