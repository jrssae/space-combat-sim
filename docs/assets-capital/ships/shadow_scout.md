# `shadow_scout` (M10-T41)

The Shadows' scout, 200 m long (Q280), flown in the third person (Q195) with no bridge view (Q253). A small capital ship
with one gun.

| What | Where |
|---|---|
| Generator | `tools/procgen/assets/shadow_scout.py` |
| Hull, sections, gun, collision | `tools/procgen/parts/shadow_scout_hull.py`, `shadow_craft_source.py`; rounding and the filled pit in `core/smooth_mesh.py` |
| Skin's numbers | `tools/procgen/styles/shadow_craft.py` (`SCOUT`: the battlecrab's skin, two cell sizes) |
| Source model (Git LFS, "Badhaircut55", CC BY-NC-SA; `docs/third-party.md`) | `assets/source/shadow_scout/Shadow_Scout_fighter_356m.stl` |
| Score | `python3 -m tools.refview.shadow_craft_score shadow_scout --out <folder>` |
| In the game | `assets/ships/shadow_scout.tres`, `assets/weapons/shadow_scout_bolt.tres`, catalog id `shadow_scout` (faction `shadows`) |
| Tests | `tools/procgen/tests/test_shadow_scout.py`, `test_shadow_craft_style.py`, `tests/integration/test_shadow_scout.gd`, `test_flown_weapons.gd` |

Frame: x starboard, y up (0 in the middle of the box), z aft from the feelers' tips, authored. The model maps
`--right=+y --up=+z --aft=+x`.

| Feature | Size, m | Place (x, y, z), m | Checked by |
|---|---|---|---|
| Hull | 167.3 x 119.1 x 199.3; 56 000 triangles | | outline, size |
| Head: two lobes with a cleft, two feelers | | lobes 11, -8, 45; feelers' tips 9.8, -19, 0.4 | sections z 20, 40, 55 |
| Body | 100 wide | z 62 to 182 | sections z 75, 95, 125, 150, x 0 |
| Pit in the belly (kept) | 27 x 15 | 0, -29, 107 | section x 0; close-up |
| Pit in the back (filled: the show's ship has none) | | 0, 3, 106 | section x 0; close-up |
| Upper limbs, 3 a side, over the back, tips forward | tips rounded | leave the body above y 8; tips at z 86, 97, 104 | a section at the middle and near the tip of each |
| Lower limbs, 3 a side, under the belly | tips rounded | leave it below y -34; tips at z 52, 35, 21 | the same |
| Gun `bolt_head`, small violet bolts, no turret to see | swing 60 degrees | 0, -13, 46, in the cleft | rays: 94 % of the swing is clear of the hull |

- **Shape.** The model's own shell: 9 032 facets rounded by subdivision so that the volume and the limbs' thickness stay the
  model's (`fill`), thinned to 56 000 triangles, mirrored to the last face. The limbs never move.
- **Fidelity.** Top 0.99, side 0.98, front 0.98; length, width and height within 0.4 %; 20 sections, worst 0.94; one hull.
- **Sections.** `head`, `body`, `upper_r`, `upper_l`, `lower_r`, `lower_l`.
- **Skin.** The battlecrab's with its net a trace violet: wet, never a mirror; cells 5 m on the body and smaller along the limbs. No light, engine or plume;
  the ship leaves by fading (`phase`).
- **Far mesh.** 1 800 triangles from 1.57 km; outline 0.96 or better in every view.
- **Collision.** 190 convex hulls: the head 10, the body 36, each limb 12 bands along its length.

## In the game

| | |
|---|---|
| Hull points | 20 000, a quarter of the 1 000 m battlecrab's |
| Gun `shadow_scout_bolt` | a violet bolt 8 m long, 0.3 m across, 10 a second, 8.8 points each, 1 800 m/s, to 4 km; the mouth turns 90 deg/s |
| Handling (`data/capitals/handling.json`) | 60 deg/s, roll 90; 15 m/s2 to the side, 30 ahead, 15 back |
| Mass and inertia, from the build | 15 220 t; (2.453, 2.050, 2.388) x 10^10 kg m2 |

- **Flown by the player** the gun aims and fires by itself, as every capital's turrets do: there is no trigger mode.
- **Drive.** Gravitic, with no light, nozzle or plume (`dark_drive = true`, `main_plumes = false`).
- **It heals, goes into shock and vanishes** as the battlecrab does: no hulk, nothing left inside the fireballs
  (`breakup.no_pieces`). The body's loss takes the whole ship.
- **No jumpgate and no jump point:** it fades out and in ([phase-transit.md](../../architecture/capital-ships/phase-transit.md)).
- The gun's numbers and the hull points are placeholders for the fight bench (M10-T90). Its sounds are borrowed.
