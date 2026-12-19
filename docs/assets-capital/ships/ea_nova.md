# `ea_nova` (M10-T23)

`tools/procgen/assets/ea_nova.py` on `parts/ea_nova.py` (the structure, measured off the reference), in the Omega's parts and
look (the maintainer: the Nova reuses them): its slab armour, girder spine, octagonal collars, nacelles, lit bays, turrets,
beams, interceptors, lamps and `styles/ea_capital.py` look A, worn since T67 in the **soft finish** (`ea_capital(look,
finish="soft")`, Q64): the Hyperion's skin (the default finish since Q69: shallow narrow seams, small patches of darker plates,
little tone wander, faint seam lines) in the Omega's colours, its bays lined in grey metal; the Omega keeps the fleet finish
until T68. The shape is described in `docs/design-references.md`, "EA
Nova-class dreadnought". Earth Alliance and the renegades (their red X marks, as the Omega's).

### Measurements

| | |
|---|---|
| Reference | `EA_Nova_Dreadnought_(with_guns).stl` (T67), mapping `--right=-x --up=+z --aft=+y`, 0.2854 m a unit; its spine's axis is 43.3 m above its box's middle and 0.25 m to starboard of it |
| Length | **1 502.1 m** (T01) |
| Span, height | 383.0 m (the wing guns' masts) x 443.7 m (roof masts to keel mast); the STL 382.6 x 446.1 |
| Pieces | `hull` only, one 4 096 px atlas |
| Triangles | 50 864 as the build counts them: 25 432 in the hull (budget 100 000) and as many in its damage chunks (T67's red fittings and running lights add 2 560 to each); 50 928 before T67 cut the gun barrels to 12 sides |
| Texture sets | 56.0 MB high, 16.0 MB low (budget 109.3 and 29.3); measured 56 MB and 16 MB on the RX 6950 XT (model sheet, against the empty scene) |
| Build | about 3.6 to 4.2 min (3 min 44 s with the forward bays) and 10 GB at its peak on the maintainer's machine (`BUILD_ALONE`) |

### Sections and hardpoints

Ten sections: `bow` (the armour, the keel, the aerials and the launch bay's hall), `bridge` (the bridge tube, the bay's frame,
probes and fins, the open front's decks and the roof; T67 moved them here so neither section's shapes are merged), `fuel` (the capsules and the retro thrusters under the bridge tube), `spine_fore`, `hangar` (the hangar block), `spine_mid`, `spine_aft`,
`reactor` (the engine housing and the engine frame), `engine_r` and `engine_l`; blast energies on the fuel and the reactor.
Mounts as `data/capitals/loadouts.json` (T03, Q53), each naming its `weapon`:

- 18 twin gun pods (T67, `parts/ea_nova_guns.py`, the reference with guns), the Nova's only weapons (Q71: no beams, no
  separate interceptor domes): a faceted housing round two long barrels and a mast through it. **12 fixed pulse cannons**
  (`ea_pulse_cannon_fixed`, `bolt_fixed`, `pulse_*`): a turret hardpoint at the barrels' roots in the housing's nose with no
  traverse (two barrels, traverse 0, elevation 0), aimed by the hull. **2 swivel pulse cannons** (`ea_pulse_cannon_swivel`,
  `bolt_medium`, 2 x 11.25 / 2 s: three quarters of the fixed one's damage; `pulse_hangar_r` and `_l`, M10-T14 review, the
  maintainer 2026-11-24): the hangar block's pods, whose fire ahead the wing pods block (as in the reference), stand on the
  same swivel ring on the block's flank and cover the half sphere over it (traverse 180, elevation 0 to 90, 25/20 deg/s), the
  hardpoint at the ring's centre with an 86 m barrel to the muzzles. **4 interceptors** (`ea_interceptor_pod`,
  `interceptor_mid_top_r`, `_low_r` and their port twins): the middle lug's pods (x ±95, y ±75.5, z 745.7 m), whose fire ahead
  the fore lug's pods block, stand on a swivel ring (an 18 m base and a 15.5 m race between the plate and the housing) and cover
  the half sphere over their plate (traverse 180, elevation 0 to 90), the hardpoint at the ring's centre. One beside the command block (`bridge`) and one on the flank wing's tip (`bow`) each side, one on each
  flank of the hangar block (`hangar`), and four on each ring lug's outriggers, above and below either side (`spine_fore`,
  `spine_mid`, `spine_aft`; the aft lug's face the stern), each on an outrigger plate out to 113.5 m with a brace under it. The
  loadout's count is the reference's; T67 moved the mounts from the waist and the roof's channel (the older STL had no guns);
- the girder's roof and keel channel aft of the hangar holds the reference's blocks and thin decks (`CHANNEL_BLOCKS`,
  `CHANNEL_DECKS`), and the hangar block's roof and keel a channel 44 m wide with four ribs across it (`HANGAR_CHANNEL`);
  the barrels are 12-sided, grown to a round barrel's area (`BARREL_SIDES`, `BARREL_GROW`). Collision keeps the capital
  standard of 64 shapes a section; `COLLISION`'s `max_excess_m` (2.5 m, the coverage check's reach) stops the merge joining two
  shapes whose hull stands out of the parts it covers by more, so a thin mast or fin is never joined to its twin across the
  girder (T67: without it a top and a low pod's masts became one wall through the ship). The pods beside the command block are in
  `bridge` so the `bow` section can merge to 64 within that limit;
- one launch bay facing the bow (the maintainer, 2026-11-21; rebuilt in T67, `parts/ea_nova_bow.py`): the reference's octagonal
  hall, a 62 by 27 m mouth at 190 m in a proud octagonal frame (a flat lip at 182.6 m bevelled back to the mouth and to the
  frame's outer edge at 189.5 m, its back at 196 m, four thin probes forward from the lip's corners to 136.5 m) with a thin
  wedge fin each side above and below the axis, the hall 139 m deep back to the reference's wall at 329 m, in the `bow` section; `craft` `starfury_ally`, `capacity` 24, launched and recovered (`recovers`) on a hidden elevator in the floor 20 m before
  the back wall (`elevator`, a point; `elevator_travel_m` 30 down to the hangar deck; Q71, for T17). The hall is Babylon 5's grey bay
  metal (`launch_bay(metal=True)`: #A8AAAE, metallic 0.7, roughness 0.32, faint red 0.04) lit by small red lamps and the bay's red
  light hardpoint; no glowing rim and no door (Q64). Nothing of the hull stands ahead of the mouth but the frame's probes
  (`test_the_launch_path_ahead_of_the_bay_is_clear`), so T17's launches leave straight ahead;
- the **open-frame bow** (T67, Q61/Q62): the armour is open at the front, and behind it stand the reference's decks: three deck
  plates forward (y 76, 48, 20; the two lower ones sloping back to the armour at their ends, `PLATE_WINGS`) and a sill and a
  plate under the frame, deck blocks between them at the reference's depths (`DECKS`), a bulkhead beside the hall at 331 m, the roof block with the bridge's
  window and two humps, a deck block under the bay, the backing behind the tanks, the retro thrusters' radial struts, and the keel
  (the wall behind the retro thrusters at 257 m, a block under them, the sloping face with a block, two domes and the pipes up
  to the spine). The hall and the decks are the bow's open interior: T72 (Q68) gives them the interior layer
  (`ea_nova_bow.INTERIOR_MODULES`);
- the two oval retro thrusters under the capsules: open nozzles from 165 m with the reference's rounded lips
  (`ea_nova_bow.retro_lip`, back to the outer wall at 173 m), closed by dark throats at 236 m (`parts/ea_omega.retro_nozzle`);
  the flank strake through the vertical plate is the reference's flattened hexagon (`STRAKE_OUTLINE`);
- running lights (red to port, green to starboard, white on the roof, red-orange beacons under the keel and at the stern), the
  four engines in a square, and a jump anchor 1 500 m ahead with a 400 m mouth.

**Name letter**: each Nova wears the first letter of its name in the Omega's place (Q61, Q62): on the lower plate's face, a
at the middle of the lower plate's face (its area's centre), square to its edges, light grey rimmed in black as the stills paint it (`mark_initial_r` and `_l`, 36 m, `HullMarks`). **Renegades**: a red X on each
vertical plate and on the roof (`only_faction` `renegades`). **Names**: `data/ships/names.json`, twenty generals and admirals,
the show's Schwarzkopf first.

**Paint and lamps** (T67, `parts/ea_nova_marks.py`, from the show's stills and the Omega's): the ship's name (`mark_name_r`, `_l`,
10 m, black print on a light grey board ringed by a black line, the stills' name board: `placard`, which the game sizes to the
name, `HullMarkNode.create_placard`) high on each vertical plate just under its top edge, ahead of where the spine's fins come through the plate at 330 m; the Earth Alliance emblem
(`mark_emblem_r`, `_l`, 56 m wide, `core/hull_decals.py`) low on it under the pod; a flood lamp on a bracket under each, shining
up the plate, its pool baked into the plate's maps (the emblem's glow passed to its decal); red beacons beside the top mast's, the
keel mast's and the sensor boom's tips; and a darker grey band 4.5 m wide, 0.5 m in from the edges of the armour plates, the
hangar block's roof and keel, the collars and the housing (`parts/capital_paint.py`, a placed `Marking.paint`, 0.36 of the hull's
albedo; for the Omega in T68). Along the spine: rows of small red-lit fittings on the shelves' edges beside the gun-deck bays (430
to 520, 780 to 850, 940 to 1 000 m) and red running lights every 18 m along the fins' tips, glowing paint with no light of their
own; and a soft red lamp (`light_bow`, 2.4 m, its light reaching 60 m) on the starboard lower deck's face beside the bay, the stills' bow lamp. The soft finish's grey is re-read from the stills (`ea_capital.SOFT_PAINT`: hull `#7D807C`, panels `#6B6E6A`, dark
`#3A3C3A`, from look A's `#8C9199`, `#747A84`, `#3F434B`), its patches in two shades (`SOFT_PATCH_TIERS`: three quarters 12 %
darker, a quarter 40 %, on 35 % of the plates). The seams are the Hyperion's (5e083eb9: 0.22 of the groove's depth, 0.6 of the
line's width, line darkness 0.89, groove 3 mm).

**Bay mouth** (T67): the frame's inner faces lay on the hall's walls and the fillets from 190 to 196 m and flickered; the frame's
back now slants out from the mouth's edge, and the tube starts at the frame's back (`test_the_bay_mouth_has_no_flickering_faces`,
`core/coplanar.py`). **No shared faces anywhere** (T67, second round): wherever two parts lay flush in one plane facing the same
way (the spine's fins on its core, the keel's block on its wedge, the deck plates' wings on the flank wings, a ring's outrigger
under its gun arm: 334 pairs), `parts/capital_flush.py` sets the part with less face in that plane 0.1 m back behind it, a few
rounds where fittings stack (87 parts, by 0.1 to 0.5 m); `test_no_two_parts_share_a_face_anywhere` holds the whole hull to it.

### Fidelity (Q10)

```
.venv/bin/python3 -I tools/refview/compare.py "references/EA_Nova_Dreadnought_(with_guns).stl" ea_nova --length 1502.1 --right=-x --up=+z --aft=+y --model-offset -0.25,-43.3,0
```

(`--model-offset` moves the STL's axis onto the build's: 43.3 m is past the compare's 2 % shift window).

| View | IoU | | Dimension | Mesh / STL |
|---|---|---|---|---|
| top | 0.933 | | length | 1.000 (1 502.1 / 1 502.1 m) |
| side | 0.945 | | width | 0.998 (382.0 / 382.6 m) |
| front | 0.927 | | height | 0.995 (443.7 / 446.1 m) |

Against the reference with guns before T67's pods: top 0.743, side 0.856, front 0.802, width 0.544 (the older STL's 0.952, 0.956,
0.965).

**Per-part sections** (`parts/ea_nova_fidelity.py`, `tools/refview/sections.py`; `test_ea_nova.py` holds them), against the
reference with guns: the command block (by outline: the reference's is a shell of plates round loose parts, open at the front),
the keel wedge, the tankage, the flank wing, the fore spine, the three ring lugs, both collars, the hangar block, the mid and aft
spine, the engine housing and the engines, with the retro thrusters by relief, and (T67) each starboard gun pod across its
barrels and its housing's body by outline (its housing is an open shell round the barrels; the reference's port pods sit a few
metres off the mirror image): 54 planes, every one at 0.90 or over (lowest 0.903, the fore spine at 500 m; the pods 0.917 to
0.956); no exemptions. The bay's hall lies inside the command block's planes. Its mouth alone by relief, in the tube's window,
scores about 0.8: the reference's tube is a thin frame a metre off the centre line, among loose parts the build leaves out; not a
gate, for the maintainer.

**Bow face** (T67, T66's `tools/refview/fidelity.py`; `FACE_SWEEPS`, `FACE_BY_DEPTH`, `FACE_MEAN_IOU`, `FACE_DEPTH` in
`ea_nova_fidelity.py`, `test_the_bow_face_holds_its_floors`). The reference's face is an open shell, so the z cuts (150 to 450 m
every 4 m) and the y cuts (-175 to 95 m every 5 m) are gated by outline, and the x cuts (-70 to 70 m every 5 m) by **face
depth** (`fidelity.sweep(face=True)`, `--face`: each line filled from its first surface aft, so a deck block a few metres deep
counts by where its face stands, not by what a row fill sees through its gaps; by outline they score 0.845, 6 of 29). With the
guns: z mean 0.951, 73 of 76 at 0.90 or over (the frame's back at 194 m, 446 and 450 m); x by face depth mean 0.912, 21 of 29;
y by outline mean 0.952, 51 of 55 (by face depth, reported only on the maintainer's word: mean 0.866, 35 of 55, lower round the
bay's mouth, y -20 to 15 m, and at the roof's edge); the front depth map agrees within 2 m on 59 % of the face, 8.0 m apart on
average (against the older STL before T67's pods: z 67 of 76, x 4 of 29 by outline, 64 % and 7.4 m; the pods beside the command
block now stand in the z cuts' window).

### In the game

`assets/ships/ea_nova.tres`, catalogue `ea_nova`, capital class `dreadnought` (heard 1 000 km out, Q51; no jump engine of
its own, it uses gates and other ships' points, Q171): 6.8e8 kg (680 kt from the skin's area at 260 kg/m2, the Omega's rule), its inertia
a solid box of that mass over its length, span and height (as the Omega's), 1.0 m/s2 on its four mains with stand-in retros
at half a main (reaction, no flip), turns at 3 degrees a second (2.4 in roll) with 3x the Omega's angular acceleration (Q71; torque 7.5e11, 7.0e11,
7.3e10 N m; to be tuned later), 36 000 hull points (T03), opens its own jump
points. `CapitalShip` builds it (no rotating section); destroyed, it leaves play through the destruction director. Its pulse
cannons and interceptor pods fire when T13 and T14 put capital weapons on the native rows. `capital spawn ea_nova` names it from the
list (`EAS Schwarzkopf`, `EAS Nimitz`, ...) and each wears its own name's first letter (`HullMarks`, as the Omega's).

Look sheet (gitignored): `references/screenshots/M10-T23 Nova/look_sheet_v2.png`, its shots in `look_sheet_v2/` (from 50 m in
both texture sets, 1 km, 10 km and 100 km, the forward bays from 70 m lit and back-lit and from 180 m, side by side with the
Omega), made with `scripts/model_sheet.sh`; `section_compare.png` and the first look sheet are stage 1's (the flank bays).

### Open for the human tester `(H)`

- The look beside the Omega; the show's Nova is darker (grey-brown and ochre) than look A.
- One 4 096 px atlas over 1.5 km from 50 m.
- The forward bay's red and its mouth beside the reference's tube, from ahead (`references/screenshots/M10-T23 Nova/bay_fix/`).
