# `ea_warlock` (M10-T24)

The Earth Alliance Warlock-class destroyer at **1 992 m**. Its big shapes are its source model's own (the STL path,
`docs/research/stl-as-the-model.md`). The model was made to be printed small, so its fittings are as thick as a printer needs: 4 m at this
scale and more. Those are cut away, and the same things stand there at a ship's size, measured on the Omega, whose descendant it is. The
model's 36 turrets are models of their own that turn and tilt. A dreadnought by its budget class. The plan and the decisions are in `docs/milestones/m10/T24.md` (the gun plan, Q227, Q234).

| What | Where |
|---|---|
| Generator, the three turrets' models | `tools/procgen/assets/ea_warlock.py` (`ea_warlock`, `ea_warlock_big_turret`, `ea_warlock_small_turret_r`, `ea_warlock_small_turret_l`) |
| The model in the ship frame, without its turrets, thinned | `tools/procgen/parts/ea_warlock_source.py`, on `tools/procgen/core/decimate.py` |
| What the model draws too thick, taken off it, and the openings cut for the bays; the walls behind the cuts | `tools/procgen/parts/ea_warlock_strip.py`; `ea_warlock_caps.py` |
| Sections, kinds of surface, engines | `tools/procgen/parts/ea_warlock_hull.py` |
| Ship's fittings to build with: pipes, girders, tanks, hatches, louvers, dishes, masts, windows, plating | `tools/procgen/parts/ea_warlock_kit.py` |
| The fittings, put together; the ones ahead, the ones aft, and the plating of blank walls | `tools/procgen/parts/ea_warlock_fittings.py`; `_fore.py`, `_stern.py`, `_dress.py` |
| The launch bay and the two recovery bays | `tools/procgen/parts/ea_warlock_bays.py`, on `parts/capital_bays.py` |
| Collision: the inside test, the cells and their hulls | `tools/procgen/parts/ea_warlock_collision.py` |
| The turrets' shapes; the turrets, the bow cannons and the torpedo pods as mounts | `tools/procgen/parts/ea_warlock_turrets.py`; `ea_warlock_guns.py`, on `parts/capital_gun_rigs.py` |
| The diamonds, the trim, the baked light, the marks and the lamps | `tools/procgen/parts/ea_warlock_paint.py` |
| Colors and finish | `tools/procgen/styles/ea_warlock.py` |
| The turrets' seats, measured in the model, and their script | `tools/procgen/parts/ea_warlock_data/seats.json`, `tools/refview/ea_warlock_measure.py` |
| Where the collision's hulls are cut, and its script | `tools/procgen/parts/ea_warlock_data/collision.json`, `tools/refview/ea_warlock_collision.py` |
| How low each turret may dip by its bearing, and its script | `tools/procgen/parts/ea_warlock_data/arcs.json`, `tools/refview/ea_warlock_arcs.py` |
| The score against the model | `tools/refview/ea_warlock_score.py` |
| Source model (Git LFS; credit in `docs/third-party.md`) | `assets/source/ea_warlock/EA-Warlock_destroyer_1992m.stl` |
| Tests | `tools/procgen/tests/test_ea_warlock.py` (the build and its rules), `test_ea_warlock_paint.py`, `test_ea_warlock_caps.py`; `tests/integration/test_ea_warlock.gd`, `test_ea_warlock_bays.gd` (its wing and its visitors) |

### Measurements

| | |
|---|---|
| Length, span, height | 1 992.5, 576.3, 319.5 m |
| Triangles (dreadnought budget 150 000) | 149 763 without the turrets; the big one 3 600, a small one 1 344; the far mesh about 7 000 |
| Atlas | 4 096 px, 72 cm a texel, 61 % filled; the hull is drawn in four render sections cut at 535, 1 172 and 1 625 m |
| Textures, high and low set | 67 and 27 MB by the manifest |
| Collision shapes | 217 in eleven sections (at most 56 a section); covered 1.0 at 1.5 m, within reach 1.0 at 15 m (worst 14.4 m) |
| Build | about 6 minutes and 6.2 GB |

The outline against the source model: IoU **0.981** top, **0.958** side, **0.960** front; eleven of twelve cross sections at 0.91 or better.
The twelfth, across the two bow cannons, has 0.82: our upper barrel is 9 m thick there, the model's 15 (see "What the outline loses").

### What is drawn and how

The model is one welded shell, so nothing in it names a part. Its surfaces are told apart by how flat they are: the big plates of the
upper hull are the **armor** and wear the diamond pattern, every other plate wears the fleet's plating. The model is not mirrored and
is drawn as it is: the upper bow cannon lies 23 m to starboard, and the aft fins carry three small turrets to starboard and two to port.

- **Fittings:** the source's bow cannon, drums, dishes, ball tanks, braces, torpedo jars, neck discs, engine lips, and lugs are cut off
  where they meet a wall (`strip.lifted`), and the wall closed behind them. Ours are drawn in their place: slim barrels with bores, open
  dishes with ribs and a feed on a lattice foot, trusses of pipe, strapped tanks, louvers, hatches with rims, thin engine lips with
  petals and rings in the throat. They are drawn and painted, and shots pass through the small ones to the hull. The big solid ones (the
  bays' frames, the upper cannon and its drums, the torpedo tubes, the neck's flanks, the bells) are modules of their own (`*_frames`)
  with collision hulls round them; each bell has three, so its throat stays open.
- **No panel is seen through** (`core/open_skin.py`): a box cut out of the shell (`strip.CARVES`) names the sides that would be looked into,
  and each gets a wall in the solid's own outline, 15 cm or more behind the cut (`ea_warlock_caps.py`). The torpedo pods are open racks in
  the model; ours have a roof and a floor flush with the pod's skin. Fittings and turrets have their undersides and ends. What the check
  still names are four slivers, 30 m2 in all, under a turret's base and behind the hood's lip. The neck's lattice stays open.
- **From the show's stills:** aft of the coolant pods the neck is an open lattice one can see through; each hall has a pale eight-sided frame
  and four big amber lamps; a red lamp and two red bars stand on the hood over the launch bay; every turret carries thin masts; a
  pale line runs beside each gap in the armor.
- **Blank walls** (`_dress.py`): a wall of more than 600 m2 without diamonds is laid out in bays of 29 m, a quarter of the armor plates'
  pitch, a rib at every other one, and two bays in three hold an access panel, ribs, a louver, cabins' windows, a hatch, or two
  boxes and their line. A clamp crosses the gap between two armor plates every 14 m or so.
- **What the outline loses:** the bow cannon, the dishes, the trusses, and the turrets' barrels are thinner than the model's, so the outline
  score falls there; they are not thickened to win it back. The masts add height.
- **Diamonds:** 8 m from point to point, standing on their points along the ship, each a shade of its own (13 % at most) in a seam 30 %
  darker; they lie in each plate's own plane.
- **Trim and light:** the boom's tip yellow with a dark red band behind it; white bars behind the flanks' braces, the torpedo pods'
  recesses amber round their dark tubes, rows of small windows along the shoulders and under the lower block's deck. Two pairs of red
  lamps on the roof and a green one on the bow's crossbar are tip lights the game draws. The name stands on an upper flank plate each
  side in the pool of a flood lamp 12 m out on an arm over it (`paint.NAME_FLOOD`; `shared.md`, `marks[]`), the Earth Alliance emblem on an
  aft one.
- **Colors from the Omega and the Nova** (`styles/ea_warlock.py`): along the neck's flanks six pairs of red coolant pods, the Omega's
  red, in dark seats, with a yellow stripe ahead of them. The turrets and the upper cannon are gunmetal, darker and more metallic than any
  plating; the turrets have it on every part (`turret_style`). Each engine bell has the Nova's red band and blue collar, each tank
  its pale coat and one red ring, and the hoists and every other guide bar before the recovery bays its yellow. The plating keeps its gray.
- **Render sections:** the cuts lie in the gaps between the armor plates and just behind the engine block's face, and the walls hung in
  a cut stay inside what it cuts (`walls_inside`), so none stands in the open (`hull_gates.open_walls`).
- **Collision:** the hull has hollows a convex hull would bridge (between a pod and the flank, under the fins, round the bells).
  `tools/refview/ea_warlock_collision.py` lays the ship on a 4 m grid, cuts it into cells until no cell's hull holds open space more
  than about 12 m off the ship, and joins neighbors of one section again where a hull round both is as good. A cell's hull goes round
  the skin it holds and round points inside the ship on the cell's own sides, so a cell deep in the hull is a full block. The bays'
  halls, the space before the launch bay's mouth, and the places of the print's parts are listed as open (`HOLLOWS`), and no cell
  fills them.

### Hardpoints

The capital contract (`docs/assets-capital/shared.md`).

| Weapon | Mounts |
|---|---|
| `ea_particle_cannon_heavy` | `particle_r`, `particle_l`: the two big drums side by side over the launch bay, one beam each from the drum's round mouth, locked ahead; drawn yellow, broader and brighter than the Omega's red beams, with a glow where they strike |
| `ea_torpedo` | `torpedoes_r`, `torpedoes_l`: a pod a side, six tubes each, all twelve loaded at the start, 48 rounds in all. Each round leaves its own tube; the head that shows in a loaded tube is a model of its own, `ea_warlock_torpedo`, and an empty one is a dark bore |
| `ea_railgun` | six big twin turrets (`railgun_t1` and the like) |
| `ea_plasma_medium` | six big twin turrets (`plasma_t5` and the like) |
| `ea_particle_cannon_light` | twelve small turrets (`cannon_s2` and the like), for fighters |
| `ea_interceptor` | twelve small turrets (`interceptor_s1` and the like) |

- The two beams only turn inward, from straight ahead to their nearest crossing on the middle line, and clear the boom and the long barrel all that way.
  A cone is not open to them: the long barrel's end lies 3 degrees over the starboard drum's line.
- Every turret turns all the way round, rests the way the model has it, and tilts from 10 degrees below level to 80 above. Where the
  hull stands in the way (a wall beside the seat, a fin, the upper works) its mount has a floor (`floor_deg`, at most twelve points): the
  script sweeps the barrels, 1 m wider and longer than they are, round every bearing against the hull and the turrets beside it as
  they rest, and keeps the lowest tilt that stays clear;
  21 of the 36 have one, up to 42 degrees for a small turret beside a high wall (`interceptor_s14`).
  The hull has only the seats; each turret is a model of its own, and a small one has its one barrel on its right or on its left.
- `bays[]`: three, and each says what it is for (`launches`, `recovers`; `docs/architecture/capital-ships/carrier-launch.md`, "Roles").
  `bay_fore`, in the bow, only launches: the 12 Starfuries, three abreast; its mouth is the Omega's, 66 by 32 m, its hall 220 m deep. They
  start on catapult rails 8 m high, so they pass over the blocks on the boom's root, and fly straight on under the upper cannon before
  they turn out of their lanes (`straight_m` of `carrier_launch`). No craft comes home to it. `bay_side_r` and `bay_side_l`, one in each flank under the braces, 60 by 30 m and 58 m deep: fighters come
  home to both at once, and the shuttles and a visiting player's craft go in and out there. Each holds two Starfuries' berths, a crew
  shuttle's, and a visitor's, which fits a Kestrel. Each has a door that is shut while nothing passes.
- `engines[]`: six, the two on the middle line larger. They are plume engines: dark at rest, and their light is the
  game's, deep red with a pink heart (`engine_heart_white`), as the show's still has it.
- `jump_point`: its own, 2 400 m ahead of the boom's tip.

### Sections

Eleven, each one break-up chunk: `cannons` (the boom and the long upper barrel, which fire nothing: a hit there costs the ship no weapon; and it is no longer toughened as a gun section; the drums with the beams are in `bridge`, tough by its kind), `bridge`, `hangar` (the lower forward hull with the bays), `fore`,
`core`, `magazine_r` and `magazine_l` (the torpedo pods), `aft`, `neck` (fuel), `reactor` and `engines`.

### In the game

`assets/ships/ea_warlock.tres`, catalog id the same, capital class `dreadnought`. It stands in the Earth Alliance row of
`ship_showcase`, behind the Hyperion, and free flight offers it. Sounds are the other capitals' placeholders.

| | Warlock |
|---|---|
| Hull points | 53 000 |
| Jump | its own point |
| Mass | 5.5e8 kg; its inertia is the build's estimate |
| Drive | reaction: 7 m/s2 ahead on six engines, three fifths of it back (Q740); 2.2 sideways and up (`data/capitals/handling.json`) |
| Turning | 18 deg/s, reached in 3.1 s; a half turn in 14.3 s |
| Craft | 12 Starfuries in two wings of six, and two crew shuttles |
| Names | its own 49 (`data/ships/names.json`), painted on an upper flank plate each side |

In a pilot's hands the drums' beams and the torpedoes fire on the trigger, a mode at a time; the turrets fire by themselves.
