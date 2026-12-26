# `raider_strike_carrier` (M10-T19)

The raiders' carrier as built: the **293.2 m** hull drawn from its reference model's own faces (M10-T148), flown as a
`CapitalShip` since M10-T122 (Q155). No weapons (Q25): its fighters are its weapons. The decisions are in
`docs/milestones/m10/T122.md`, the STL path in `docs/research/stl-as-the-model.md`, the shape in `docs/design-references.md`
("Raider strike carrier"). The 112 m build of M10-T19 (procedural, show green) is gone with its generator; its notes are in this
page's git history.

| What | Where |
|---|---|
| Generator | `tools/procgen/assets/raider_strike_carrier.py` (`GENERATOR_VERSION` 4) |
| The model in the ship frame, with the game's edits | `tools/procgen/parts/raider_carrier_source.py`, on `tools/procgen/core/stl_clean.py` |
| Shells, bay, door, lamp and glow points | `tools/procgen/parts/raider_carrier_hull.py`, `tools/procgen/parts/raider_carrier_shells.py` |
| Paint | `tools/procgen/styles/raider_capital.py` |
| Measured table and its script | `tools/procgen/parts/raider_carrier_data/shells.json`, `tools/refview/raider_carrier_measure.py` |
| Reference model (Git LFS; credit in `docs/third-party.md`) | `assets/source/raider_strike_carrier/Rader_strike_carrier.stl` |
| Tests | `tools/procgen/tests/test_raider_strike_carrier.py` (a build takes about 10 minutes) |

### Measurements

| | |
|---|---|
| Reference | `Rader_strike_carrier.stl` ("Badhaircut55", CC BY-NC-SA 4.0), mapping `--right=+y --up=+z --aft=+x` |
| Length | **293.2 m**, the one published figure (the maintainer, 2026-12-14; replaces Q26's 112 m) |
| Span, height | 224.2 m, 221.2 m (the model's own box at that length) |
| Triangles | 57 082 (the cruiser's budget is 60 000); the hall's 70 more are a second file on the interior layer |
| Far mesh | 3 782 triangles from 2 316 m, outline IoU 0.956 top, 0.954 side, 0.961 front; it also draws the HUD's wireframe |
| Atlas | 4 096 px, 25.8 cm a texel, 65 % filled; 56 MB of textures (16 MB for the low set) |
| Mass | 111 000 t, the generator's estimate and the game's value (`assets/ships/raider_strike_carrier.tres`) |
| Body frame | the origin is the centre of mass: the bow is at z -145.1, the model's axis at y +4.75 |

**Cradles**, eighteen, the model's own heads at their full size (the maintainer, 2026-12-17). Stations are from the bow, clock
angles seen from the bow, from up, both sides unless 0 or 180:

| Ring | Section | Pad face from the axis | Station | Clock angles | Count |
|---|---|---|---|---|---|
| drum (its arms) | `drum` | 69.2 m | 50.4 m | 0, 120 | 3 |
| mid ring | `ring_mid` | 89.7 m | 75.3 m | 0, 60, 120, 180 | 6 |
| outer ring | `ring_outer` | 110.8 m | 100.3 m | 0, 40, 80, 120, 160 | 9 |

A pad's face is 34.7 x 8.7 m, its clamp pins about 45 m apart, under a raider of 16.0 x 7.4 m (M10-T152).

**Two measured deviations from the reference,** both applied to it before it is scored:

- **The bay is widened by 1.12** about the drum's axis and its back wall moved aft, so the Brezebel (60.0 x 39.1 x 25.4 m)
  docks inside: the mouth is 46.3 x 30.8 m clear (the reference's 41.3 x 28.9 m), the hall 48.6 m wide, 31.6 m high above
  its deck and 63.1 m deep (`raider_carrier_measure.BAY_WIDEN`, `BAY_WALL_Z`). It cannot be wider: the channels down the
  drum's sides leave a 1.7 m wall.
- **The mouth's frame is repaired:** six faces missing in the file are added (`raider_carrier_measure.frame_bridges`).

### Hardpoints

The capital contract (`docs/assets-capital/shared.md`), with no muzzles, turrets, weapons, RCS or rotors:

- **`cradles[]`**, eighteen, named `<ring>_<clock>` with `_l` or `_r` off the centre line (`outer_040_r`, `mid_180`,
  `drum_120_l`): `section` (the damage section it stands on and is lost with), `ring`, `craft` (`raider_fighter`),
  `position` (on the pad's face), `forward` (the docked fighter's nose: the carrier's bow), `up` (its back: straight out
  from the axis), `approach_from` (60 m out along `up`), `approach` and `release`. A test brings a raider down onto every
  cradle clear of the collision shapes.
- **`bays[]`**: one, `bay_dock`, in the drum: one berth for visiting craft only (`centauri_brezebel`, `ea_shuttle`,
  `ea_atmo_shuttle`, `centauri_shuttle`), `mouth_m` 48.56 x 31.64, `aperture_m` 46.25 x 30.79, `depth_m` 63.09. The
  carrier's own fighters never use it.
- **`doors[]`**: `bay_dock_door`, a roll-up shutter across the bore 0.6 m behind the mouth's frame: 48.6 x 31.6 m, 35 slats,
  8 s to roll, in the hull's plating color.
- **`lights[]`**: `bay_dock_light`, one dim white lamp in the middle of the hall (energy 6, attenuation 0.8, specular 0,
  `steady`: lit with the door shut too, since the bridge looks into the hall), on the interior layer only;
  `bay_dock_glow`, a dim red glow in the hall's four corners (level 0.28, fading over 14 m, with the hall's outline and
  corners), not a light; port red and starboard green on the boxes' flanks, a white lamp on the bridge housing, an orange
  beacon over the reactor.
- **`engines[]`** and **`pods[]`**: one, `main`, on the axis at the bell's mouth, exhaust aft, radius 6.76 m, with the bell's `throat` for the engine light (`../engine-light.md`). No retro and
  no side nozzle is modelled.
- **`jump_point`**: 650 m ahead of the bow on the axis, mouth radius 260 m (the hull's far radius is 174 m).
- **`cockpit_camera`**: on the bridge's gallery on the hall's back wall, in its upper third, looking out through the mouth.
- **`chunks[]`**: one per section, each with a joint.

### Sections and collision

Ten damage sections, each one break-up chunk and one collision piece; 166 shapes in all, inside the budget (64 shapes a
piece, 32 points a hull):

| Section | Kind | Hull share | Shapes | Holds |
|---|---|---|---|---|
| `drum` | hangar | 0.16 | 55 | the bay, its door, lamp and glow, 3 cradles |
| `bridge` | bridge | 0.04 | 2 | the housing over the mouth, the gallery, the top lamp |
| `ring_mid` | structure | 0.08 | 28 | 6 cradles |
| `ring_outer` | structure | 0.10 | 34 | 9 cradles |
| `spine` | structure | 0.05 | 1 | |
| `reactor` | reactor | 0.14 | 8 | the stern beacon |
| `box_r`, `box_l` | habitat | 0.14 each | 12 each | the flank lamps |
| `fuel` | fuel | 0.06 | 4 | |
| `engine` | engine | 0.09 | 10 | the main engine |

Coverage at 0.98 m surface spacing: **covered 1.0** with tolerance 1.0 m (worst gap 0.77 m), **within reach 1.0** with reach
2.5 m (worst excess 2.32 m). Each hull shape has a hit volume, its tightest box: bolts and rams meet the box while Jolt
collides with the hull itself.

### Fidelity

Against the raw STL (the A/B of M10-T148, 2026-12-16): silhouette IoU **0.999** top, **0.989** side, **0.990** front; length,
span and height 1.000. The bar is 0.90 a view and 10 % a dimension. The per-region harness passed 6 of 12 regions then, all
failures on one three-quarter bow camera (`docs/research/stl-as-the-model.md`); the recipe's independent review and flicker
pass are still to come (`docs/milestones/m10/T122.md`). The hull is one piece with no flicker or bleed by its own test.

### Surface: steel grey, brick plating (the maintainer, 2026-12-14)

Look A of `styles/raider_capital.py`, read off two show frames of the carrier bow-on (nothing of them is copied). The game's
key light is warm, so the paints are bluer than they read when lit:

| Part | Paint |
|---|---|
| the box hulls, the drum | steel grey #4A5361, its panels #5B6675 |
| the rings, the cradle arms, the spine | a lighter blue-grey steel #4B5F78, bare enough to catch a highlight (metallic 0.6) |
| recesses | near black #232C36 |
| a cradle pad's face | #39424D |
| the hall | matte dark steel (roughness 0.9), so its dim lamp shows it |
| lit slats | cool white #C9D2DC, glowing at 0.35 |
| engine | dark metal; the game lights the bell in the raiders' yellow-white and draws the plume under thrust, dark while it coasts |

Plating: bricks of 6 x 3 m cut twice, frames every 6 m, light tone, grime and sheen. Look B (dark blue-grey steel) is kept
in the file and not built.

### In the game

A `CapitalShip` on the capital framework (`docs/architecture.md` §19.18; `docs/architecture/capital-ships.md`), spec
`assets/ships/raider_strike_carrier.tres`:

- **Flight:** the baseline every capital's handling is measured against (`data/capitals/handling.json`). 111 000 t, 14 m/s2
  from its one main engine (on the center line, so the flight step counts it on both sides), weak retros of 1.4 m/s2 (it turns about
  to brake), 7 m/s2 of side thrust, 36 degrees a second at all times. A 180-degree turn takes 6.7 s from rest to rest, no more than
  0.2 degrees past its heading. 10 000 hull points; it opens its own jump point.
- **Damage:** the ten sections above, a hulk once it is disabled (a kill for a raid and a mission; the wreck
  stays), then the break-up by chunk. Only a raid's hulk is counted (`capitals_destroyed`): a carrier a mission places
  counts, as any capital, once it is destroyed. A lost section loses its cradles and kills the fighters clamped on it.
- **Cradles** (`CarrierDock` as `ship.pads`): a docked raider is out of play and drawn on its pad; a launch pushes it
  straight out, a recall draws it in from `approach_from`. In a raid `CarrierJumps` brings six; outside one the carrier
  carries 18 and launches 6 to 18 at a hostile within its brain's reach (`CarrierComplement`). Flown by the player, the
  18 are two wings of nine on the player's orders, launched from and recalled to the same racks (`HangarRacks`).
- **Bay:** a Brezebel or a shuttle docks inside on the bay's traffic control, of the carrier's own side or one friendly
  to it only (`"accepts": "allied"` in `data/capitals/ship_docks.json`, Q162): any other craft is refused, the player
  too, who then sees no "SHUTTLE BAY" nav point; a craft the console sends flies for the carrier. `CarrierBayDoors`
  opens the door while a craft launches, comes home or uses the bay, and shuts it 6 s after the last; the red corners
  show as far as the door is open (`BayGlow`, unlit patches, none of the light rig's slots), times the ship's power.
- **Sounds:** `death` plays `explosion_capital`, the capitals' own blast (4.5 s, the fighter's `explosion` two and a half times
  as long and about two thirds of an octave down), approved by A/B against `explosion` on 2026-12-18. It plays at the
  fighter blast's level with a 180 m unit size (`SoundMix`, `capital_blast`), so it carries to 3 km. Engine, launch, bay
  doors and break-up stay `none` until their hooks are written; it has no guns or batteries.
- **Console:** `carrier`, the providers `carriers` and `capital` (`info.md`).

### Open for the human tester `(H)`

- The flying feel: the flip to brake and the weave while it stands off.
- The hulk and the break-up; the hulk's slats read white in the sun (paint: their emission is off).
- The engine's plume is faint at this size.
- The door, the lamp and the red corners seen in play (their sheets are approved).
