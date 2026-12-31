# Station assets: Maintenance bots and cargo

## Maintenance bot (for T11)

A few metres across (the sheet gives no scale; a Starfury is 9.8 m long, so 3 to 5 m reads right). Two curved shell halves side by
side like a split egg, each a long blue-violet pod (#746FBA lit, #6662B5 mid, close to the drum's blue) with a yellow-orange band round it
(#C0A866) and a painted number ("9"). A grey truss body joins them along the middle. Below: two jointed manipulator arms (three segments
each) ending in claw grippers, and a sensor head under the front centre with a green lens. Panel lines on the shells, grey
trusses (#A29E9B lit, #83807D mid), dark joints #33312F. Colours read off the sheet's render (lit).


### As built (M7-T11)

`tools/procgen/assets/maintenance_bot.py` (style `styles/maintenance_bot.py`, generator 1; 2 348 triangles, 4.6 x 3.1 x 3.5 m,
one 1 024 px atlas at 1.2 cm a texel, 5 s to build). Two flattened egg shells with two ochre bands each and a painted 9 on the back,
a grey truss beam with cross braces, three amber lamps and a small dish, a sensor head under the front with a green lens, two
three-segment arms with claws (one reaching fore, one aft) and six little thrusters whose throats glow under thrust. A metal finish
(`extra["metal_finish"]`: shells metal 0.5 at roughness 0.42, truss 0.8 at 0.34, roughness stepping plate to plate, dirt rougher and
duller). No collision: the bot is ambient. Colours are the sheet's lit values (shell #6662B5, band #C0A866, truss #83807D, joints
#33312F). Reference, as for the station: inspiration only, nothing traced.

The crew's ways round the station are data, `data/station/bot_points.json` (read by `BotData`, M7-T35; T11's eight loops are gone):
the tunables (a pool of 12, 3 to 6 on patrol, up to 12 repairing at 10 hp/s, speeds and waits), the roads (the trunk out of the cargo
bay past the bow, the high road at y 640 over the spine, the low road at y -500 under the drum), the six patrol areas, the drum's
riding radius along its green zone (355 to 360 m: the spine's underside leaves 20 to 38 m there and only 9 m over the forward drum and
the aft band, so no bot rides those) and each section's work spot. They were fitted against the drawn triangles (least distance 12.3 m
at the bay's mouth, the drum's riding line 14 m over a full turn, the gate's arms 34 m) and `tests/unit/test_bot_routes_clear_of_hull.gd`
holds it on every build of the station. Move a road or a spot only with that test. A grid mount is worked close, `mount_offset_m` out
along its up; the bot gets on the drum or leaves the high road `mount_approach_m` (70 m) out along that up and flies straight in, so
it never slides along the hull, and the test checks that leg too (on the drum: the drum where it landed, the frame all the way round).

## Cargo pods move the cargo (M7-T34)

The freighters' cargo is carried by cargo pods (the 6 m craft of M7-T33, `cargo_pod_craft`), not maintenance bots; the bots are the
station's repair crew only (M7-T35). `CargoPodFleet` (a child of the station beside `Bots`) holds the craft (`CargoPodCraft`: the
skinned `CargoPodRig` on a node following its `CargoPodMotion`); they hang from the frame, launch from just inside the cargo bay's back
wall (z -3 505, where a pod is hidden) and land there, and heed the crew's alarm log. T30's plan is unchanged in shape:
`CargoFerryPlan.for_freighter` gives each block a `CargoTrip` (lift, slide aft, onto the bay's line, in past the back wall; tanks
turned onto their side 120 m long, done 80 m short of the mouth), one pod a Saturn 3 block, two a long block or tank.

What changed for the craft:

- **The hold.** A pod holds an end face at its centre with both hands, nose to the block: its centre `HOLD_REACH_M` (3.85 m: the
  grip points 3.7 m ahead of the craft's centre with the arms out, plus a 0.15 m gap) off the face and 0.40 m above its middle (the
  hands hang below the craft's centre line), turning with a tank as it rolls. T30's bot hovered 8 m off. `test_cargo_pod_grip` holds
  the constants to the drawn rig's `grip_point()`.
- **The approach.** Each pod's way out ends with a straight 10 m leg in along the block's axis (`APPROACH_IN_M`), so it comes
  nose first; backing off after letting go it keeps its nose to the block for those 10 m, then turns for home.
- **The arms** (`CargoPodMotion`): stowed (the rest pose) in and out of the bay; over the last 20 m to its hold it reaches out
  (extend 0 to 1 at 0.5 a second) with its jaws open; once it holds, the jaws close over 1.25 s (inside the block's 3 s wait before
  it moves, so they are shut before it moves); held shut while carrying; letting go it stands still 1.25 s while they open, then
  folds its arms flying off (all at once in a fight). Loading, a pod takes its block behind the wall already gripping.
- **Hiding.** A pod carrying a block into the wall counts as hidden once its centre is 4 m past it (its nose and hands go last); a
  two-pod block slides in until the far pod is past the wall too.
- **Clearances** (`test_cargo_carry_clearance`, over the craft's body and hands, not a point): least 10.6 m from the hull and 3.0 m
  from the Saturn on the way out (body against 5 m and 2.5 m), 6.5 m from its block until the last leg in; carrying, 12.2 m from the
  hull and 14.0 m from the Saturn; a carried block 6.0 m from the Saturn and 5.1 m in the bay's mouth (T30's numbers).

The cargo scene (`pods cargo`, `bots cargo` as before, M7-T11) uses the same pods: `CargoFerryPlan.build` reads the station's
`cargo_bay` hardpoints and the Saturn 3's three cargo-pod boxes, and gives each pod an out route and a return route from the back wall
through the throat and the slot to a point 8 m behind a block's aft face, where it reaches out and waits; the Saturn backs in at the
hold point, nose away (-Z in the station's frame), so its cargo (at 11.8 m aft of its origin) is the end nearest the bay.
