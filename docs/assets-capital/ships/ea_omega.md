# `ea_omega` (M10-T21; rebuilt spec-first off the Agamemnon in M10-T68)

`tools/procgen/assets/ea_omega.py` (weapons, lamps, marks, the drum's turn) on the region files, bow to stern, each lofted from
measured tables: `parts/ea_omega_bow.py` (the sensor boom, the bow block round the launch bay, its hall, the three-panel shields,
the face's fittings, the masts and the pill tanks), `ea_omega_command.py` (the command block and its fittings, the yard among them), `ea_omega_spine.py` (both
spines and the red pod grids), `ea_omega_collars.py`, `ea_omega_hub.py` and `ea_omega_arms.py` (the rotating section),
`ea_omega_housing.py` (the reactor housing and its fins), `ea_omega_engines.py` (the four nacelles, cowls, stern frames and tail),
`ea_omega_pods.py` (the beam pods) and `ea_omega_guns.py` (the gun houses). `parts/ea_omega.py` holds the frame, the shared numbers
and the helpers that wrap tables into modules (`shell_modules`, `fitting_modules`, `fitting_list`); `parts/ea_omega_loft.py` turns a
table into triangles; `parts/ea_omega_marks.py` the paint and lamps; `styles/ea_omega.py` the surface. The shape is described in
`docs/design-references.md`, "EA Omega-class destroyer". Earth Alliance only; the renegades fly it with their marking (M10-T02).

**Render sections (M10-T68, 2026-12-03).** The hull is drawn in four sections, bow, spine_fore, midship and stern (`HULL_SLICES`,
cut at `HULL_SLICE_Z`: just aft of the command block, in the drum's span and just aft of the housing's front), each its own
mesh and LOD chain under the one far mesh; the drum turns whole. Collision stays on the damage sections. The recipe's
"Slicing an enormous hull" (`docs/howto-capital-ship.md`) has the rules.

**References (M10-T68, Q63, Q103, Q104).** The **source of truth** is the Agamemnon model (`references/Agamemnon_B5_FBX/`, by **Chris
Kuhn** (artist/modeler), **Creative Commons, per the maintainer**, variant to be confirmed; `docs/third-party.md`), its triangles in the
generator's frame at `references/Agamemnon_B5_FBX/agamemnon_ship_frame.npy` (1 714.3 m, the drum's arms up and down). The mesh is
never committed or shipped (`DISCLAIMER.md`). Per Q104 it is measured offline on the maintainer's machine by
`tools/refview/omega_measure.py` into station tables, committed as data in `tools/procgen/parts/ea_omega_data/` (one JSON a
region); the generator reads only those tables. The build spec (`references/screenshots/M10-T68 Omega review/spec/`: the
Agamemnon split into 10 427 pieces, each with its box, region, shape and MODEL or PAINT verdict) and its harness
(`tools/refview/omega_score.py`, unit-tested in `tools/procgen/tests/test_refview_omega_score.py`) judge the result. The four-part
print kit (Q63; `tools/refview/kit.py`, preset `omega_kit`) is a secondary reference only.

**How a table becomes hull.** A table holds the region's *shells* and *pieces*:
- a **shell** is a loft along z through measured stations: half-breadths at fixed heights (`hb`, with holes and steps), polar radii
  round an axis (`polar`), or convex panels (`hulls`, the shields). It carries its own collision, measured with it: convex hulls
  over groups of stations, none more than 2.5 m off the skin, under 64 shapes a section. Tags on its faces (`OUTER`, `HOLE`,
  `HOLE_END`, `CAP`, `CAP_AFT`) let a region file leave faces out where another part closes them (the arms' end frames' backs, the
  bow block's bay hole). The drum arms' 18 m end frames are greebles; their recess floors go with the arm's core, whose
  collision ends on them. Where the launch bay's hall runs on through the command block and the fore spine to its back wall, their
  collision is cut round it (`parts/ea_omega.around_hall`), so shots fly down the open hall; the command block's front is drawn as a
  ring round the bow block (`ea_omega_loft.ring_face`);
- a **piece** is one of the spec's fittings, drawn as a box, an eight-sided bar about the axis it is round about (a rod along its
  length, a disc across its thickness) or a ball when its round sides match, with no collision (`Module.covered` false: drawn,
  shots pass through). Pieces are dropped where they would stand in the launch path or where the build draws them otherwise (the
  stern barrels are the stern guns' own meshes);
- a **shaped piece** (`piece_<id>` tables; Q105, reviews 11 to 13) is a fitting built in its real shape. A piece is shaped when
  its solid box fails the harness's voxel-shell check where it stands (the **box control**, below): 501 pieces of 20 m or
  more. Each is measured every way that fits its triangle cap (a lathe about its own axis, a round-section tube swept round a loop,
  a half-breadth loft with or without a hole, its flat panels, a thin-walled open loft, a convex hull a part, a lattice of bars
  fitted to the piece's own slants) and the cheapest that scores 0.7 on the harness's measure (or within 0.05 of the best) is kept;
  one under 0.65 alone is not kept. The named cases come first: the reviews' pieces, the nacelles' mouths and the beam pods' parts
  (a third of the usual cap), and the drum hub's flank blocks and frames (0.8 of it, at a 0.3 m tolerance so their recesses stay
  open). The rest go by gain per triangle within 10 500 triangles over their boxes. The pill tanks are hollow rings with collision
  of their own (the fuel section's); the masts that carry beacons have a hull of their own;
- a **trimmed box** (`trim_<id>`) is a box-like named piece (its box passes the control, so the fill check leaves it to the eye)
  cut to its panels or outline: the keel's cross-block 3643, the command block's deck block 1917, 1844 and a beam-pod part. The hub
  flank's relief is also built as trimmed pieces (below).
- a **corrected box** (`trim_b<n>`; `tools/refview/omega_bulges.py`): a fitting the budget had left a box, found by looking at the
  built hull from fourteen sides for places over 2 m off the Agamemnon, and given its shape where that corrects the most area a triangle
  (90 for 4 368 triangles: the housing's recessed windows, its roof and keel tanks, the spines' turret pedestals, the slabs on the
  shields, the bent pipes between the engines). 345 slanted parts have their box turned along them for none; 132 broad ones, such as
  the housing's bent pipes, wear a tight skin (their outline carried through from side to side); 32 flat parts the measure took for
  round bars are boxes again. A part follows its mirrored twin.
Pieces the spec marks PAINT, the arms' bays and cross-bracing, and the bracing under 10 m on the arms, spines and engines are
not modelled (each table's `painted` list; painted on the drum and the spines, below), and so are the fittings under 10 m on the bow face, the command block, the
reactor housing and the engines (review 13's budget), except the fore spine's bay-long struts (23 m or more), which are built.
Some PAINT pieces are built: the round valves on the spines' flank grids (six-sided discs) and **the drum hub's flank relief**
(review 13): its truss bands' ring nodes (diamonds in their own planes) and diagonals (thin bars along them), and its valve pods,
tanks and rails of 8 m or more, each in its shape (`omega_measure.relief`), inside the flank's blocks and frames, now open. Eight
pieces the measure misreads stay boxes (`tools/refview/omega_misread.json`). The twelve bars a side across the tail beam's opening are built in
code (`ea_omega_engines.tail_bars`), in the guns' plain gray that takes no edge band.

**The drum's lattice and machinery** are paint (`parts/ea_omega_relief.py`): thirteen flat faces a quarter (`FACES`: the slanted trough, the upright band,
the slanted recess, the hub's strip and flank, the arm's foot, neck, clamps, hangar doors, machinery bands, roof), each drawn square on from
`ea_omega_data/drum_relief.json`: the outline and the height of every small part the Agamemnon has there (`tools/refview/omega_relief.py`; a bar a
rectangle, a plate its outline, a bent pipe or an open frame boxes on a half meter grid). The parts are light, the lighter
the higher they stand, on a skin a shade under them, with a soft shadow beside each, wide for a high part and faint for a low one (Q653). Only the deep recesses are
black: the hub's pits, the hangars' doorways, the gaps by the arms. Nothing is of the model's own paint. What is dark is matte metal: any other dark paint shines gray in
the sun. Edges fade over a texel and a half, so slanting bars have no steps. One quarter is measured, the others mirror it. The paint lies on whatever part of the drum
has its face there (`Marking.picture`), so built bars are light where the picture has them, and the wreck's pieces and the far levels carry it. The slanted
trough is a table lofted along its own normal (`hub_bar_c`): lofted along the ship it wore a lid. Measuring the hull again (`omega_measure`) would write
the lid back.

**The spines' machinery** is paint in the same manner (`parts/ea_omega_hull_relief.py`, `SIDES`; `hull_relief.json`, measured by
`tools/refview/omega_hull_relief.py`; Q654): the flanks' bays, black as in the show, with light pipes, ladders and valves before the black and the launch cells'
handles dark on their red caps; the slatted boxes between them; the slopes' hatches, grilles and oval vents, whose slats end at the opening's rim
(`holes`); the aft recesses' pipes, above and below; the command block's rail grille. The slopes stay plating, so their parts have thin, soft shadows
(`SLOPE_EDGES`). These sides ask for texels twice as fine (`finer`): their charts are laid out larger in the same atlas, which then packs tight. Left bare: the
engines, the tail beam's side slots, the reactor housing, the bow face, and the struts and cables that stand free of the slopes.

**The forward thrusters** (the two vertical ovals low on the bow face, the Agamemnon's ring tanks; `retro_r`, `retro_l`) are cups
open to the bow, as on both reference models: a slot 8.7 by 53.7 m with straight walls, its floor 80 m in (z 246 m), walls and floor in
the dark `bore` paint of a cold nozzle, so both read as openings whichever way the light falls. They are always lofted along the ship
(`omega_fittings.TANK_TOL_M`): a loft from side to side cannot have an open front, and closed both mouths before, unseen by the
shape score (0.89 closed, 0.94 open). They are the ship's braking engines (`retro_point`; Q731). The collision closes the slot at its mouth: no ship fits in it. The far levels paint the slots dark where
their skin closes them (`FarLevel.openings`). **Twins** (review
14): the hub's port centre frame and its X-truss are built as the starboard ones mirrored (`omega_measure.twins`, a table's `copy`).

**The bow gun housings** (`parts/ea_omega_pods.py`): one on each shield, the port one the starboard one mirrored, so the larger
barrel is on top on both sides. The Agamemnon model turns its port one half round, larger barrel below, which the show's stills do not
bear out; the fidelity harness, whose table keeps the model's, reports that side as different. Drawn in code from the model's sizes: a wedge of
three decks with two open slots, in each a barrel with an open bore. The larger, 17 m across, is the pulse cannon's, with its muzzle at
(83.47, 9.67, 191.0); the smaller, 5 m, the fore beam's, at (87.8, -7.45, 203.1) (starboard; ship's frame, z from the bow's fore face).
The pieces come from `parts/ea_omega_gunworks.py` in plain paints (`casing`, `casing_dark`) without the hull's edge band, 3 m wide, which would
paint parts this small nearly black.

**Each nacelle** is a lathe of its body (`engine_up_r`, mirrored three ways) on a 15 degree grid: the casing, the can and its aft
ring, the neck, the bell, the bore and the lip, cut at the profile's breaks; the teeth (at 30 + 60k degrees) and the petal slots
between them fall on the grid. The C-ring arcs, the teeth and the mouth's other parts are shaped pieces of their own; the stern
pods between the nacelles are shaped (rounded, as the Agamemnon's), as are the fins beside them.

**Nothing floats** (reviews 11 and 12, `core/floating.py`, `test_ea_omega_modules.test_nothing_floats`): the drawn hull is one piece,
every part joined to the rest through parts that cut into or come within 5 cm of each other, so no group of fittings touching only
each other stands off the hull. The measure stretches loose boxes to the hull, then moves each group still loose as one onto the
hull's nearest point (within 3 m, sunk 2 cm in; a group farther off stood on something the build does not have and is left out:
none this round). The weapon mounts that share a gun keep their positions; their small carrier blocks sit on the nearest hull corner
(`ea_omega._seat_carriers` in `tools/procgen/assets/ea_omega.py`).

**Shaped pieces by region** (`ea_omega_data`; 8 lathes, 44 lofts, 445 hull sets; their twins' copies besides): beam pods 4 (the
starboard pod's housing as a hull, its rings as lofts; the port pod its copy turned), bow face 6 (the forward thrusters' ring tanks,
the keel frame, the masts; the centre sphere a ball), collars 40, drum hub 27 (the flank's blocks and frames, open round their
relief; 380 relief pieces built as trims), drum arms 190 (the end faces' diagonal truss strips in front of the panels, which stand
1.1 m behind the Agamemnon's at 564.2 and 853.3 m), engines 97 (the mouths' C-ring arcs, teeth and petals, the stern pods, the fins,
the stern's three frames), reactor housing 123, spines 3 and 5 (the flank plates as lattices fitted to their slanted ribs), command
block 2.

### Measurements

| | |
|---|---|
| Reference | the Agamemnon model (above), in the generator's frame |
| Length | **1 714.3 m** (T01), probe tip to the blades' edges |
| Span, height | 272 m, 616 m: the yard across the bow (the Agamemnon's); the drum's arms' reach up and down (at rest) |
| Pieces | `hull` and `drum`, the rotating section (546 to 872 m from the probe's tip), on its own atlas, turning at 0.1 rad/s about the spine's axis; at rest its arms stand up and down (`drum_deg` turns it, 0 puts them to port and starboard) |
| Triangles | drawn at LOD0: 99 752 (hull 65 100, drum 34 652; hull, drum and bay hall; the bar: 100 000, the drawn mesh only, the break-up chunks not counted) |
| Far levels | the near level from 7.0 km, 25 020 (hull 16 140, drum 8 880), 24 000 asked, with the shields' front bevels, the name board and the emblem, outline at least 0.970 (hull) and 0.976 (drum); the far mesh from 13.5 km, 5 154 (4 022, 1 132) (architecture, `far-meshes.md`) |
| Collision | 387 shapes over twelve sections (the bar: under 400, at most 64 a section), coverage 1.0 within 1 m, no shape more than 2.5 m off the skin |
| Texture sets | two 4 096 px atlases (the hull 0.91 m a texel, the drum 0.68 m): 106.7 MB high, 26.7 MB low |
| Build | 326.6 s for the whole asset (far meshes and break-up chunks included), measured at 145 272 triangles written; 164 164 now |
| Mass (informational) | from the skin's area at 260 kg/m2; the `ShipSpec` keeps 1.05e9 kg |

**Budget rules (the maintainer, M10-T68, for every hull).** The LOD0 bar, the capital row's 100 000
triangles, counts the drawn mesh only (hull, drum,
bay hall); the break-up chunks, drawn only when a ship breaks up, do not count (`omega_fixture.DRAWN_BUDGET`). If the drawn mesh
would pass it, the drum's cross-bracing is the first thing to paint (normal-mapped) instead of model. Painting detail on instead
of modelling it is always open for the finer detail (small greebles, panel-scale relief), never for the big structural features
(the stern's engines and cowls, the spine's flank plates, the turret houses, the bow face's features). Greebles need no collision:
a part with `Module.covered` false is drawn and painted but shots pass through it, and the coverage check leaves it out.

### Sections and hardpoints

Twelve sections: `bow`, `bridge`, `fuel` (the reactant tanks and the pill tanks), `spine_fore`, the drum's `drum_hub`,
`hangar_r` and `hangar_l`, `magazine`, `spine_aft`, `reactor` (the engine housing), `engine_r` and `engine_l`; blast
energies on the fuel, magazine and reactor. Mounts as `data/capitals/loadouts.json` (T03, Q53), each naming its `weapon`, every
one on a gun the Agamemnon shows (**weapons on visible guns**, the maintainer, M10-T68, for every hull: no mount where the model
shows no gun; one visible gun may carry several loadout entries; a loadout count that does not fit the visible guns is reported,
never changed silently). The rebuild moved no mount:

| Loadout | Count | On the model's | Where |
|---|---|---|---|
| `ea_pulse_medium` turrets | 12 | the measured gun houses themselves (`parts/ea_omega_turret.py`, 936 triangles each: a lugged ring on the hull, and on it a model of its own, `ea_omega_turret_r` or `_l`, that turns all the way round: an open yoke of three side plates, and a heavy barrel with a belled, open muzzle and a thin one beside it, which tilt), each a `seats` entry; no second turret drawn on them (the maintainer, 2026-12-03) | three rings of four, the pivots on the rings' middles at 422.9, 1 014.6, 1 140.2 m; the aft ring points aft, as the Agamemnon's |
| `ea_pulse_medium`, locked ahead | 2 | the bow housings' larger barrels, on top; a `seats` entry each | 191 m, bow section |
| `ea_plasma_heavy` turrets | 4 | the forward ring's four gun houses (shared barrels: the house is laid on the plasma gun's target first, and the pulse gun in it fires along) | 424 m |
| `ea_sweep_beam` | 2 fore | the bow housings' smaller barrels, below; locked ahead | 203 m, each shield |
| `ea_sweep_beam` | 4 aft | the stern's 6 m barrels, two a side, firing aft | 1 560 to 1 594 m |
| `ea_missile` batteries | 2 | the mid grid's red pods (launch cells), one each flank | 1 000 m |
| `ea_interceptor` | 6 | the red pods (forward and aft grids, 4), the stern barrels (2, on the barrels' surface) | |

**The bow pods** (Q196) are the ship's guns locked ahead: each fires its beam and a medium pulse cannon, each from its own barrel, and
carries no interceptor. Their shots cross on the middle line at the target's range (`docs/architecture/capital-ships/weapons.md`
§22.7, "Locked ahead"), no nearer than the bow itself (786 m ahead of the ship's middle, 23 degrees in). Every gun house still turns.
Its AI fights bow-on so that they fire (`fights_bow_on`, Q197; `docs/architecture/capital-ships/brain.md` §22.10):
while one pod still works it holds its bow on its target; with both gone it turns its other mounts to bear.

Mismatches (for the maintainer): the Agamemnon shows no centreline heavy turret, no missile launcher and no interceptor domes,
so the 4 plasma heavies share the forward gun houses and the missiles and most interceptors ride the red pods (proposals; the
loadout keeps its counts).

- one launch bay facing the bow (the maintainer, 2026-11-21) above the two pill tanks, in the `bow` section: the
  Agamemnon's octagonal mouth, 66 by 32 m (fillets in its corners make it an octagon) at 191 m, in the bow block's frame, open
  slots either side of it with a bar across each out to the shield (Q62, Q103); the hall runs 220 m to its back wall at 413 m, as
  the Agamemnon's, lined in Babylon 5's grey bay metal and lit red from inside, no glowing rim and no door (Q64;
  `launch_bay(metal=True, rim=False)`); `craft` `starfury_ally`, `capacity` 32. The Agamemnon's decks across the bay are left out
  so the hall stays open for its Starfuries; nothing of the hull stands ahead of the mouth
  (`test_the_launch_path_ahead_of_the_bay_is_clear`), so T17's launches leave straight ahead. Walls join the hole in the bow's face to
  the hall's front, and the block's faces inside the hall are left out, so no place there is seen through;
- the two pill tanks standing on end under the reactant tanks (the Agamemnon's ringed capsules, front at 167 m), struts out to the
  shields;
- a small warm yellow lamp at the tip of each of the four posts that reach 78 m ahead of the mouth's corners (Q75, Q430; `marks.post_lamps`: `lights[]` of
  role `tip`, 1 m in radius, steady, in the `bow` section). The game draws them as points on the ship (`CapitalTipLights`, as the Nova's
  ones, in the same color), so no mesh, map or far mesh changes; they fade out with distance, and go out with the ship's lights, on a hulk and in a break-up;
- running lights (red to port, green to starboard, white on the roof, red-orange beacons at the keel and the stern), the
  four engines in a square, and a jump anchor 1 500 m ahead with a 450 m mouth.

**The lit bays** (the maintainer, 2026-11-21: the bays keep the hull's colour and glow red, as Babylon 5's docking bay; every
EA hull's bays do). `parts/capital_bays.launch_bay(lit=True)`: the frame round the mouth in the hull's paint, a red band
round the mouth on its face, three rings of red strips down the hall (the first at the mouth, the deeper ones dimmer), red
guide strips on the deck, a red lamp at each corner of the mouth and the hall's walls faintly red; each bay also gets a
light hardpoint of role `bay` (`bay_fore_light`, red, in the hall's mouth) for the game's light rig. The colours are the
station's: `BAY_RED` for the strips (1.6 at the mouth, as the station's mouth frames; 0.9 inside) and its red lamp. The roles
(`bay_light`, `bay_light_deep`, `bay_lamp`, `bay_hall`) come with `styles/ea_capital.bay_light_materials`, which the
Hyperion, Nova, Warlock and Explorer get with the style.

### Fidelity (Q10, Q103, Q105): the harness, the 90 % rule and the sections

**The build spec's harness** (`python -m tools.refview.omega_score --root .`, the spec's cameras and thresholds), scored region by
region: every camera's lack plus extra under its bar; the strict share (the MODEL pieces' vertices within 1 m of the build) at 0.70
or over; and the **fill check** on the shaped pieces (Q105, made spatial by review 11): each shaped piece's built geometry (from
its table, which must lie in the built mesh: 95 % of its surface within 5 cm) against the Agamemnon's piece inside the piece's box,
the IoU of their voxel shells (0.5 to 1 m voxels, a one-voxel band so open meshes count, the box grown a voxel so a face on its
side counts, the voxels the rest of the model explains there left out) at 0.6 or over; a region passes at 80 %. Each piece also
scores the **box control**, its solid box in its place, which must fail: it does for every shaped piece (the pieces whose box
passes are boxes or trimmed boxes, judged by eye by the reviewer in close-ups). The reference against itself scores 1.0
(`tools/procgen/tests/test_refview_omega_score.py`).

| Region | Strict share | Fill (shaped pieces passing) | Worst camera (lack + extra / bar) |
|---|---|---|---|
| bow face | 0.88 | 1.00 (10 of 10) | bow_side_port 0.179 / 0.260 |
| beam pods | 0.70 | 1.00 (4 of 4) | pod_port 0.318 / 0.430 |
| command block | 0.92 | 1.00 (2 of 2) | cmd_block_side 0.191 / 0.260 |
| spine fore | 0.94 | 1.00 (3 of 3) | spine_fore_port 0.276 / 0.330 |
| gun houses | 0.93 | 1.00 (0 of 0) | turret_mid_close 0.490 / 0.550 |
| collars | 1.00 | 1.00 (40 of 40) | collar_aft 0.272 / 0.440 |
| drum hub | 1.00 | 1.00 (27 of 27) | hub_side 0.102 / 0.310 |
| spine aft | 0.78 | 1.00 (5 of 5) | spine_aft_stbd 0.305 / 0.350 |
| reactor housing | 0.91 | 1.00 (123 of 123) | reactor_side 0.303 / 0.420 |
| engines | 0.86 | 1.00 (97 of 97) | nacelles_q 0.243 / 0.530 |
| whole | 1.00 | 1.00 (0 of 0) | whole_top 0.332 / 0.440 |
| drum arm faces | 0.98 | 0.92 (75 of 82) | arm_upper_fore_face 0.298 / 0.500 |
| drum arm sides | 0.89 | 1.00 (112 of 112) | arm_upper_side 0.328 / 0.440 |

The built asset's scores (`--root` on the build): 494 of the 501 shaped pieces pass in place, and the box control fails for all 501.

**The 90 % rule** (`tools/procgen/tests/test_ea_omega_modules.py`, `OmegaSectionTests`, skipped where the Agamemnon's mesh is not on the
machine, with `parts/ea_omega_fidelity.py`):

| View | IoU | | Dimension | Build / Agamemnon |
|---|---|---|---|---|
| top | 0.988 | | length | 1.000 |
| side | 0.970 | | width | 1.000 |
| front | 0.975 | | height | 1.000 |

**Per-part sections**, 40 planes: all 39 scored at 0.90 or over (lowest 0.910, the engines at 1 480 m; the engines at 1 540 and
1 600 m, exempt before review 11, pass) over the bow face, the bow block, the bay's frame, the tankage, the retro
thrusters, the command section, both spines, the collars, each drum arm, the hub, the engine housing and the engines. One is
exempt, with its reason in `EXEMPT`: the bay as the bow sees it at 240 m (0.85: the Agamemnon's decks across its hall, left out for
the Starfuries). **The bow face** (T66's sweeps, as the Nova's; both halls closed at their back wall at 413 m, `BAY_PLUG`): the z
sweep (182 to 450 m, every 4 m) means 0.961, the y cuts 0.950, the x cuts by face depth 0.797; the front depth map 70 % within
2 m, 12.1 m mean difference. Floors: 0.91, 0.91 and 0.75, and 0.38 and 18 m (`FACE_MEAN_IOU`, `FACE_DEPTH`).

### Surface (M10-T68): the Agamemnon pattern and layout

The Agamemnon pattern (Q98, `styles/ea_omega.py` on the shared `styles/patch_skin.PatchSkin`), reworked by Q109 (the maintainer,
2026-11-29) as satin-matte grey metal: every plating role painted a grey that reads neutral in the game's light (hull sRGB 0x484F58, panels
0x41474F, recesses a near-black 0x14171B; warmed at the same value from 0x45505A, 0x3E4753 and 0x14171E, which lit read 1.10 to 1.15 as
much blue as red where the show's plates read 0.84 to 1.00; darkened together by 0.55 in linear light on 2026-12-02 so a lit flank sits at about
half the name board's brightness on screen, as in the stills, the maintainer: "darken the main skin tone"), a little bluer than it reads because the key star is warm (in linear light it gives blue
about two thirds of red, which with the old greenish 0x7D807C, its capture darkening and metallic 0.35 made the hull read olive
brown); metallic 0.25, roughness 0.7 to 0.78 with each big plate's roughness wandering 0.08, so no curved plate shows a broad
soft highlight. The hull's atlas runs about 0.93 m a texel (the drum's 0.77 m), so it keeps no hard-edged pattern (up close
it read as blurred blocks; Q109's v4 and v5): its broad tones are soft patches about 12 m across (`mottle` 0.10), smooth at
that texel. Both color maps take the better compression (`high_quality_color`): the usual one broke the even grey into faint pink, green
and yellow patches. The fine detail is a 32 m tile at 3.1 cm a pixel (`styles/patch_skin.PatchTile`, the surfaces' `world_detail`, laid
triplanar in the hull's own space) in the manner of the Agamemnon's Grey_Base texture (nothing sampled): a fine grain, mottling
under a metre, ragged dark chips 2 to 14 cm across (they read at 50 m, as Grey_Base's do), short cracks and hairlines, laid at
half strength over the show's weave (`PatchTile.weave`): whole long rectangles laid edge to edge, some along and some across, 4.8 to 9.6 m
by 1.6 or 3.2 m, each in a tone of its own between 0.48 and 1, each edge a crisp one-pixel step. In `agamemnon_bow_side.png` the plates' tones
spread 11 to 17 % of their mean; the loose plates of a quarter meter to 3 m this replaces spread 5 %. The tile holds its whole multiply factor at alpha 1, so the plates keep their depth. Against the weave its period would make at range, the shader
turns and mirrors each 32 m cell one of eight ways (a hash of the cell; `world_detail.turns`); the tile is made for it: its noise
runs the same both ways along all four borders and no plate, chip or hairline crosses one. Every seed's tile darkens by its mean on
the whole (0.72, `world_detail.mean`) and the paint is lifted as much, so the grey reads as approved; the far mesh, without the tile,
bakes that mean into its maps. No seam lines. A darker
(0.3 of the paint), rougher band 3 m wide runs along every crease, rim and join between two parts (`crease_band_m`, from each
texel's distance to the nearest such edge, `raster.band_distance`: the shield panels meet at 17 and 33 degrees, under the
35-degree creases, so the joins carry it), in place of the old flat-face band paint, whose bands also ran along the plates'
triangles and read as diagonal strips across the command section. Since v5 a map of its own holds that distance (`<asset>_band.png`,
the atlas's size, the drum's half, Q121; one channel, BC4, counted in `budget.texture_mb`; the surfaces' `band`) and the hull shader (`hull_edge_band.gdshader`,
`HullEdgeBandMaterial`, the surfaces' `edge_band`) cuts the band sharp at any range; the far mesh has it baked. An edge behind a
face (a fitting's buried end) rings nothing on it, and grey the band leaves in a patch under about 6 m across is painted dark
whole (the maintainer, 2026-12-01: small details take the darker colour; 2026-12-03: "paint more dark"; `crease_band_fill_m`), the grey materials only: the
patches are found on each flat face in the hull's own space, whichever charts it was cut into, and the distance is lowered just
under the band's width there rather than stamped, so the cut stays smooth.
The bay is lined in grey bay metal. Each fitting gets a chart of its own on the atlas (vertices welded, the chart unfolded), so the plates run across it unbroken. Fittings carry the region's paint roles: the launch cells'
round caps along the spines' flanks (`pod_red`; the block round each cap is the hull's grey, `casing`), the nacelles' rings, the dark recess panels on the arms' end faces. Paint and lamps
(`parts/ea_omega_marks.py`, after the show's stills and the Agamemnon's layout): the ship's name in black, 11 m high and
printed 1.15 times wide, on a board of the shield's own gray in a thin black frame, 19 m high as the stills' AGAMEMNON (`HULL_GRAY`), on each shield's
vertical panel and the Earth Alliance emblem under it, painted flush on the plating (the raised plate behind it left off, Q109), both where the Agamemnon's paint puts them (its board's middle at y 33.6 m,
z 287.4 m; its emblem y -34.9 to -14.4 m, z 268.6 to 326 m). Over the name a flood stands 24 m out on an arm and shines down the panel, on the
name and the board too (`shared.md`, `marks[]`); under the emblem one stands on a short bracket; their pools are baked. The
name letter painted flush low on the leaning panel (the raised board the Agamemnon has behind it is left off, Q109); red beacons at the
dorsal mast's, keel mast's and probe's tips (each standing on its tip's collision);
black and yellow warning stickers (`core/hull_decals.HAZARD`, drawn in code) on the spine's core beside the fore collar and the
housing; the nacelles' rings in the look's rust paint (the Agamemnon's red-orange engines, toned to the stills). Every mark is
lifted onto the outermost built face along its normal (`ea_omega._marks_on_faces` in `tools/procgen/assets/ea_omega.py`, within 8 m, 5 cm proud), so no mark sits
inside a fitting or floats off a recess. The drawn hull is shaded flat across its hard corners (`core/bleed.split_hard_corners`: boxes
welded for their charts read as balloons) and leaves out a piece 85 % or more buried in another part's closed surface
(`core/bleed.buried_pieces`), unless another piece hangs from it. No two pieces of the drawn hull may z-fight (Q109's scan, `core/coplanar.flicker_hits`,
pieces within 2 cm, facing the same way, overlapping): 481 pairs before, mostly fittings merged into one greeble part, none after
`ea_omega._no_flicker` in `tools/procgen/assets/ea_omega.py` (`coplanar.separate_meshes`) sets the smaller piece's face 3 cm back, or a thin one 3 cm proud, a step at a time (21 cm at most; the harness's presence check allows 25 cm).

### In the game

`assets/ships/ea_omega.tres`, catalogue `ea_omega`, capital class `destroyer` (heard 100 km out, a 90 s jump recharge):
1.05e9 kg, 7 m/s2 on its four mains, 4.2 back on its two forward thrusters (reaction, Q51: no flip; Q731), turns at 18 degrees a
second, a half turn in 14.0 s (`data/capitals/handling.json`), 30 000 hull points, opens its own jump points. `CapitalShip` builds it; the drum is a `CapitalRotor`
(an `AnimatableBody3D`, as the station's drum) whose hits are named `drum_hub`, `hangar_r` or `hangar_l`. Destroyed, it leaves
play through the destruction director, its sections gone from the core; the staged break-up along its section chunks is
T11's. Its guns, beams, missiles and interceptors fire when T12 to T14 put capital weapons on the native rows; the weapon
numbers are `data/capitals/loadouts.json`'s. Names: `data/ships/names.json` gives the Omegas twenty Greek names, the
Agamemnon first, as `EAS <name>` (`ShipNames`; the console's `capital spawn ea_omega` uses them). **Name letter**: as the show's
Zeus and Talos, each Omega wears the first letter of its name at the bottom of each shield, on the leaning lower panel, where the
Agamemnon's letter is (x 31.6 to 42.7 m, y -168 to -132 m, z 220.7 to 257 m): block print in the hull's gray ringed in black, as the Agamemnon's, 36 m tall
(`parts/ea_omega_bow.shield_mark`). The hull's `marks` and the glyph
atlas carry it; `CapitalShip` stands one `HullMarkNode` quad (`HullMarks` picks the letter from the display name, skipping the
faction's all-capitals prefix) a little off each face when it is created, so any hull with a name list and marks reuses it.

**Hull decals, floods and bay doors (M10-T22, the Hyperion; off unless a hull asks).** A `CapitalSpec` may carry `markings`
(module name, `core/markings.Marking`) baked into its hull's maps: `Marking.emblem`, the Earth Alliance emblem drawn in code
(`core/hull_decals.py`, close to the maintainer's reference, no image file; Q64), and `Marking.flood`, a flood lamp's pool of
light baked as glow, so a lit pool costs the GPU nothing (the lamp itself is a `flood` light fitting). A hull may instead carry a
picture as a mark (`capital_fittings.hull_image`, `image` naming a `hull_decals.IMAGES` key): the build writes its image at 2 cm a
texel and, with a `glow`, its lamp's light on it (`<asset>_<mark>_glow.png`), and `HullMarkNode` draws it as one sharp quad
(the Hyperion's emblem, which baked into the hull blurred to the plating's texels). A mark with `outline` prints from the
glyph atlas's outlined twin (`<asset>_marks_outlined.png`, black rims 0.06 cap heights wide, or the width the mark gives as its `outline`, one a hull; written only when a mark asks).
Materials with `smooth` (the Hyperion's barrels and bores) take no grime, chips or dirt. `launch_bay(rim=False)`
keeps a lit bay's red inside the hall; `launch_bay(metal=True)` lines it as Babylon 5's docking bay (the Hyperion's, after the
maintainer's look round): grey `bay_metal` (the station's `bay_tunnel`: #A8AAAE, metallic 0.7, roughness 0.32, faint red 0.04;
`ea_capital.bay_metal_materials`), small red lamps along the roof, no strips, the `bay` light mid-hall; the game lights it red
only while the door is open (`BayDoorNode`'s `LightEmitter`, energy 3.5 times how far it is open, the light's `range_m`, in the
`LightRig`'s omni-slot competition). The Hyperion's seams are subtler than the fleet's (0.22 of the depth, 0.6
of the width; line darkness 0.89), the defaults for every new hull since Q69 ("Seam finish" above). `launch_bay(door=True)` builds a roll housing over the mouth and guide rails, and leaves a
`door` hardpoint (`hardpoints.doors[]`: the shut shutter's centre, `forward`, `up`, `size_m`, `slats`), with rails and a sill that
close the gap round it. `CapitalShip` draws each door as slats on a dark backing plate, so a shut door shows no light
(`ShutterDoorNode`, a `BayDoorNode`; rules in `BayDoors`), shut by default; `set_bay_door(bay, open)` winds it up into the housing (T17's hook; the
console's `capital doors open|close[:<bay>]`).

Sheets (gitignored, `references/screenshots/M10-T21 Omega/`): `look_sheet.png` with its shots in `look_sheet/` (from 50 m,
1 km, 10 km and 100 km, the drum in the low texture set, the lit bays from 60 m and into one from 40 m, lit and back-lit), made
with `scripts/model_sheet.sh`; `option_sheet.png` and `section_compare.png` from stage 1. At 100 km the hull is under a pixel.

### Open for the human tester `(H)`

- The lit bays' red: strength and how far off it still reads.
- The 4 096 px atlas over 1.7 km from 50 m (the plates and the detail tile carry it).
- VRAM and frame cost with Omegas in a fight.
