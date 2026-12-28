# `varn_exile` (M10-T293)

The warship of the exiles who came for Epsilon III, at **950 m** (Q550), drawn from its source model's own shape. A capital by its budget class. The
plan and the decisions are on the task's own page, the shape in `docs/design-references.md` ("Varn exile ship").

| What | Where |
|---|---|
| Generator | `tools/procgen/assets/varn_exile.py` (`GENERATOR_VERSION` 2, no options of its own) |
| The model in the ship frame, its shells closed, its corner guns moved out | `tools/procgen/parts/varn_exile_source.py`, on `core/shell_close.py` and `core/coplanar.py` |
| Sections, pieces, guns, drives, collision | `tools/procgen/parts/varn_exile_hull.py` |
| Shells unfolded onto the atlas | `tools/procgen/parts/varn_exile_charts.py` |
| Windows, bridge slots, drive cages, soot | `tools/procgen/parts/varn_exile_paint.py` |
| The three ships cut from the whole | `tools/procgen/parts/varn_exile_split.py` |
| Colors and finish | `tools/procgen/styles/varn_exile.py` |
| Measured table and its script | `tools/procgen/parts/varn_exile_data/shells.json`, `tools/refview/varn_exile_measure.py` |
| Source model (Git LFS; credit in `docs/third-party.md`) | `assets/source/varn_exile/Varn_exile_RuHarus_Full.stl` |
| Tests | `tools/procgen/tests/test_varn_exile.py`, `tests/integration/test_varn_exile.gd`, `test_joined_pieces.gd` |

### Measurements

| | |
|---|---|
| Length, span, height | 950.0, 928.1, 812.9 m |
| Triangles (capital budget 100 000) | 39 208 |
| Far mesh | 7 408 triangles, from 7 505 m: its own shells thinned, no skin round them |
| Atlas | 4 096 px, 1.05 m a texel, 75 % filled |
| Textures, high and low set | 56 and 16 MB |
| Collision shapes | 152 |
| Collision coverage | 0.973 at 8 m, 1.0 within 36 m |

The source model maps `--right=-x --up=+z --aft=+y`. Frame: the body's origin is the center of mass; the bow is at z -503.5 m.

### What is drawn and how

The model is 872 shells, 564 of them open where they stand in another. Each is closed, so every part is whole by itself, and faces of two shells in one
plane are set apart. The starboard half is mirrored. A chart for every flat side would leave most of the atlas to the gutters, so each shell is unfolded
like a paper model, its sides joined along their longest edges. The four corner guns' mounts stand 40 m farther ahead than the model's and their
barrels are 42 m longer: measured on a show image, whose barrels are about 1.8 times as long.

The model's window bars are left out: the windows are light on the atlas, a row of dashes 11 by 4.2 m, one every 18 m, along both flanks of each
long hull. The far mesh wears the same maps.

### The three ships it is made of

`varn_exile_hull.PIECES`. No section and no shell lies in two of them. They fly as one ship and come apart in a fight (`JoinedPieces`,
`docs/architecture/capital-ships/carrier-launch.md`). `tools/procgen/parts/varn_exile_split.py` cuts them from the finished ship: `corner/` and `bridge/` are capitals of
their own (`varn_exile_corner`, `varn_exile_bridge`), `parted/` holds the ship without one or both, and all wear the whole ship's maps. The ship's
`cradles` give each one's place, mass and share.

| Piece | Sections | Hull share | Plasma guns | Light guns | Drives |
|---|---|---|---|---|---|
| `upper` | `upper_bridge` (the bridge), `upper_core` (the reactor), `upper_hull`, `upper_gun`, each `_r` and `_l` | 0.5 | 2 | 4 | 4 |
| `corner` | `lower_hull_r`, `lower_gun_r` | 0.2 | 1 | 2 | 2 |
| `bridge` | `lower_bridge`, `lower_hull_l`, `lower_gun_l` | 0.3 | 1 | 2 | 2 |

### Hardpoints

| Weapon | Mounts | Where | Swing |
|---|---|---|---|
| `exile_plasma` | `plasma_upper`, `plasma_lower`, `_r` and `_l` | the four corners: 328 m to each side, 373 m up and down | none: straight ahead, all four shots crossing at a point (`crosses_at_point`) |
| `exile_light_gun` | `light_upper_in`, `light_upper_out`, `light_lower_in`, `light_lower_out`, `_r` and `_l` | the rods in the four hoods | 60 degrees each way |

- **Plasma.** 250 a shot, one shot a gun every 5 s, 1 200 m/s, 6 km, drawn 60 m long and 10 m thick. An interceptor battery needs 12 pulses to stop one
  (`toughness`; heavy bolts take 2, torpedoes 3). It fires at capital ships only.
- **Light guns.** 30 a shot every 0.5 s against fighters, 2 500 m/s, 4 km, a shot 5 m wide to a fighter.
- **Hull.** 80 000: fight X4 of `tests/balance/fights.json` decides it, Babylon 5 without its heavy cannon, a Hyperion with its wing and 36 Starfuries.
- **Its death.** The explosion is sized by the upper ship alone (`blast_hull`, 40 000), which has the reactor: the other two outlive it when they fly apart.
- `engines[]`: a drive in each of the eight cages, an eighth of the thrust each, no retro. `lights[]`: green to starboard and red to port on the
  hulls' flanks, white on top, an orange beacon below. `jump_point`: its own, 950 m ahead of the bow.
- No interceptor, bay, or beam. The pale ray of the show's images is a communications and scanning ray, and is not built (Q555).

### Surface

| Part | Paint (the color seen) |
|---|---|
| hulls, tanks, small tanks | #606087, #535377, #474766, with soft soot |
| blisters, bridge heads | #6F6E98 |
| struts, rails, fittings | #262A62 (seen near-black: the star's warm gloss evens out the blue) |
| hoods, guns | #5C7980, #466064 |
| windows, bridge slots | mint #74E6CE, no stronger than the picture shows without burning it out to white |
| drives | mint #9CF2DC, dim |
