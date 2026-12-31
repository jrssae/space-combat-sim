# Kestrel / atmospheric shuttle (`ea_atmo_shuttle`, M10-T57)

The parts are in `tools/procgen/parts/ea_atmo_shuttle.py`, the style in `tools/procgen/styles/ea_shuttle.py`, and the asset builder
in `tools/procgen/assets/ea_shuttles.py`. The Kestrel was rebuilt from measured reference shells in M10-T97; T57 data below is
labelled as first-build history. Shared scale and runtime rules are in [the EA shuttles pipeline](../ea-shuttles-pipeline.md).

## Measurements and first build (T57)

| Measure | T57 first build, later resized by T69 |
|---|---|
| Size (L x W x H) | 29.00 x 51.56 x 9.59 m (authored 25.59 x 45.50 x 8.46 m) |
| Triangles (30,000 budget) | 3,074 |
| Texel, atlas fill | 3.5 cm, 0.70 |
| Texture memory, high / low (16 / 6 MB budget) | 13.3 / 3.3 MB |
| High-set GPU memory (RX 6950 XT, sheet run) | about 14 MB |
| Chunks | `body`, `wing_l`, `wing_r`, `tail`, `engines` |
| Collision primitives | 71 |
| Sample spacing | authored 0.25 m, grown to 0.28 m |

## Parts (T57 first build)

Authored frame: x to starboard, y up, z aft from the nose; x and y lie on the reference box centre. A lens-shaped lifting body
runs smoothly through 15 stations, with a blunt rim at y -0.22 m and flat stern at z 17.95. The canopy spine carries the
windshield; intake humps stand on the shoulders at z 9.2 then sink into the body aft. Each wing has seven sections, root chord
3.2 m at x 9.5, a trailing-edge step at x 13, and a tip at x 22.75, y 3.2 (15 degrees dihedral). A thin fin carries the swept
tailplane (14.6 m span). Three nacelles at y -0.47 and x 0, ±4.43 have forked vanes above and below.

**Fidelity (Q10).** The T57/T69 first build scored 0.973 / 0.974 / 0.932. The T97 rebuilt scores are in the [rebuild
section](#m10-t97-rebuild-q115) and the shared guide row below.

## Appearance (T57, Q11)

The `ea_civilian` small-craft pack uses 3 cm seams, mixed 0.2 to 2.4 m plates and small proud hatches. The maintainer chose
option C from the 2026-11-20 sheets: fleet cool grey (#A4A7AA; panels #8A8D90), one red band (#A8322C) across the back from z
5.2 to 6.1 between two thin off-white lines, dark nacelles and vanes, and orange throats (#FFB060). Options A (stained pale grey
with two orange-red bands) and B (grey/olive camouflage with a cream tail) were not chosen.

## Hardpoints

The table records the T57 first build and is historical. The T97 rebuild map follows it. Coordinates are in the authored frame;
`hardpoints.json` uses the body frame after subtracting the generated centroid offset.

| Hardpoint | T57 first-build location |
|---|---|
| Thrust line and centre of mass | y -0.47 m |
| Main pods | `l/r`: (±4.43, -0.47, 21.67) m, radius 0.6 m; centre pair at x ±0.3 m, radius 0.3 m |
| Retro pods | (±2.0, -0.22, 0.8) m |
| RCS | nose rim each side; wing-root side ports at (±11.0, -0.14, 16.17) m, with up/down ports; 10 total, none at wingtips |
| Cockpit eye | (0, 0.72, 2.6) m |
| Navigation lights | wing tips, tailplane crest |
| Docking | none |
| Collision | 36 skin patches over crown/keel, swept wing and tail boxes, one capsule per nacelle, one box per vane |

### Current hardpoints (T97)

Coordinates are authored-frame values before the generated centroid offset is subtracted in `hardpoints.json`.

| Hardpoint | Current location |
|---|---|
| Main engines | `l/r`: (±5.016, -0.532, 24.5399) m, radius 0.66245 m; centre pair `cl/cr`: x ±0.34 m, same y/z, radius 0.331225 m |
| Retro pods | (±2.27, -0.247, 0.56) m, radius 0.22 m: small nozzles (`BRAKE`) standing on the nose's rim, which is at z 0.908 |
| Nose side RCS | `r/l_nose`: x ±2.5478, y -0.2466, z 1.13 m; side exhaust |
| Nose lift RCS | `nose_up/down`: (0, +0.2384 / -0.7317, 1.13) m |
| Wing-root side RCS | `r/l_root`: x ±12.47, y -0.1628, z 19.1459 m; radius 0.2 m |
| Wing-root lift RCS | `r/l_root_up`: x ±13.37, y 0.4933, z 19.7063 m; `r/l_root_down`: y 0.0898 m at the same x/z; radius 0.2 m |
| Cockpit eye | (0, 0.708, 2.862) m, in the cabin behind the windshield's middle pane ("The cabin", below) |
| Navigation lights | wing tips, tailplane crest, cabin light behind windshield |
| Docking | none |
| Collision | 102 boxes on the measured body, wings, nacelles and other parts |

Current points are calculated from `tools/procgen/assets/ea_shuttles.py` and `tools/procgen/parts/ea_atmo_shuttle.py`; main engine exits
come from the measured nozzle table. The Kestrel has no docking port.

## In the game

`assets/ships/ea_atmo_shuttle.tres`: 115 t, four 0.44 MN pods (15 m/s²), 33/33/47 deg/s and 300 hull points. Callsign
`KESTREL`; see the [shared traffic rule](../ea-shuttles-pipeline.md#shared-checks).

## Compare command

```sh
.venv/bin/python3 -I tools/refview/compare.py references/EA_Atmospheric_Shuttle.stl ea_atmo_shuttle --length 29 --right=-x --up=+z --aft=+y
```

## M10-T97 rebuild (Q115)

The first build (T57, resized by T69) lofted the lifting body through 15 stations and built the rest from sections: silhouettes
0.973 / 0.974 / 0.932, 48 of the 69 section planes below at 0.90, 11 of the reference's 35 pieces filled, 3 074 triangles against
the reference's 9 784 (the review of 2026-12-02 put it at 75 %). T97 rebuilds it to the fighter recipe (`docs/howto-faction-fighter.md`).

**Measured, then built.** `tools/refview/ea_atmo_shuttle_measure.py` reads `references/EA_Atmospheric_Shuttle.stl` (mapping
`-x, +z, +y`, 29 m, Q65) into `tools/procgen/parts/ea_atmo_shuttle_data.json`, with the crew shuttle's readers: numbers only, no
triangle copied. The table keeps the STL's licence (CC BY-NC-SA 4.0, Q118): the script writes its `"_licence"` key, and
`docs/third-party.md` credits it ("Reference-derived data"; the Thingiverse link is pending, the maintainer supplies it).

The reference is 35 shells, all 0.3 m or more; the table holds 22 (494 slabs, 10 059 corners): the body, the canopy, the fin, the
tailplane and the centre nacelle measured on their starboard halves and mirrored; the intakes, the wings and the outer nacelles
measured once as mirrored pairs; and the vanes and their struts centred on their engines (below). The canopy is open along its
foot, so its whole rim is filled before it is measured, and it is stacked along z (`AXES` in the script): across x, the axis with the
fewest slabs, its back came out as 158 slivers a centimetre wide with a step between each, which the game drew as streaks and specks
and a broken band. Each measured frame is squared to a true rotation first (a frame a fraction of a degree off skewed the wing by
6 cm). The nozzles' knife-edge rims (1.2 cm) are left out; the fin reads 0.933 against its own shell, the walls inside it at x 0.

**The vanes are centred and mirrored, a departure from the reference (the maintainer, 2026-12-03).** The reference's vanes and their
struts sit 0.12 to 0.19 m to starboard of their engines, and its vanes are yawed about a degree. The build puts them on their
engines' axes, mirrored. `vane_shifts` and `centred` in the script move each part across (x only): a vane or a middle strut is first
turned square to the ship's x about its own middle, then moved until it is centred on its engine; a pair of side struts is moved
together until the pair is centred there. The three engines' sets are one design, so the centre engine's is measured: its vanes
and middle struts on their starboard halves and mirrored (side `c`, in a frame turned only about x), and each pair of side struts as
its starboard one and that one's mirror image, both in the `vanes` piece (side `p`). The same set, made whole, is moved to the
starboard engine (side `r`, in `engine_r`; the pipeline mirrors it to port). The reference's own vanes are not mirror images either:
each vane's port blade is 1 to 4 cm thinner than its starboard one, and the build mirrors the starboard one (the better of the two).
**How they are scored:** every section plane and the per-piece fill are cut against the reference with its vanes and struts moved as
above (`centred`; `reference()` in `test_ea_atmo_shuttle_recipe.py`), never against them where the reference has them.

**The mesh** (`parts/ea_atmo_shuttle.py`) builds every stack, thins it (T94: 3 mm, the canopy 1 cm) and redraws each flat side
(`parts/flat_fill.py`); faces shut inside another shell are left out of the drawn mesh (Q125). A halved shell's corners within 2 mm
of the centre plane are put on it, so no millimetre sliver stands on the seam (one stood in the pilot's view). 13 710 triangles
drawn of the small craft's 30 000 (18 572 with the hidden faces; the whole table is 45 112; the mirrored vanes take more slabs than
the reference's own). The small faces of a curved skin are
charted by the way they face (`charted`, through `ea_shuttle.soup`'s `chart_of`), not in one top-down chart where the canopy's sides
lay over its top. The windshield's panes are charted on their own: seen square on they lie behind the frames round them, and
sharing a chart with them blurred dark blots onto the front. The solid front round them is one chart too, seen square on to its
45-degree slope (`_front_chart`): its facets lean either side of 45 degrees, and charted by the way each faces they alternated
between two pictures. Texel 4.38 cm on the 2 048 px atlas (T57: 3.45 cm, with faces sharing texels), so `EaAtmoShuttleTests.TEXEL_M` is
0.05, as the other rebuilt shuttles'. Mass (115 704.5 kg, T69's) is shared out by measured skin; the hit volumes are boxes over the
body's skin by run and sector, boxes along each wing's dihedral, a capsule per nacelle and boxes round the rest, 102 against 71.

**Scores** (`tools/procgen/tests/test_ea_atmo_shuttle_recipe.py`; "before" is the T57/T69 build on the same planes):

| Check | Before | After |
|---|---|---|
| Silhouettes top / side / front | 0.973 / 0.974 / 0.932 | 0.998 / 0.996 / 0.993 |
| L / W / H against the reference | 1.000 / 0.999 / 0.988 | 1.000 / 1.000 / 1.000 |
| Section planes at 0.90 (`ATMO_SECTION_PLANES`, all read plain) | 48 of 69 | 66 of 69, and the 3 through the vanes' prongs waived at 0.80 (upper vanes z 27 0.819, lower vanes z 24.5 0.821, tailplane z 27 0.859, whose window takes in the upper prongs); next worst lower vanes z 23 0.916, intakes z 13 0.925; each the same against the unthinned table |
| Per-piece fill (35 shells of 0.3 m+): the best of plain, filled and outline | 11 | 35; read plain 33, the outer engines' lower vanes 0.866 and 0.890 (filled 0.915 and 0.963) |
| Triangles drawn | 3 074 | 13 710 |
| Texel | 3.45 cm | 4.38 cm |
| Hit boxes | 71 | 102 |
| Babylon 5 bay clearance, centred / off by 2 m and 2 degrees | 5.29 / 2.40 m | 5.27 / 2.37 m (the test asks 5.0 / 2.0, unchanged) |

**Waivers** (the maintainer, 2026-12-03):
- The texel, 4.38 cm against the small craft's 4 cm (the curved skin no longer shares texels), as the other three rebuilt hulls: accepted.
- The nozzles' 1.2 cm rims left out (their outlines cross): accepted.
- The vanes centred and mirrored (above) is a deliberate departure, not a waiver. What it costs: the three cuts through the prongs at
  0.82 to 0.86 (`MIRRORED_VANE_CUTS`, floor 0.80) and two outer lower vanes that fill only filled, because the reference's own blades
  are not mirror images.

The canopy is thinned at 1 cm (the rest at 3 mm), within the recipe. Where the canopy narrows aft (z 15 to 19.8) its sections read
0.93 to 0.94; the unthinned table reads the same, so the thinning costs nothing there.

**Detail checklist** (components of 0.3 m or more, by region; all built from their measured shells): the lens-shaped lifting body
with its blunt rim, the flat stern with its recess and the rim round it, and the dorsal shelf at the stern (z 21.7); the canopy hump along the back (3.9 x 1.5 x 18.3 m) with its windshield: a solid sloped front with three sunk panes between frames and posts; an
intake hump on each shoulder, open at its mouth; a wing each side (dihedral, the step in its trailing edge, the tip); the fin and
the swept tailplane on it; three nacelles with their nozzles, the outer two on struts; on each nacelle a forked vane above and
below, each on its strut, centred on its engine and mirrored. 35 of 35 pieces built and filled (33 read plain); none painted in
place of geometry.

**Kept from T57 and T69:** the approved paint (ATMO_LOOK, option C: the fleet grey, one red band), laid out on T57's hull and grown
with it (`ATMO_PAINT_K`); the five chunks and the wing folds (`data/ships/wing_folds.json`); the thrusters (now on the measured skin:
the wing roots' side and lift ports, the nose's retros and ports), the running lights, the engine plumes (out of the measured throat,
radius 0.66 m, on the nacelles' measured axis, y -0.532), the ShipSpec and the catalogue entry (29.0 x 51.6 x 9.7 m). It has no
docking port. Folded for a bay (90 degrees about the wing roots) it is 23.3 m across and 19.5 m tall; the Asimov's bay berth and T70's clearances pass unchanged.

**Changed.**
- The pieces are named for the table (`body`, `spine`, `intake_r`, `wing_r`, `tail`, `engine_c`, `engine_r`, `vanes`).
- The windshield's glass is its three panes only (0.66 m²): a forward-facing canopy face ahead of z 2.95 sunk more than 2 cm inside
  its section's convex outline (`_sunk`, `PANE_DEPTH_M`); the solid front, the frames and the posts are hull grey, as on the
  reference (T57 and the first rebuild glazed the whole slope). `test_cockpit_views.py` passes.
- The pieces' members: `engine_r` is the outer nacelle with its vanes and struts; `vanes` is the centre engine's set.
- The windshield's solid front wears the hull's plates laid on its slope (`dress_atmo`, `ATMO_FRONT_PLATE_M`): by each facet's
  facing they changed field from facet to facet, and plates a few texels across blurred into dark blots seen square on.
- Frame rate (2026-12-03, free flight, the same views, three runs each alternating old and new, 1920 x 1080): draw calls 37 cockpit
  and 36 chase for both; GPU time 0.45 / 0.42 ms (T57) against 0.46 / 0.42 ms (the rebuild); frame rate 350 to 520 (T57) against
  245 to 540 (the rebuild) cockpit, 340 to 515 against 360 to 540 chase. The frame is bound by the CPU, which other work on the
  machine shared; the first round's 112 against 475 was that, not the hull.

Sheets: `references/screenshots/M10-T97 civilian rebuild/kestrel/` (`views.png`, `closeups_1.png`, `closeups_2.png`,
`failed_planes.png`: the reference with its vanes centred, before and after; `windshield_before_after.png` and `gpu/`: the game's renderer;
`before_after_look.png`: all of them in one).

```
.venv/bin/python3 -I tools/refview/ea_atmo_shuttle_measure.py
```


### Fidelity scores

The first-build T57/T69 score is 0.973 / 0.974 / 0.932. The T97 row is below.

| Ship | Part | Top | Side | Front | Length | Width | Height | Date |
|---|---|---:|---:|---:|---:|---:|---:|---|
| `ea_atmo_shuttle` | whole craft at 29 m, after T97 rebuild | 0.998 | 0.996 | 0.993 | 1.000 | 1.000 | 1.000 | 2026-12-03 |

## The cabin

`cockpit_interior.obj`, drawn by `tools/procgen/parts/ea_atmo_cockpit.py` with the kit the small Earth civilians share
(`parts/ea_cockpit_kit.py`: paints, dash, panels, keys, vents, lamps, the seat and stick, the baked light).
- **The view out** is the windshield's own three panes, each framed from inside by a stepped gray frame; thick posts stand between them.
  The eye lies just behind the middle pane, so the cabin is drawn in meters round the eye and shrunk toward it (`SCALE`): what the pilot
  sees is the same, and nothing stands outside the hull's glass.
- **Inside:** gray boards with dark insets, green and amber keys, a red band under the dash and on the consoles, the uniform three
  screens with a square radar block, the lamp row, a brown seat, a stick, a door in the bulkhead.
- **Cockpit view:** the hull's faces that pass through the cabin wear the hull's paint under a name with `canopy` in it
  (`CABIN_ROLE`), so the game leaves them out while the pilot looks through it. The textures and the textured hull are byte for byte the
  ones from before.
- `tools/procgen/tests/test_ea_cockpits.py` holds the cabin against the hull: every line of sight out passes a pane, no piece of the
  hull shows inside.
