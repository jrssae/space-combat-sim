# The Narn G'Quan

`assets/generated/narn_gquan`. Class `capital`. Generator `tools/procgen/assets/narn_gquan.py`, its parts `parts/narn_gquan_*.py`.

## Reference

- badhaircut55's Narn G'Quan, CC BY-NC-SA (https://www.thingiverse.com/thing:4364092), in `assets/source/narn_gquan/` (Git LFS): 542
  shells, a third of them open, all passing through each other. The hull is this mesh; what is built from it keeps its license.
- Length 1 200 m (`chart-lengths.md`), 1.2 m a unit. Axes `--right=-x --up=+z --aft=+y`: the forked end is the bow.
- Ship's frame here: x starboard, y up, z aft from the bow's two tips, m. Box 754.3 x 164.7 x 1 200.
- The show's stills lead where they differ from the model: round red caps on the bow tubes, violet-white engines, the paint.

## Parts

| Part | Where (starboard) | How built |
|---|---|---|
| Hull, fork, wings, arms, tails | the whole outline | the model's shells as they stand; the open end of each is hidden in the one it runs into |
| Heavy laser | lens (52.6, -1.8, 112.9) in the bow tube, one a side | our red cap, 14 m long, with a lens (still 01) |
| Particle cannons | wingtip pod, muzzle (354.1, -5.5, 569.5) | the model's nine barrels; the two marked in `hardpoints.json` fire |
| Energy mines | the aft tips of the two red tails (82.6, -1.9, 1 200): the ship's hindmost points, clear of the engines' exhaust | the model's tails; no part of their own |
| Fighter halls | mouths (0, 4.8 and -13.8, 168.8), 44.7 x 15.5 m, 136 m deep, one over the other | the model's halls with our fittings and rim lamps |
| Magazine, bridge pods | z 324 to 488; over and under the hull z 362 to 649 | the model's; the dome turned smoother |
| Stern trench, reactor house | z 623 to 870 | the model's boxes, pipes and posts; open right through between them, as the model is |
| Engines | three, nozzles z 869 to 1 062 | the model's, turned about their axes; the game draws the light (`../engine-light.md`) |

- **Changed in the model:** six pipes moved 0.32 m to meet their neighbors; a 0.35 m rim on four green panels that hovered off the hull;
  coplanar faces set apart; undersides for the stern trench's two floor boxes and the house; fore ends for the tails. Left out: the halls' four
  doubled linings and two loose triangles.
- **Stars show through the stern trench** (z 690 to 826): that is the ship's shape. Only a face seen from behind is a hole
  (`narn_gquan_rays.py`: none).
- **Render sections** are cut at z 320, 620 and 866. 870 would leave slivers of the nozzles' fins, which start at 868.6. The cuts cross thin
  arms and pipes, so the walls that hide the joints are held inside the hull (`walls_inside`): hung freely, 3 200 m2 of them would stand in
  the open and flash.
- **Far mesh** (`parts/narn_gquan_far.py`): a pod's nine barrels came out as one white wedge and the trenches' chrome pipes as flat faces
  that flash like mirrors. So the barrels are left out, and the far paint is held at roughness 0.65 or more and metallic 0.35 or less, darkened
  where it loses metal, since bare metal looks dark against space.

## Budgets

55 147 triangles in one 4096 px atlas (0.59 m a texel), 66.7 MB of textures (26.7 MB in the low set); the files take 40 MB on disk. The far mesh
has 4 146 triangles and takes over 9.5 km out, where the outline matches to 0.96 or better. 153 collision shapes in 14 sections, 22 at most in one.

## Paint

- Colors are measured off the show's stills as ratios between spots in the same light; the pattern and all maps are ours
  (`parts/narn_gquan_marks.py`, `styles/narn_gquan.py`). Red plates with darker zigzags, green bands and panels, an amber bulkhead.
- The red trim's metal is low (0.15): higher, it mirrors the dark sky and the red goes brown.
- Trenches are darkened by depth and by how much of the sky a face sees (`parts/narn_gquan_shade.py`).
- Only the lower pod's four lamps shine; its slats are dark metal. No light of the engines is painted.

## In the game

`assets/ships/narn_gquan.tres`, catalog id the same. It stands in `ship_showcase`, and free flight offers it.

| | G'Quan |
|---|---|
| Hull points | 33 000 |
| Heavy laser, two | each aims itself up to 30 degrees off the bow, any way round, at 3 deg/s; the hull stops 20 % of each one's cone, on its outer side |
| Twin particle cannon, two | one a wingtip pod, with the same cone at 20 deg/s, nearly all of it clear of the hull (1 % at its edge, inward); two shots a second each; a bolt takes two interceptor pulses |
| Energy mines, two racks | dropped astern from the tips of the tails, one each every 20 s |
| Interceptors, turrets | none: the model's six light turrets are left out (Q225) |
| Fighters | 24 Frazi, 12 a hall |
| Jump | its own point |
| Mass | 5.75e8 kg; its inertia is the build's estimate |
| Drive | reaction: it flips to brake; 9 m/s2 ahead, 3.8 to the side |
| Turns | at up to 26 deg/s, a half turn in 10.3 s (`data/capitals/handling.json`) |

- **Every gun has a cone of 60 degrees** (Q656; `aim_cones` in `loadouts.json`, 30 either way) round the line its hardpoint is locked to. On a target
  dead ahead all four lines meet; off the bow each fires that bears and is clear of the hull. **`fights_bow_on` is set**, since only there do all four
  bear and none is hidden: 9 degrees off, a tube's outer wall begins to stand in its laser's way.
- **In a pilot's hands** the lasers and the cannons turn to the selected target inside the cone (`swinging_beams`, `on_trigger`), the sight stands on the
  laser's line, and the HUD says `IN ARC` or `OUT OF ARC` for the cannons. With nothing selected, or outside the cone, they fire straight ahead.
- **A captain's lasers burn the middle of a warship**, as they did while locked ahead, not the part it has named; they take the part on an order to fire
  on it, and on a station. On the part they did a quarter less to an Omega's hull points, and the Omega won 10 of 10.
- **Its damage scale stays at 0.71.** Over 0.711 the lasers do more a second than the cannons, and the captain then fights at the lasers' range, 5 km off,
  where the cannons never fire.
- **How many Frazi:** a spawn's `fighters` says (`docs/missions/scenario-schema.md`): a number, or `"chance"` for one of the loadout's
  `chance_fighters` (12 or 24) by a seeded hash of the ship. Without it, 24. The balance fights hold 12.
- **Engine light:** `engine_idle_glow` 0, so the nozzles are dark while it coasts.
- **Launch (Q243):** the lasers' beams start 53 m either side of the halls and meet on the target ahead; one holds its fire for a craft in its line. So a bay's `break_up` (1 up, -1 down) sends each
  craft up out of the upper hall, down out of the lower, as soon as it is clear of the mouth; one coming home waits on that side and comes in
  below or above the beams (`BayHolds`). The lane runs 1.5 m off the hall's middle on that side (`berth_height_m`): a Frazi 11 x 4.6 x 22 m
  then has 3.4 m to the hall. A returning craft is taken in 200 m out (`approach_m`), so that it is level before the hall's roof.
- **Docking:** no port of its own; a craft may take a berth in a hall (`ship_docks.json`: any side but a hostile one).
- **Balance** is M10-T90's.
- **Sounds:** the cannons have the medium gun's; the lasers and mines have none of their own yet.
- **Tests:** `tests/integration/test_narn_gquan.gd`, `test_aim_cones.gd` (the cones), `tools/procgen/tests/test_narn_gquan.py`; its turn in `test_warship_turns.gd`.

## Checks

- `tools/refview/narn_gquan_measure.py` writes `parts/narn_gquan_data/shells.json` (every shell, its box and its section),
  `narn_gquan_collision.py` writes `collision.json` (the cells the collision hulls are cut by).
- `tools/refview/narn_gquan_score.py shapes|sections|regions|controls`: the outline, 16 cross-sections and nine close-up regions against the
  model. `controls` replaces a part by a plain box and expects the score to fall; for the barrels, pipes, rack frames and tails it does not, so
  those four are held by their own sections and by the test's boxes, not by the region score.
