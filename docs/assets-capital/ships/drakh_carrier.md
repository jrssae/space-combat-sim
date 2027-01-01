# The Drakh carrier

`assets/generated/drakh_carrier` and its three gun pods `drakh_carrier_pod_bow`, `drakh_carrier_pod_stern_upper`,
`drakh_carrier_pod_stern_lower`. Class `dreadnought`. Generator `tools/procgen/assets/drakh_carrier.py`, its parts
`parts/drakh_carrier_*.py`, its style `styles/drakh_carrier.py`.

## Reference

- "Drakh carrier" by Badhaircut55 (Thingiverse thing:4322810, CC BY-NC-SA), in `assets/source/drakh_carrier/` (Git LFS): 2 448
  triangles in 42 shells, a rough model. `tools/refview/drakh_carrier_measure.py` sorts its shells into body, ribs, pods, necks and
  mast and writes `parts/drakh_carrier_data/shells.json`; the build reads the body's shells from the model itself.
- Length 7 000 m (Q67). Axes `--right=-x --up=+z --aft=+y`: the bow is the end with the horns and the snout (Q264).
- Ship's frame: x starboard, y up from the middle of the model's box, z aft from the horns' tips, m. Box 2 155 x 1 060 x 6 882: the
  horns' last meters are thinner than the build's grid.
- The rough model is rounded to the show's pictures: its flat facets and creases are smoothed by 0.4 of the local half thickness
  (10 to 120 m), so the outlines pass and the sections through its flattest parts do not (Scores).

## Parts

| Part | Where (starboard) | How built |
|---|---|---|
| Head, horns, snout, fang, back, belly, arms and hooks | the whole outline | the model's body shells as one distance field on an 8 m grid (`parts/drakh_carrier_body.py`), smoothed, mirrored; thin parts drawn 3 m fatter so the grid keeps them |
| Ribs | five on the back, z 2 714 to 3 615, at x 0, 118, 238 | the model's rib shells, softened and melted into the body |
| Mast | cap 117 x 48 x 279 at (0, 487, 1 365) on a stem 24 thick | an ellipsoid on a blade |
| Snout beam | `beam_snout`: a dish 164 x 84 across and 24 deep in the snout's tip, z about 640, y about 190 | `mouth()` in `parts/drakh_carrier_hull.py`, cut into the body field; dark with a faint teal floor; the beam starts on the floor |
| Gun pods | bow (513, 489, 1 898), 336 long, 86 thick; upper stern (227, 365, 5 923), 210 x 58; lower stern (437, 158, 5 873), 214 x 58 | models of their own that turn and tilt (Guns); the hull holds the necks they stand on, narrowed under each to a seat a fifth of the pod's thickness long |
| Recesses | forty: 5 across (x 0, 190, 380) by 8 along (z 2 245 to 4 135, every 270), each 124 x 228, 24 deep, walls sloping over 34 | `recess_depth()`, added to the body field; a tone darker than the belly |
| Drive | the arms' inner faces, z 4 520 to 6 660 | no nozzle and no plume: teal light that follows the thrust, faint at rest (Q252) |
| Windows | round the fang's root and on its flanks, z 1 180 to 2 260 | white, 4 x 9 m, in deck rows 44 m apart, lit in runs of five |

## Finish

The skin looks wet (`parts/drakh_carrier_paint.py`, `FINISHES`; `styles/drakh_carrier.py`, `GLOSS`, `FINISH`): each hexagon scale (72 m) is
glossy, roughness 0.36 to 0.48 from scale to scale, with a rim 7 m wide that is up to 0.30 duller. So the scales show inside the star's
highlight and hardly outside it. The hollows, the recesses, the drive faces and the fittings are dull (0.9). Only the roughness map
carries this; the paint has no highlight in it.

## Guns

One steady blue-green beam from the snout, as strong as six (Q264, Q287), and six pods that each fire a smaller one from two barrels (Q732); no light guns.

- **Beam.** `drakh_beam`: sustained, 150 a second for 4 s of every 8, 8 km, 12 m wide as drawn (Q690), swinging 30 degrees off the bow.
  Its mouth sees a clear cone of 34 degrees, and no pod can come ahead of it.
- **Pods.** `drakh_pod_beam`, the raiders' beam in small: 19.5 a second for 1.5 s in every 3.3 s (8.9 a second over the cycle, as the bolts it replaced),
  4 km, against fighters and capitals alike, the same colors and traveling pulses, 7 m wide over both barrels. A pod is a housing (`gun_houses`) its beam
  rides on. It turns 25 and tilts 20 degrees a second, takes only what its arc reaches with the hull out of the way (`beam_kernels/pod.rs`), and fires by itself
  on a pilot's ship too. Each pod turns as a whole about the line its neck comes in along (up for the bow and
  upper stern pods, off the ship's side for the lower stern pods, which sit on the ends of side arms) and its two barrels tilt on
  a pin in its nose (`parts/drakh_carrier_guns.py`, `docs/architecture/capital-ships/turning-guns.md`). One model serves both
  sides, so the barrels lie in the pod's middle plane and along it; the model's upper stern barrels stand 19 m off it and 10
  degrees apart.

| Pods | Rest | Turn (from dead ahead toward out) | Tilt |
|---|---|---|---|
| bow, 2 | ahead | all the way round | 0 to 60 |
| upper stern, 2 | aft | -60 to 240 | 0 to 60 |
| lower stern, 2 | aft | 150 to 330 | -5 to 60 |

Free of the hull over 99 % (bow), 99.7 % (upper stern) and 89 % (lower stern, whose inboard quarter looks at the arm) of their arcs (`tools/refview/drakh_carrier_guns.py`). At every pose a pod and its barrels stay more than 20 m off the hull and the other necks, on their own side of the ship and behind the mouth; the upper stern pair come no nearer than 34 m to each other.

## Fighters

Forty Drakh raiders (Q264, Q318; `drakh_raider`, 200 x 102 x 97 m), one a recess: cradle `cradle_<row>_<column>` holds its raider
nose to the bow and 8 degrees nose down, its middle 55 m under the skin; it drops straight down and comes back from 260 m below. Each row of five is a wing, eight in all (Q732). A pilot sends as many as they like; they form up on both flanks below the keel; a captain sends one wing at
a time unless a fleet or scenario says otherwise (`out_at_once`). The others
hang in sight, each its far mesh ([carriers launch and recover](../../architecture/capital-ships/carrier-launch.md) "Warships on racks").

## Game data

- `assets/ships/drakh_carrier.tres`: 4.85e9 kg, hull 24 000, gravitic drive with no plume (the arms' inner faces are its `drive` surface,
  painted as at full thrust; coasting shows 0.085 of it). `data/capitals/handling.json` gives
  it 3 m/s² ahead and at most 6 degrees a second, which it takes 6 s to reach: half a turn lasts 38 s. Only the Explorer is as cumbersome. It opens its own jump points and fits no gate (Q67).
- `data/capitals/loadouts.json`: 1 `drakh_beam`, 6 `drakh_pod_beam`, 40 `drakh_raider`.
- Balance (`tests/balance/fights.json`, five places each): alone against an Omega and against a Narn platform the pods changed nothing. With her raiders against two
  Omegas (`N10r`) she still loses in about 160 s, and leaves them 78% of their hull where four raiders and a 30 s pause left them 96%.
- Damage sections: bow (bridge, 0.26), belly (hangar, 0.30), stern (reactor, 0.20), arm_r and arm_l (engine, 0.12 each).

## Budgets

- Mesh: 133 880 triangles drawn (the hull 122 600, the six pods 11 280) of the class's 150 000, in four slices cut at z 2 380, 4 000, 5 500; each pod 1 880. Far mesh 4 500
  triangles from 55 km.
- Texture: one 4 096 px atlas for the whole hull (2.1 m a texel; 56 MB, 16 MB at low detail) of the class's four, and a 1 024 px
  near tile of 16 m; each pod one 1 024 px atlas.
- Collision: 67 convex shapes of the 96 allowed (the horns and the fang have hulls of their own; each neck a capsule), every point of the skin within 45 m of one (worst 28 m) and 99.5 % of their surface within 120 m of the skin. A pod is a capsule, its barrels two tubes.

## Scores

Against the model (`tools/refview/drakh_carrier_score.py`, the pods at rest on their mounts; need 0.90 and 2 %):

- Outlines: top 0.974, side 0.935, front 0.941. Length, width, height: 0.983, 1.000, 0.996.
- Sections: 11 of 17 pass (z 1 500 to 5 400, 6 500, 6 850, the middle line, the deck at y 100: 0.900 to 0.971). Under: z 150
  0.614 (the horns' tips, a few meters thick), z 400 0.884, z 700 0.865, z 1 100 0.862, z 6 000 0.877, the arm at x 900 0.899:
  the model's flat facets and creases, rounded as asked.
- One hull in one piece; no flicker at LOD0.

## Tests

`tools/procgen/tests/test_drakh_carrier.py` (build, frame, slices, loadout, cradles, budget, outlines, the pods' rigs and
their clearances), `tests/integration/test_drakh_carrier.gd` (spawns with its beam, pods and forty places; turns slowest but for the Asimov and the Vorlon heavy cruiser; its
beam and its stern pods hit; opens its own point; dies by its plan).
