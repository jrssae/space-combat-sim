# `ea_warlock` (M10-T24)

The Earth Alliance Warlock-class destroyer at **1 992 m**, drawn from its source model's own shape (the STL path,
`docs/research/stl-as-the-model.md`), with the model's 36 turrets as models of their own that turn and tilt. A dreadnought by its
budget class. **Not in the game yet:** no catalog row, so nobody can pick or meet it, and `build all` leaves it out. The plan and the decisions are in `docs/milestones/m10/T24.md` (the gun plan, Q227, Q234).

| What | Where |
|---|---|
| Generator, the three turrets' models | `tools/procgen/assets/ea_warlock.py` (`ea_warlock`, `ea_warlock_big_turret`, `ea_warlock_small_turret_r`, `ea_warlock_small_turret_l`) |
| The model in the ship frame, thinned, without its turrets | `tools/procgen/parts/ea_warlock_source.py`, on `tools/procgen/core/decimate.py` |
| Sections, kinds of surface, engines, the bay and the docking panels | `tools/procgen/parts/ea_warlock_hull.py` |
| Collision: the inside test, the cells and their hulls | `tools/procgen/parts/ea_warlock_collision.py` |
| The turrets, the bow cannons and the torpedo pods | `tools/procgen/parts/ea_warlock_guns.py`, on `parts/capital_gun_rigs.py` |
| The diamonds, the trim, the baked light, the marks and the lamps | `tools/procgen/parts/ea_warlock_paint.py` |
| Colors and finish | `tools/procgen/styles/ea_warlock.py` |
| The turrets' seats, measured in the model, and their script | `tools/procgen/parts/ea_warlock_data/seats.json`, `tools/refview/ea_warlock_measure.py` |
| Where the collision's hulls are cut, and its script | `tools/procgen/parts/ea_warlock_data/collision.json`, `tools/refview/ea_warlock_collision.py` |
| How low each turret may dip by its bearing, and its script | `tools/procgen/parts/ea_warlock_data/arcs.json`, `tools/refview/ea_warlock_arcs.py` |
| The score against the model | `tools/refview/ea_warlock_score.py` |
| Source model (Git LFS; credit in `docs/third-party.md`) | `assets/source/ea_warlock/EA-Warlock_destroyer_1992m.stl` |
| Tests | `tools/procgen/tests/test_ea_warlock.py` (the build and its rules), `test_ea_warlock_paint.py` |

### Measurements

| | |
|---|---|
| Length, span, height | 1 992.2, 574.8, 303.9 m |
| Triangles (dreadnought budget 150 000) | 84 581 without the turrets; the big one 1 972, a small one 1 251; the far mesh 4 554 |
| Atlas | 4 096 px, 65 cm a texel, 65 % filled; the hull is drawn in four render sections cut at 535, 1 172 and 1 617 m |
| Textures, high and low set | 67 and 27 MB by the manifest |
| Collision shapes | 148 in eleven sections (at most 33 a section); covered 1.0 at 1.5 m, within reach 1.0 at 15 m (99.6 % within 9 m) |
| Build | about 4 minutes and 6.3 GB |

The outline against the source model: IoU **0.999** top, **0.998** side, **0.998** front; twelve cross sections at 0.998 or better.

### What is drawn and how

The model is one welded shell, so nothing in it names a part. Its surfaces are told apart by how flat they are: the big plates of the
upper hull are the **armor** and wear the diamond pattern, every other plate wears the fleet's plating, and all that is not flat (braces,
tanks, pipes, the engines' bells, the two bow cannons) is drawn as fittings. The model is not mirrored and is drawn as it is: the upper bow
cannon lies 23 m to starboard, and the aft fins carry three small turrets to starboard and two to port.

- **Diamonds:** 8 m from point to point, standing on their points along the ship, each a shade of its own (13 % at most) in a seam 30 %
  darker; they lie in each plate's own plane.
- **Trim and light:** the boom's tip yellow with a dark red band behind it; white bars behind the flanks' braces, the torpedo pods'
  recesses amber round their dark tubes, rows of small windows along the shoulders and under the lower block's deck. Two pairs of red
  lamps on the roof and a green one on the bow's crossbar are tip lights the game draws. The name stands on an upper flank plate each
  side, the Earth Alliance emblem on an aft one.
- **Render sections:** the cuts lie where no plate or bar thinner than a cut's inner wall is crossed, so no wall stands in the open
  beside one (`hull_gates.open_walls`).
- **Collision:** the hull has hollows a convex hull would bridge (between a pod and the flank, under the fins, round the bells).
  `tools/refview/ea_warlock_collision.py` lays the ship on a 4 m grid, cuts it into cells until no cell's hull holds open space more
  than about 12 m off the ship, and joins neighbors of one section again where a hull round both is as good. A cell's hull goes round
  the skin it holds and round points inside the ship on the cell's own sides, so a cell deep in the hull is a full block.

### Hardpoints

The capital contract (`docs/assets-capital/shared.md`).

| Weapon | Mounts |
|---|---|
| `ea_particle_cannon_heavy` | `cannon_upper`, `cannon_boom`: the two bow cannons, locked ahead; the boom's starts inside its 26 m deep funnel, 1.7 m off the slanted bottom |
| `ea_torpedo` | `torpedoes_r`, `torpedoes_l`: a pod a side, six tubes each |
| `ea_railgun` | six big twin turrets (`railgun_t1` and the like) |
| `ea_plasma_medium` | six big twin turrets (`plasma_t5` and the like) |
| `ea_particle_cannon_light` | twelve small turrets (`cannon_s2` and the like), for fighters |
| `ea_interceptor` | twelve small turrets (`interceptor_s1` and the like) |

- Every turret turns all the way round, rests the way the model has it, and tilts from 10 degrees below level to 80 above. Where the
  hull stands in the way (a wall beside the seat, a fin, the upper works) its mount has a floor (`floor_deg`, at most twelve points): the
  script sweeps the barrels, 1 m wider and longer than they are, round every bearing against the hull and the turrets beside it as
  they rest, and keeps the lowest tilt that stays clear;
  25 of the 36 have one, up to 59 degrees for the two belly turrets under the fore hull, toward the keel.
  The hull has only the seats; each turret is a model of its own, and a small one has its one barrel on its right or on its left.
- `bays[]`: the launch bay behind the eight-sided panel over the boom's root, twelve Starfuries; it has no hall, and `depth_m` is the
  room taken to lie behind the door. `docking_ports[]`: the oval panel on each flank of the lower block.
- `engines[]`: six, the two on the middle line larger. They are plume engines: dark at rest, and their light is the game's.
- `jump_point`: its own, 2 400 m ahead of the boom's tip.

### Sections

Eleven, each one break-up chunk: `cannons` (the boom and the upper bow cannon), `bridge`, `hangar` (the lower forward hull), `fore`,
`core`, `magazine_r` and `magazine_l` (the torpedo pods), `aft`, `neck` (fuel), `reactor` and `engines`.

### In the game

It waits outside the game. When it returns: its spec among the others in `assets/ships/`, catalog id the same, capital class `dreadnought`, a place
in the Earth Alliance row of `ship_showcase` and in free flight, sounds as the other capitals' placeholders. Its guns and wings stay in
`data/capitals/loadouts.json` and `capitals.json`.

| | Warlock |
|---|---|
| Hull points | 45 000 |
| Jump | its own point |
| Mass | 5.5e8 kg; its inertia is the build's estimate |
| Drive | reaction: 6 m/s2 ahead on six engines, a quarter of it back; sideways and up as its share of the raider carrier's (`data/capitals/handling.json`) |
| Turning | 95 % of the raider carrier's |
| Fighters | 12 Starfuries in two wings of six |

In a pilot's hands the bow cannons and the torpedoes fire on the trigger, a mode at a time; the turrets fire by themselves.
