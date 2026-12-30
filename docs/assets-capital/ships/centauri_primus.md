# `centauri_primus` (M10-T27)

The Centauri Primus-class battlecruiser at **1 670 m** (Q188), drawn from its source model's own shape (the STL path,
`docs/research/stl-as-the-model.md`), with eight twin turrets that turn all the way round (Q201, Q202). A capital by its budget class.
The plain ship: the mass driver's shells are left out, and drawn on [`centauri_primus_driver`](centauri_primus_driver.md). The plan and the decisions are in
`docs/milestones/m10/T27.md`, the shape in `docs/design-references.md` ("Centauri Primus-class battlecruiser").

| What | Where |
|---|---|
| Generator, the two turrets' models | `tools/procgen/assets/centauri_primus.py` (`centauri_primus`, `centauri_primus_big_turret`, `centauri_primus_small_turret`) |
| The model in the ship frame, its round parts given more sides | `tools/procgen/parts/centauri_primus_source.py`, on `tools/procgen/core/stl_clean.py` and `core/curved_refine.py` |
| Sections, the bay's opening and berths, collision | `tools/procgen/parts/centauri_primus_hull.py` |
| The turrets: seats, arcs, rigs | `tools/procgen/parts/centauri_primus_guns.py`, on `parts/capital_gun_rigs.py` (any turning gun's model files) |
| Windows, emblems, blotches, borders, lights | `tools/procgen/parts/centauri_primus_marks.py` |
| Colors and finish | `tools/procgen/styles/centauri_primus.py` |
| Shell table and its script; the mass driver's shells are its rows named `driver` | `tools/procgen/parts/centauri_primus_data/shells.json`, `tools/refview/centauri_primus_measure.py` |
| Where the collision's hulls are cut, and its script | `tools/procgen/parts/centauri_primus_data/collision.json`, `tools/refview/centauri_primus_collision.py` |
| The turrets measured in the model | `tools/refview/centauri_primus_guns.py` |
| Source model (Git LFS; credit in `docs/third-party.md`) | `assets/source/centauri_primus/Centauri_primus.stl` |
| Tests | `tools/procgen/tests/test_centauri_primus.py` (the build), `test_centauri_primus_layout.py` |

### Measurements

| | |
|---|---|
| Length, span, height | 1 670, 935.1, 299.3 m |
| Triangles (capital budget 100 000) | 74 593 without the turrets; the big one 1 940, the small one 1 916 |
| Atlas | 4 096 px, 79 cm a texel, 58 % filled |
| Textures, high and low set | 67 and 27 MB by the manifest |
| Collision shapes | 300 in ten sections (at most 64 a section); covered 1.0 at 1.5 m, within reach 1.0 at 9 m |
| Build | about 13 minutes and 5.6 GB on the older development machine |

The outline against the source model without its mass driver: IoU **0.995** top, **0.992** side, **0.998** front. Without the wings, the
fins and prongs, or the fins and outer wings, the same score falls below 0.885 in the view that shows them.

### What is drawn and how

The ship is mirrored side to side and top to bottom. The model's faces are drawn where it has them; the domes, prongs, wings, arms and
towers get more sides (up to 2.8 m off the stern dome's flat facets), and the tail fins' rods are spindles as in the show. Two crates on the bow's hatch are set
down onto it and the lower big turrets' pads are drawn half a percent wider, since the model leaves both hanging free by centimeters.
The port inner wing is the starboard one
mirrored: the shape is the same, but the model joins its panel to its rim there, and the rounding would tilt slivers out of the red.
There are two reds: the wings, the bow's deck and the small parts wear the darker one, the prongs, tail fins, stern and spike the lighter.

The windows are thin lit panes 12 cm off the hull; a faint light round them lies in the maps, so the rows do not thin out from afar.
The prongs' dark grooves are half a meter wide; where that gets less than a pixel the hull's shader fades them into the red round them
and then sinks them out of sight (`fine_line_materials` in the style, `glb.fine_colors`, `line_m` in the manifest's `edge_band`), so they do not break into dots. The prongs' tip lights stand 2.9 m ahead of the rods,
further than their white core is wide, so no rod's end shows in it from the side.

**The docking bay** is open from its mouth 507 m aft of the prongs' tips to its back wall 172.5 m further in, 156 m wide and 36 m high.
No craft of its own; two berths for visitors (`visitors_only`): `berth_craft` names the craft each is measured for, `berth_across_m`,
`berth_run_m` and `berth_height_m` where the middle of its box comes to rest, from the mouth's middle.

| Berth | Off the middle | Least room on the way in |
|---|---|---|
| Brezebel | 24 m to port | 4.2 m |
| Centauri shuttle | 30 m to starboard | 6.1 m |

### Hardpoints

The capital contract (`docs/assets-capital/shared.md`). No beams.

| Weapon | Mounts | Tilt from level, away from the hull |
|---|---|---|
| `centauri_ion_cannon` | `turret_big_top_r` and the like: four big twin turrets | 6 below to 24 above |
| `centauri_light_particle` | `turret_small_top_r` and the like: four small twin turrets by the crown | 7 below to 38 above |

- Every turret turns 360 degrees and rests dead ahead (`docs/architecture/capital-ships/turning-guns.md` §22.17); the lower ones are the
  same, upside down. The thin tubes above each pair of barrels are sights and never fire. The hull has only the seats; each turret is a
  model of its own with a moving body, collision and picture, and the hull's far mesh does not have it.
- **The HUD's wireframe** has a mesh of its own (`parts/centauri_primus_wire.py`): the hull, prongs, wings, fins, engines and tail, the
  bay as a box, and none of the plating. About 3 100 lines (the Omega 4 800, the Nova 6 300, the Vorchan 6 000).
- `engines[]`: four, a quarter of the thrust each; no side or retro nozzles, since the drive is gravimetric.
- `jump_point`: its own, 1 500 m ahead of the prongs' tips.
- `lights[]`: the bay's light and four lamps at its mouth, a white core in a peach halo on each prong's tip, a red light on each tail
  fin's hook, and at each engine's mouth a glow with a bright heart in a faint haze, half the throat's half height astern:
  close on the nozzle from the side, and glow and heart inside its rim from astern. These three and the light painted in the throat follow
  their engine's thrust: a fifth while it coasts, all of it at full thrust (`../engine-light.md`).

### Sections

Ten, each one break-up chunk: `bridge` (the arms and the crown), `bay`, `core`, `reactor` (the stern and the tail fins), `prong_r`,
`prong_l`, `wing_r`, `wing_l`, `engine_r` and `engine_l`.

### In the game

`assets/ships/centauri_primus.tres`, catalog id the same, capital class `destroyer` (its 90 s jump recharge). It stands in the Centauri
row of `ship_showcase`, behind the Vorchan II, and free flight offers it. Sounds are the other capitals' placeholders: `gun_medium`,
`gun_light`, `explosion_capital`.

| | Primus |
|---|---|
| Hull points | 44 000 |
| Big turrets (`centauri_ion_cannon`, role `ac`) | 4, each 2 x 8.8 every 0.9 s to 4 km: 78 a second; a bolt takes ten interceptor pulses, and scatters up to 2.2 degrees |
| Small turrets (`centauri_light_particle`, role `af`) | 4, each 2 x 3 every 1.1 s to 3 km: 22 a second; a bolt takes three interceptor pulses (Q655: an Omega used to stop them easily) |
| Beams, interceptors, fighters, mines | none |
| Jump | its own point, 1 500 m ahead of the bow; a 90 s recharge. The mouth is 1 870 m across, twice the larger of its width and height (`VortexFit.for_ship`) |
| Mass | 8.2e8 kg; its inertia is the build's estimate |
| Drive | gravimetric (`gravitic`, `gravitic_fraction` 0.5): 7 m/s2 ahead, 3.5 back, 2.6 sideways and up (`data/capitals/handling.json`); it brakes with its bow held |
| Turn build-up: pitch, yaw, roll; top rate; a 180 deg turn | 9.8, 6.3, 12.3 deg/s2; 18 deg/s; 14.0 s |

- **Targets:** every turret spreads (`spread_targets`): each takes a target no other holds, the big ones capitals first, the small ones
  fighters first, and shares one, evenly, only when none is free. None fires through its own hull or another turret. Ordered onto a
  target (an allied one's attack order, a pilot's *on my target*, Q209), every big turret that can reach it takes it.
- **AI:** it keeps its bow on its target (`fights_bow_on`), where all eight turrets bear. In a pilot's hands nothing is locked ahead, so
  the trigger does nothing and the turrets fire by themselves.
- **Docking:** the Brezebel backs in to port and the Centauri shuttle to starboard, nose out, each down a lane of its own that starts
  ahead of the prongs' tips (`data/capitals/ship_docks.json`: `join_out_m`, `bay_release_m` 740 m, three keep-out boxes). The bay
  takes such a craft of any side not hostile to the ship (`accepts`: `not_hostile`, Q209).
- **Tests:** `tests/integration/test_centauri_primus.gd`; its turn in `test_warship_turns.gd`.
