# The ISA White Star

`assets/generated/isa_whitestar`. Class `cruiser`. Generator `tools/procgen/assets/isa_whitestar.py`, its parts `parts/isa_whitestar_*.py`.

## Reference

- Chris Kuhn's White Star, CC0 (https://www.facebook.com/share/p/1ChAVAnDbf/), in `assets/source/isa_whitestar/` (Git LFS): 357 996
  triangles, two texture sheets. The hull is his own mesh, thinned; nothing is measured off a second model.
- Length 268 m (`chart-lengths.md`), 0.32291 m a unit. Axes `--right=+x --up=+y --aft=+z`: the canopy's panes look to -z, the nozzles to
  +z, the canopy stands on +y; the guns' twins agree across x = 0.
- Ship's frame: x starboard, y up, z aft from the bow's tip, m. Box 129.3 x 46.3 x 268.0.

## Parts

| Part | Where (starboard) | How built |
|---|---|---|
| Bow, jaw, spine, wings, pods, fins, canopy | the whole outline | the model's skin, thinned; shaded with the fine model's normals; no hidden face is left out, or a joint opens |
| Mouth, recesses, pod ends | z 8 to 76 | the model's machinery, thinned; black in its depth; the ribs behind the lower lip stand 0.35 m farther in |
| Neutron laser | lens (0, 4.45, 8.6), one, ahead | lens in the mouth; beam 1.7 m wide |
| Neutron cannons | muzzle (±8.07, 11.74, 26.8) | turned barrels; beam 1.2 m wide, half a meter clear of the recess's lip |
| Fusion cannons | muzzles (±56.94 and ±60.74, -10.05, 95.7) | turned barrels, two a pod |
| Wing lights | upper wing's edge along the opening x 12.5 to 33.6; pod's nose; lower wing's root; chin; jaw's tip; beside the belly nozzle | the first is swept through the model's panes on a painted bed; the others are the panes joined; always lit |
| Opening's rim | lower wing's rear edge x 11.5 to 47 | a strip of ours: the model has none, the show does |
| Drive | pod nozzles' mouths (±59, -10.36, 151.05), belly nozzle's (0, -14.72, 138.6) | dark bells; the game draws the light (`engine-light.md`) |
| Docking port | (0, -19.95, 116), facing down | a collar of ours, 1.3 m radius |
| Bay | mouth z 174, x ±4.85, y -2.6 to 7.35, 34 m deep | our hall: ribs, deck, machines, lamps, back wall |
| Bay door | just inside the mouth | the game's roll-up shutter; the show's sliding door is below |

Left out: the clear covers over the lamps (they hid the light) and the "5" badges of the show's hull.

## Budgets

59.3 k triangles (class 60 k), one 4096 atlas at 0.125 m a texel, 56 MB (low set 16); far mesh 4.3 k from 2.1 km.
Collision: 360 shapes, 0.999 of the skin covered.

## Paint

- The sheet `White_Star_Classic_Texture.jpg` says where the veins and the purple fields lie. It is softened by half a meter in cells of space,
  one set for each way a face can look, and a point mixes the cells round it: so no field ends in a hard edge or along a triangle.
- The colors and the fine brush strokes are ours (`isa_whitestar_paint.py`): strokes 7 m long and 0.85 m wide that run through space, pale
  veins through the purple, and a figure per part for how purple it is (`COVER`). The lower wing's root is purple all over.
- The lower wing and the outer half of the upper one wear a net (`NETS`): purple all over with thin pale lines branching through, the
  borders between scattered cells 5 m by 2 m, bent and broken by noise, and 1 to 2 m of bare gray along the edges.
- Colors are measured off the show stills as ratios of deep to pale paint within one still, on spots in the same light, so the still's
  colored light drops out. The level, the metal (0.5) and the roughness (0.45) are the sheen study's.
- The bow wears the same fine strokes as the rest. The tail between the fins, the door's part of it too, has them as well.
- Guns: blue-gray metal (0x4B5160), about two thirds as bright as the hull beside them. They and the machinery lie on the mesh's `lamps` surface, which holds no light here: so the hexagons
  (0.6 m, in the near tile only) and the sheen stay on the skin.

## The bay's door

**In the game** a roll-up shutter closes the mouth, the door every other bay has: 11 slats, 9.7 x 9.95 m, 0.4 m inside the mouth
(`bay_door`). The hangar opens it for a craft and shuts it behind; the light round the mouth comes on with it.

**The sliding door of the show is built, not played.** `tools/procgen/assets/isa_whitestar_door.py` makes the tail's 31 plates and the way
each takes. It needs new game code: nothing yet moves plates along ways of their own. Until then it is no registered asset.

- Shut, it is the tail's own skin: both sides of every cut have the same points, and the hull runs on 16 cm under the door.
- Opening: the plates drop 0.18 m, follow one another edge to edge round the port flank and part into a stack once inside. The cabin's rear
  wall folds in six plates against the cabin's port side, drops below the deck above and slides into the port flank. The tail's bar draws
  into its port stub.
- `mesh.joints` and the manifest's `door.plates` hold each plate's way; a step's fourth figure is a roll about the ship's length.
- The hull's far mesh has the shut door in it; the near one shows the shutter where the plates would be.

## In the game

`assets/ships/isa_whitestar.tres`, catalog id the same, capital class `cruiser`. It stands in `ship_showcase`, and free flight offers it.
Sounds are the other capitals' placeholders.

| | White Star |
|---|---|
| Hull points | 25 000, healing by itself (`capitals.json`, `healing`) |
| Neutron laser, on the middle line | 200 (456 with `damage_scale` 2.28) every 6 s to 8 km |
| Neutron cannons, two | each 67 (153) every 5 s to 6 km |
| Fusion cannons, two pairs | each barrel 8 every second to 5 km |
| Interceptors, missiles, mines | none |
| Fighters | 2 Nials, one after the other through the stern |
| Jump | its own point, a 60 s recharge; it fits a jumpgate too |
| Mass | 1.94e7 kg; its inertia is the build's estimate |
| Drive | gravitic (`gravitic_fraction` 0.5): 8 m/s2 ahead, the hardest of all capitals (the next have 4), 4 back, sideways and up |
| Turn build-up: pitch, yaw, roll; top rate; a 180 deg turn | 75, 75, 135 deg/s2; 54 deg/s (roll 81); about 4 s |

- **Every gun is locked ahead** (`crossing.locked_ahead`): the four beside the middle line meet on it at the target's range, no nearer than
  119 m. The laser on it has nothing to turn; it is locked for the 25 degree cone in which the helm finds its targets.
- **`fights_bow_on` is set** (`loadouts.json`), as for the Omega: its brain keeps the bow on the target while a gun works, and leads a target
  that crosses.
- **Engine light:** `engine_idle_glow` 0.2, so the nozzles keep a small pale blue glow while it coasts. The belly nozzle stands on the
  middle line and counts for both sides.
- **Docking:** the collar looks straight down from the belly; the crew shuttle mates with it, nose down (`ship_docks.json`: any side but a
  hostile one). Not built yet: the collar that shows only when a craft comes, and the Flyer's lock, which its own model lacks.
- **Balance** is M10-T90's. Its damage scale was set for a hull of 8 000 points; with 25 000 it is worth about one Omega.
- **The Nial of today** is 22 m long: two do not fit nose to tail in the hall, and its fin's tip dips 0.6 m into the deck. M10-T114's 16 m
  Nial fits.
- **Tests:** `tests/integration/test_isa_whitestar.gd`, `tools/procgen/tests/test_isa_whitestar.py`; its turn in `test_warship_turns.gd`.

## Checks

`parts/isa_whitestar_data/shells.json` (the thinned counts, set by hand, and the cells seen from outside) was measured once; no script in the
repository writes it.

`tools/refview/isa_whitestar_measure.py views|sections|depth|holes|collision|gates|bay`. The solid section score stays under 0.90 where faces
inside the hull are left out or changed (mouth, hall, door); the outline score is the one that counts.

The build log's collision excess of about 10 m is the gap between two collision shapes deep inside the belly, where nothing flies. Outside
the hull no shape stands out by more than 4.3 m (at a fin), so no shot stops in clearly empty space.
