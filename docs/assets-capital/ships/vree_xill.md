# `vree_xill` (M10-T32)

The Vree Xill at **500 m** (Q67), drawn from its source model's own shape (`docs/research/stl-as-the-model.md`). A cruiser in the
game, a capital by its budget class: two of its pieces are as wide as the ship. The decisions are Q263 and Q283
(`docs/milestones/m10/decisions.md`). Its paint, its lights and its firing follow the show's stills ("Paint and lights", "In the game").

| What | Where |
|---|---|
| Generator | `tools/procgen/assets/vree_xill.py` (`GENERATOR_VERSION` 1, no options of its own) |
| The model repaired, closed and rounded | `tools/procgen/parts/vree_xill_source.py` |
| Sections, battery, engines, collision | `tools/procgen/parts/vree_xill_hull.py` |
| Colors, sheen and the lights' strengths | `tools/procgen/styles/vree_xill.py` |
| What is painted and lit, and where | `tools/procgen/parts/vree_xill_marks.py` |
| The rim's barrels and small lights | `tools/procgen/parts/vree_xill_rim.py` |
| Source model (Git LFS; credit in `docs/third-party.md`) | `assets/source/vree_xill/Vree_Xill_cruiser.stl` |
| The firing's light and rain | `src/capital/battery_flare.gd`, `assets/shaders/battery_flare.gdshader`, `assets/weapons/vree_antimatter.tres`, `native/src/capital_gun_kernels/rain.rs` |
| Tests | `tools/procgen/tests/test_vree_xill.py`, `tests/integration/test_vree_xill.gd` |

A full build takes about 9 minutes and 4.1 GB on a desktop busy with other work: 49 352 triangles, 113 MB of textures (30 MB the low set).

The model maps `--right=-x --up=+z --aft=+y`: the bow lies on its one line of symmetry.

### The import

The file is a stack of round bands that only touch, 191 open shells in all. The build:

- winds every shell one way (some lane walls were inside out) and leaves out the second copy of each window (the file has them twice);
- welds the bands into four closed bodies of revolution, **core**, **rim**, **drive** ring and **battery** hub, with a 0.25 m gap between
  one that turns and one that stands; the walls inside the gaps are painted `interior`;
- sinks the small open shells (lane frames, rods, windows, rim blocks) 0.5 to 1 m into what they stand on and caps them;
- gives the round bands more sides, and keeps a round band's normals in the plane of the ship's upright, so the file's long thin faces
  draw no streaks.

### Pieces that turn

| Piece | Sections | Turn, seen from below | Speed |
|---|---|---|---|
| `hub` | `battery` | clockwise | 0.35 rad/s |
| `drive` | `drive_top`, `drive_belly` | counterclockwise | 0.12 rad/s |

Both turn about the upright through the ship's middle; the dome, the belly plate and the rim stand still. The hub goes round once in 18 s,
the drive ring in 52 s.

### Paint and lights

A saucer's plating runs round its middle, so every pattern is laid out by the distance from the upright and the way round from the bow;
the fleet's plating along the hull is off (`SaucerSkin`).

- **Top:** satin blue-gray plates in rings, soft darker streaks running outward, a near-black dish in the dome with a dark ring round it,
  and a dark ring at the dome's foot. No warm color anywhere.
- **Belly:** nearly black, with thin pale steel edges where the turning ring meets what stands still.
- **The lanes** (`lanes_top`, `lanes_belly`, modules of their own so that nothing beside them glows) hold the drive's light: deep blue,
  dark ribs across, small cells of uneven brightness, one lane of a pair duller. Painted as at full thrust, five times the coasting level.
- **The hub's sixteen windows** burn yellow whatever the drive does, and throw a little light on the collar round them.
- **The rim** carries 548 small white lights, two in five of them dull, in clusters on the ends of thin barrels, two dark
  barrels in every rim block, and a row of fifty short pale dashes on its lower face. Decoration alone: no guns, and shots pass through.
  Every bar of one paint shares one small patch of the atlas (`face_uv`); as strips of their own they took a quarter of the hull's texels.

### Sections and hardpoints

Nine sections: `bridge` (the dome's top), `reactor` (the rest of the core), the rim's four quarters `rim_fore` and `rim_aft`, `_r` and
`_l`, `drive_top`, `drive_belly` (an engine each) and `battery`.

- **Battery:** fifteen `vree_antimatter` cannons evenly round the hub's flat belly ring, 30.6 m out, each a fixed gun looking straight
  down with 10 degrees of swing. The model shows no barrel there, so nothing of a gun is drawn. They turn with the hub.
- **Engines:** two on the ship's upright, one for the lanes on top and one for the belly's. On the upright, the nearest engine to a lane
  is the same however far the ring has turned.
- The four running lights every hull has. No jump point, bay, interceptor or bridge view.

### In the game

| | Xill |
|---|---|
| Hull points | 6 000 |
| Battery | 15 x 1.5 every 0.2 s, 3 km: 112.5 a second. One weapon to its pilot and to who aims at it (`one_weapon`): MAIN WEAPON; the rim blocks are not weapons |
| Drive | gravitic, no plume; its lanes keep a fifth of their light as it coasts (`../engine-light.md`) |
| Jump | by gate |
| Ahead, braking, sideways and up | 12, 12, 4.6 m/s2: it brakes as strongly as it speeds up |
| Top turn rate | 36 deg/s, the raider carrier's; a half turn in 7.2 s (`data/capitals/handling.json`) |

- **An uneven rain.** `uneven` in the weapon's data (`WeaponSpec.uneven`) is the share of its cycle a shot may come late by, drawn from
  the mount's seeded hash; `uneven_clumps` has the battery share five moments a cycle, and each cannon joins one of them. So some bolts
  come alone and some four to six close together, their heads a little apart, and each cannon still fires once a cycle. Many weak shots
  in place of a few strong ones, 75 a second, or the bolts fall too far apart to look like rain (Q446). Each is drawn 88 m long
  (`bolt_length_m` 63). About a hundred are in flight at once from one ship. A clump is one sound.
- **The ball of light.** Every shot sends up a white-green ball under the hub (`BatteryFlare`; the weapon's `flare_*` numbers), which sinks
  at once and lights the hub, the rods round it and the inner belly green, fading outward; a thin cone of added color round the hub turns
  its windows yellow-green. It burns only while the battery fires.
- **It hits nothing level with it or above.** Its captain needs no rule of its own for that: a capital's brain holds its target on the side
  that bears the most damage (`docs/architecture/capital-ships/brain.md` §22.10, "Attitude"), which on this ship is the belly alone.
