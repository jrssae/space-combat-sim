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
| Neutron cannons | muzzle (±8.07, 11.74, 26.8) | turned barrels, pulse guns; the shot starts clear of the recess's lip |
| Fusion cannons | muzzles (±56.94 and ±60.74, -10.05, 95.7) | turned barrels, two a pod |
| Wing lights | upper wing's edge along the opening x 12.5 to 33.6; pod's nose; lower wing's root; chin; jaw's tip; beside the belly nozzle | the first is swept through the model's panes on a painted bed; the others are the panes joined; always lit |
| Opening's rim | lower wing's rear edge x 11.5 to 47 | a strip of ours: the model has none, the show does |
| Drive | pod nozzles' mouths (±59, -10.36, 151.05), belly nozzle's (0, -14.72, 138.6) | dark bells; the game draws the light (`engine-light.md`) |
| Docking port | (0, -24.17, 105.5), facing down: the collar's face when it is out, 4 m under the skin | a collar of ours, 1.3 m radius; the belly over it is uncut (below) |
| Bay | mouth z 174, x ±4.85, y -2.6 to 7.35, 34 m deep | our hall: ribs, deck, machines, lamps, back wall |
| Bay door | the tail's own skin over the mouth | uncut while shut; three pieces that part at the tail's tip as it opens (below) |

Left out: the clear covers over the lamps (they hid the light; under the belly's and the tail's a bed closes the skin round the lamps, `source.beds`) and the "5" badges of the show's hull.

## Budgets

59.8 k triangles (class 60 k, so nearly full), one 4096 atlas at 0.127 m a texel, 56 MB (low set 16); far mesh 4.3 k from 2.1 km.
The bay door's plates are on top of that: 9.3 k triangles, drawn only while the door is not shut, on a 1024 atlas (3.5 MB, always on the card).
Collision: 360 shapes, 0.999 of the skin covered.

## Paint

- The sheet `White_Star_Classic_Texture.jpg` says where the veins and the purple fields lie. It is softened by half a meter in cells of space,
  one set for each way a face can look, and a point mixes the cells round it: so no field ends in a hard edge or along a triangle.
- The colors and the fine brush strokes are ours (`isa_whitestar_paint.py`): strokes 7 m long and 0.85 m wide that run through space, pale
  veins through the purple, and a figure per part for how purple it is (`COVER`). The lower wing's root is purple all over.
- The lower wing and the outer half of the upper one wear a net (`NETS`): purple all over with thin pale lines branching through, the
  borders between scattered cells 5 m by 2 m, bent and broken by noise, and 1 to 2 m of bare gray along the edges.
- Colors are measured off the show stills as ratios of deep to pale paint within one still, on spots in the same light, so the still's
  colored light drops out. The level and the metal (0.5) are the sheen study's.
- Shine: the skin is smooth (roughness 0.25) under the whole clear coat, for the show's long, hard, white highlight along the back and shoulders.
- The bow wears the same fine strokes as the rest. The tail between the fins, the door's part of it too, has them as well.
- Guns: blue-gray metal (0x4B5160), about two thirds as bright as the hull beside them. They and the machinery lie on the mesh's `lamps` surface, which holds no light here: so the hexagons
  (0.6 m, in the near tile only) and the sheen stay on the skin.

## The bay's door

Shut, nobody can tell where it is (Q226). So nothing is laid over a seam to hide it: shut, the door is the hull.

- **Shut**, the tail's skin over the mouth is one uncut patch of the hull's own mesh, on the hull's own atlas, with the same coats of paint
  as the skin beside it. It is cut from the tail along the mouth's rim alone, and both sides have the same points and the same normals
  there. It is a surface of its own (`Material.door`: the surfaces `door` and `door_lamps`), so the game can leave it out. Whatever else
  shows the hull (the far mesh, the wreck's chunks, the wireframe, the shadow) has the shut door in it with no work of its own.
- **Two things gave it away (tests hold both):** Godot packs each surface's points on their own as it imports a mesh, which moved the two
  sides of the cut up to 4 mm apart and let dots of light through, so a hull with a door is imported unpacked (`exact_points_sidecar`).
  And nothing else of the hull may touch the door from inside: the walls of the cut and the lip under the plates' edges came through
  the skin as dots too, so they are drawn with the open door alone.
- **Not shut**, the hull leaves those surfaces out (`RenderPiece.show_shut_door`: a material that draws nothing) and the door's node draws
  three pieces where they were (`skin`, `lip`, `wall`), and round the mouth the strip of light (Q249), the walls of the cut and the parts of
  the skin that stay: the underside ahead of the lip and the deck's two narrow strips beside the cabin. The pieces are the same skin cut
  up, in the hull's frame, with its paint and texel, on a 1024 atlas of their own; `parts/isa_whitestar_door.py` writes them beside the
  hull (`isa_whitestar_door*`). Their maps are not streamed (`streamed=False`): they take the skin's place in one frame, and a blurred one
  would show every piece. Inside and at the edges they are plain purple (approved, Q335).
- **Opening** (Q329, Q335), 4 s, one motion of all three that eases in and out (`parts/isa_whitestar_leaves.py`): the tail's tip parts along
  one level seam. The skin over the mouth, one stiff piece 0.4 m thick, rises and slides forward its full length between the cabin's
  roof and the upper wing (`WAY`). The lower lip dips 15 degrees about a hinge at z 184, or a fighter would not clear the tip. The
  cabin's rear wall, window and all, tips up against the ceiling behind it. A 16 m Nial leaves with 0.29 m over the lip and more
  everywhere else.
- **Data:** the door's entry in `hardpoints.json` holds `roll_s`, `mesh` (the plates' maps), `rim` and `plates`, each with its `file`, the
  `joint` it turns about and its `way`: steps of (share of the opening, move in m, how far its aft end has tipped down in degrees).
- **Game:** `BayDoorNode` is every door's clock, lamp and glow; a door with `plates` is a `PlateDoorNode` (each plate's pose from `BayPlate`),
  any other a `ShutterDoorNode`. The hangar, the launch and the landing ask the first alone and do not know which it is.
- **From afar:** past 2.1 km the hull's far mesh is drawn, and that one has the shut door in it, so a door that opens looks shut from there.
  The mouth is about 4 pixels wide at that distance.
- **Known limit:** the hull's own maps are streamed. When nobody has looked at the ship for half a minute and the view cuts straight to its
  stern, the whole ship is blurred for about 3 frames, and the door's outline shows in the blur.
- **As every bay's door** it has no collision shape: the hangar holds a craft until the door is fully open, and the open plates leave the
  way out clear by the tests.

## The docking collar

No still or model shows one, so its place, size and look are ours. In, nobody can tell where it is: the belly is the model's own uncut skin, and
nothing of the collar is drawn. The model has fine creases round z 118 that look like a hatch's edge, so the port lies 10 m ahead of them.

- **Shape** (`parts/isa_whitestar_collar.py`): three sleeves, one in the other, of 1.95, 1.62 and 1.3 m radius, with six shallow lobes round
  (`parts/dock_lock.py`, the outline the Flyer's lock shares). Deep purple walls, violet-gray lips, a thin cool white lamp behind the face.
- **Way:** out in 3 s, 4 m in all, through the skin, which closes round the widest sleeve. While it is in, its lower ends lie 0.5 m or more inside
  the hull. Why 4 m: the Flyer's blades rise a meter over its lock, and its waist and tail lie along the belly.
- **Files:** `isa_whitestar_collar*`, 2.3 k triangles on a 512 atlas, not streamed. The port's entry in `hardpoints.json` holds `collar`
  (`mesh`, `roll_s`, `plates` as the bay door's) and `across`: a craft with its lock on its back may lie along the hull there.
- **From afar** (past 2.1 km, the far mesh) it is not drawn, out or in. It has no collision shape.
- The game's side: [ship docking](../../architecture/capital-ships/ship-docking.md), "Collars that hide".

## In the game

`assets/ships/isa_whitestar.tres`, catalog id the same, capital class `cruiser`. It stands in `ship_showcase`, and free flight offers it.
Sounds are the other capitals' placeholders.

| | White Star |
|---|---|
| Hull points | 25 000, healing by itself (`capitals.json`, `healing`) |
| Neutron laser, on the middle line | the only beam, green: 361 (823 with `damage_scale` 2.28) every 6 s to 8 km |
| Neutron cannons, two | pulse guns: each 8 twice a second to 5 km |
| Fusion cannons, two pairs | each barrel 8 twice a second to 5 km, the two of a pod in turn: a shot every quarter second |
| Interceptors, missiles, mines | none |
| Fighters | 2 Nials, one after the other through the stern |
| Jump | its own point, a 60 s recharge; it fits a jumpgate too |
| Mass | 1.94e7 kg; its inertia is the build's estimate |
| Drive | gravitic (`gravitic_fraction` 0.5): 30 m/s2 ahead, as the Starfury (Q320, `data/capitals/handling.json`), 15 back, sideways and up |
| Turn build-up: pitch, yaw, roll; top rate; a 180 deg turn | 90, 90, 180 deg/s2; 60 deg/s (roll 90), all as the Starfury; 4.1 s |

- **Every gun is locked ahead** (`crossing.locked_ahead`): the four beside the middle line meet on it at the target's range, no nearer than
  119 m. The laser on it has nothing to turn; it is locked for the 25 degree cone in which the helm finds its targets.
- **Weapons in play (Q324):** one green beam, from the lens on the nose, does what three did (200 + 2 x 67 x 6 / 5 every 6 s). The two guns
  beside the middle line fire pulses on the same trigger as the pods'. The guns' damage a second went from 32 to 96: 64 from the pods, twice
  as fast, and 32 from the bow. The beam's green is measured off a still: a yellow-green core a third as wide as its halo. A white flash 16 m wide
  burns on the lens for as long as the beam is shown (Q339, `beam_flash_m`).
- **`fights_bow_on` is set** (`loadouts.json`), as for the Omega: its brain keeps the bow on the target while a gun works, and leads a target
  that crosses.
- **Engine light:** `engine_idle_glow` 0.2, so the nozzles keep a small pale blue glow while it coasts. The belly nozzle stands on the
  middle line and counts for both sides.
- **Docking:** the collar looks straight down from the belly (`ship_docks.json`: any side but a hostile one). The two locks close to 2 cm. The crew shuttle hangs on it nose
  down, the Minbari Flyer lies level under the belly, its nose to the bow. Before it turns, flies off or jumps, the ship casts its visitor off
  ([casting off](../../architecture/capital-ships/ship-docking.md)); unhurried, it keeps still until that is 140 m away, past the reach of the fins.
- **Balance** is M10-T90's. Its damage scale was set for a hull of 8 000 points; with 25 000 it is worth about one Omega.
- **Its two Nials** (16 m) stand nose to tail in the hall with 0.7 m between them, 1.1 m at the walls and over the deck and 1.7 m under the roof. The
  parking stands end about 0.5 m under their bellies. They leave one after the other down the middle (`lanes` 1 in `capitals.json`): side by side they touched.
- **Tests:** `tests/integration/test_isa_whitestar.gd`, `test_whitestar_collar.gd`, `tools/procgen/tests/test_isa_whitestar.py`; its turn in `test_warship_turns.gd`.

## Checks

`parts/isa_whitestar_data/shells.json` (the thinned counts, set by hand, and the cells seen from outside) was measured once; no script in the
repository writes it.

`tools/refview/isa_whitestar_measure.py views|sections|depth|holes|collision|gates|bay`. The solid section score stays under 0.90 where faces
inside the hull are left out or changed (mouth, hall, door); the outline score is the one that counts.

The build log's collision excess of about 10 m is the gap between two collision shapes deep inside the belly, where nothing flies. Outside
the hull no shape stands out by more than 4.3 m (at a fin), so no shot stops in clearly empty space.
