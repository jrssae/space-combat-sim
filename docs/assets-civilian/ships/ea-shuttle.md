# EA crew shuttle (`ea_shuttle`, M10-T57)

The parts are in `tools/procgen/parts/ea_shuttle.py`, the style in `tools/procgen/styles/ea_shuttle.py`, and the asset builder
in `tools/procgen/assets/ea_shuttles.py`. The shuttle was rebuilt from measured reference shells in M10-T97; T57 data below is
labelled as first-build history. Shared scale and runtime rules are in [the EA shuttles pipeline](../ea-shuttles-pipeline.md).

## Measurements and first build (T57)

| Measure | T57 first build, later resized by T69 |
|---|---|
| Size (L x W x H) | 38.00 x 18.76 x 10.72 m (authored 18.64 x 9.20 x 5.26 m) |
| Triangles (30,000 budget) | 1,456 |
| Texel, atlas fill | 3.8 cm, 0.74 |
| Texture memory, high / low (16 / 6 MB budget) | 13.3 / 3.3 MB |
| High-set GPU memory (RX 6950 XT, sheet run) | about 13 MB |
| Chunks | `bow`, `cabin`, `stern` |
| Collision primitives | 65 |
| Sample spacing | authored 0.20 m, grown to 0.41 m |

## Parts (T57 first build)

Authored frame: x to starboard, y up, z aft from the nose; x and y lie on the reference box centre. An octagonal hull runs through
four stations of the tapered nose (z 0.55 to 5.45), then stays level to the stern bulkhead (z 17.41), with its centre line 0.31 m
under the box centre. Cuts at z 5.45 and 12.8 make three chunks. The nose carries off-centre docking and sensor blocks (the only
non-mirrored fittings), the cockpit hood and window, and a pipe slab on each flank. Six framed blocks line each flank; three
pipes and a manifold run along each roof side with a ridge between; more pipes and boxes sit under the keel. The raised spine and
tall stern plate carry the hatch, three cross fins and a crown box sit on the roof, and boxes cover the four aft chines. The
bulkhead's wing plates hold two engine panels, followed by six flaps to z 18.64.

**Fidelity (Q10).** The T57 first build's silhouettes were 0.984 / 0.984 / 0.971. The T97 rebuilt scores are in the [rebuild
section](#m10-t97-rebuild-q115) and the shared guide row below.

## Appearance (T57, Q11)

The `ea_civilian` texture pack uses 3 cm seams, mixed 0.2 to 2.4 m plates and small proud hatches. The maintainer chose option C
from the 2026-11-20 sheets in `references/screenshots/M10-T57 EA shuttles/`: worn darker grey (#8D8F8A; panels #73756F; machinery
#3F4144), heavier grime and edge wear, a green band (#2E8B4E) round the nose from z 1.35 to 2.25, number 03 (#62D0BE) on the
roof, five dark slots on each upper chine, and blue-white stern panels (#DCE8FF, the Saturns'; no still shows the warm red-white they first had, Q301). Options A (pale grey-white, red-orange 25)
and B (fleet grey, blue 18) were not chosen; show stills carry all three bands.

## Hardpoints

The table records the T57 first build and is historical. The T97 rebuild map follows it. Coordinates are in the authored frame;
`hardpoints.json` uses the body frame after subtracting the generated centroid offset.

| Hardpoint | T57 first-build location |
|---|---|
| Thrust line and centre of mass | y -0.31 m |
| Main pods | `l/r`: (±2.36, -0.31, 17.96) m, radius 0.6 m |
| Retro pods | (±1.5, -0.31, 0.55) m |
| RCS | 12 ports on the bow/stern flanks, roof and keel |
| Cockpit eye | (0, 1.2, 2.9) m |
| Navigation lights | third flank block, roof crown box |
| Docking | `stern_hatch`, (0, -0.31, 18.30) m, out aft |
| Collision | eight hull sides as slabs 0.8 m deep per chunk, a core box inside the chines and boxes for fittings |

### Current hardpoints (T97)

The measured build keeps the thrust axis at y -0.632 m. Authored coordinates below are before the centroid offset is subtracted in
`hardpoints.json`.

| Hardpoint | Current location |
|---|---|
| Main pods | `l/r`: (±3.9957, -0.632, 36.5506) m, radius 1.22 m |
| Retro pods | (±3.06, -0.632, 0.47) m, radius 0.34 m: small nozzles (`BRAKE`) standing on the nose's face, which is at z 0.83 |
| Bow side RCS | `r/l_bow`: x ±6.4735, y -0.632, z 6.5 m; side exhaust |
| Stern side RCS | `r/l_stern`: x ±8.9604, y -0.632, z 31.6 m; side exhaust |
| Bow lift RCS | `r/l_bow_up/down`: x ±2.85, y +1.4892 / -2.7533, z 3.7 m |
| Stern lift RCS | `r/l_stern_up/down`: x ±3.1, y +4.0544 / -5.2953, z 29.6 m |
| Cockpit eye | (-1.05, 2.365, 5.84) m, in the port seat behind that half of the hood's window ("The cabin and the open slots", below); `hardpoints.json` subtracts the generated centroid offset |
| Navigation lights | side lights on flank blocks, top light on the stern crown, cabin light behind the hood |
| Docking | `stern_hatch` at z 37.2385 m, out aft |
| Collision | 128 boxes/slabs following the measured shells; no slab extends over 0.3 m beyond the hull box |

The camera point above is the measured hood anchor in the authored part frame. The rebuild notes the camera's correction relative
to the T57 view. The current RCS and pod locations come from `tools/procgen/assets/ea_shuttles.py` and
`tools/procgen/parts/ea_shuttle.py`.

## In the game

`assets/ships/ea_shuttle.tres`: 250 t, two 1.5 MN pods (12 m/s²), 28/28/42 deg/s and 400 hull points. It is an
`earth_alliance` catalogue civilian with `random_pool: false`; see the [shared traffic rule](../ea-shuttles-pipeline.md#shared-checks).

## Compare command

```sh
.venv/bin/python3 -I tools/refview/compare.py "references/EA Shuttle.stl" ea_shuttle --length 38 --right=-x --up=+z --aft=+y
```

## Rebuild

## M10-T97 rebuild (Q115)

The first build (T57) lofted the crew shuttle through four stations and hung boxes on it: silhouettes 0.984 / 0.984 / 0.971, but
24 of the 44 section planes below at 0.90, 69 of the reference's 282 pieces filled, 1 456 triangles against the reference's 10 449
(the review of 2026-12-02 put it at 65 %). T97 rebuilds it to the fighter recipe (`docs/howto-faction-fighter.md`). The maintainer
approved the look and the four waivers below on 2026-12-03 (Q125).

**Measured, then built.** `tools/refview/ea_shuttle_measure.py` reads `references/EA Shuttle.stl` (mapping `-x, +z, +y`, 38 m)
into `tools/procgen/parts/ea_shuttle_data.json`: numbers only, no triangle copied. The table keeps the STL's licence
(CC BY-NC-SA 4.0, Q118): the script writes its `"_licence"` key, and `docs/third-party.md` credits it ("Reference-derived data").

The reference is 298 shells, nearly all flat-sided, so each is measured as a **stack of slabs** across the axis that needs the
fewest: per slab, the corners of its section where it starts and where it ends (`tools/procgen/parts/slabs.py` builds, cuts,
charts and thins such a stack). 282 shells are 0.3 m or more; the table holds 162 (473 slabs, 8 758 corners): 27 astride the
centre plane, measured on their starboard half and mirrored, 120 of a mirrored pair, measured once, and 15 on the bow with no
twin, built where they sit. The 16 shells under 0.3 m are left out (the script prints the count). A shell open where it stands
against another has its gaps filled before it is measured; 15 shells lying askew (the cheek pods' fittings) are measured in
their own frame. Each stack is checked against its own shell by sections (0.95; the script names the nine below it, 0.89 to
0.92, and the one shell it measures as a plain prism, a 0.10 m plate).

**The mesh** (`parts/ea_shuttle.py`) builds every stack and thins it (T94, `slabs.lean`: 3 cm, 2 cm on the cheeks, whose pods cross their walls, 1 cm on a pipe or a rail under
0.6 m, then each flat side redrawn in as few triangles as its rim asks for): 28 651 triangles of the small craft's 30 000 (the
whole table is 43 259). Mass (478 700 kg as T57's, shared out by measured skin) and the hit volumes come from the whole table.
The hull is one shell cut at z 11.11 and 26.09 into the bow, cabin and stern chunks, each closed at its cut. The texel is 4.48 cm
on the 2 048 px atlas (T57: 3.83 cm with a third of the skin), so `EaShuttleTests.TEXEL_M` in `test_ea_shuttles.py` is 0.05, as the
Flyer's and the Centauri shuttle's.

**Scores** (`tools/procgen/tests/test_ea_shuttle_recipe.py`; "before" is T57's build on the same planes):

| Check | Before | After |
|---|---|---|
| Silhouettes top / side / front | 0.984 / 0.984 / 0.971 | 0.999 / 0.998 / 0.996 |
| L / W / H against the reference | 1.000 / 0.999 / 0.998 | 1.000 / 1.000 / 0.999 |
| Section planes at 0.90, read as they are | 24 of 44 | 37 of 44 |
| Section planes at 0.90, as `SHUTTLE_SECTION_PLANES` reads them | 29 of 44 | 44 of 44 (worst: stern hatch z 36.9 and 37.1 0.909, engine block z 36.1 0.922, stern kit z 34.9 0.930) |
| Per-piece fill (282 shells of 0.3 m+) | 69 | 279 filled, 3 waived by name |
| Triangles | 1 456 | 28 651 |
| Texel | 3.83 cm | 4.48 cm |
| Hit boxes | 65 | 128 |
| Babylon 5 bay clearance, centred / off by 2 m and 2 degrees | 9.48 / 7.45 m | 9.39 / 7.22 m (the test asks 9.0 / 7.0, unchanged) |

Two ways of reading a plane (`SHUTTLE_SECTION_PLANES` flags), because many of the reference's shells are open where they stand
against another: `closed` (against the reference with each shell's gaps filled, `ea_shuttle_measure.closed`) and `outline` (rows
filled between their outer edges).

**Waivers (approved by the maintainer, 2026-12-03, Q125).**
- Seven stern planes are read `closed` or by `outline`, not as they are: stern kit z 32.1 (0.619 plain, 0.999 closed), engine
  block z 35.8 (0.851, 1.000 outline), engine nozzle z 35.8 and 36.3 (0.719 and 0.876; 0.968 and 0.955 outline), stern hatch
  z 36.3 (0.661, 1.000 closed), z 36.9 and 37.1 (0.526 and 0.525; 0.909 closed and outline). The cause is the reference's, not
  a missing part: the four side rails at x 9 (y -1.3 and 0.1, z 32.5 to 37.4) and the roof's manifolds are open shells, and a
  row through an open shell does not close, so the plain fill draws a bar across the whole window at the rails' heights (no
  shell of the reference spans the stern there). The build's surfaces are the measured ones; T57's build scores 0.34 to 0.66
  on the same planes read plain.
- Per-piece fill, by name (`PIECE_WAIVERS` in the test): the two upper stern side rails (0.3 x 0.4 x 4.9 m at x 9.0, y 0.1),
  0.77: the reference's is a channel 0.10 m wide with its inboard side open, built as the closed bar its three walls bound;
  and a 0.6 x 0.2 x 0.1 m plate on the nose's face, 0.87: 15 pixels thick in its window. The whole table scores the same.
  `tools/refview/piece_fill.py` assumes closed shells; the test reads each cut plain, against the closed reference and by
  outline, and takes the best (227 of the 282 pass read plain).
- Not built: the reference's 16 shells under 0.3 m.
- The texel, 4.48 cm against the small craft's 4 cm (three times the skin on the same atlas).
- The lean mesh strays up to 3 cm from the table (1 cm on pipes and rails) against the recipe's 1 cm: under a texel; no plane
  moves by more than 0.03 against the whole table's (`THINNING_COSTS` 0.04; the roof's plan loses the most, its pipes).

**Detail checklist** (components of 0.3 m or more, by region; all built from their measured shells):
the octagonal hull with its tapered nose, the flared stern skirt and the slots along the upper chines; on the nose's face the
docking and sensor blocks, off centre as the reference has them (15 shells, the largest 3.9 x 1.9 x 1.5 m to port); a cheek pod
on each flank of the nose (4.4 x 2.5 x 9.5 m) with two fittings; the cockpit hood (7.1 x 1.7 x 6.1 m) with its sunk window;
on the roof a rail housing each side (17.5 m), the central fairing (9 m), four tubes forward (4.9 m), two pipe runs each side
(12.1 and 11.7 m) and the antenna block; under the keel the same pipe runs and four tubes (4.4 m); six framed panels with
their clamps along each flank (35 shells a side with the roof's and keel's); the raised spine (4.2 x 9.5 x 14.7 m); three
manifolds across the stern's roof (7.9 m) with three rails on top; a pod on each of the four chines aft (3.6 x 2.9 x 5.6 m)
with its flaps, vanes and rails (81 shells a side); two side rails each side with their struts; the bulkhead's wing plates with
the sunk engine panels and the arches over them; the hatch plate (2.4 x 6.2 m) with its two rings. 17 of the pipes, tubes and
rails are round (eight sides or more), not boxes. 282 of 282 pieces built; none painted in place of geometry.

**Kept from T57:** the approved paint (Q90: the grey patchwork, the green nose band with its number, seams, hatches, the five
dark slots on each upper chine), laid out on T57's hull and grown with it (`PAINT_K`), so the same seams and marks sit on the new
skin; the style module is untouched. The reaction drive's two plumes, now out of the measured engine panels (in the panels' outline, a slot that tapers outward: `mouths[]`), the
braking nozzles on the nose's face, the six cosmetic RCS ports a side, the running lights, the hatch's docking port (z 37.24), the
three chunks, the ShipSpec, the catalogue entry and its size on the catalogue page (38.0 x 18.8 x 10.7 m).

**Changed.**
- The pilot's eye sits behind the hood's measured window; `test_cockpit_views.py` passes.
- The hit volumes follow the measured shells: a slab under each large flat side of the hull, a box round each fitting of 0.6 m or
  more (neighbours merged), 128 boxes against 65. No slab stands more than 0.3 m past the hull's own box.
- The pieces are named for the table (`hull_bow`, `hull_cabin`, `hull_stern`, `nose_blocks`, `nose_pipes_r`, `hood`, `spine`,
  `engine_r`, `stern_plate`, `fittings_<chunk>[_r]`); the T57 tables above describe the first build.
- The chine slots are now real recesses, so the paint's dark marks have no flat chine to sit on: every face inside a slot
  (`in_slots`) wears the window's dark glass, matte, and shades with the chine's normal (`slot_normals`). The game's clear coat
  (`settings.hull_sheen`) lies over the whole hull at one sharpness whatever the paint's roughness, and the slots' level floors
  mirrored the key light into a top view: the forward port slots read nearly white. With the chine's normal they light as the
  approved painted slots did.

Sheets: `references/screenshots/M10-T97 civilian rebuild/ea_shuttle/before_after_look.png` (the views, the cockpit view and the
20 planes that failed at baseline, reference beside before and after).

```
.venv/bin/python3 -I tools/refview/ea_shuttle_measure.py
```



### Fidelity score

| Ship | Part | Top | Side | Front | Length | Width | Height | Date |
|---|---|---:|---:|---:|---:|---:|---:|---|
| `ea_shuttle` | whole craft at 38 m; T57 was 0.984 / 0.984 / 0.971 | 0.999 | 0.998 | 0.996 | 1.000 | 1.000 | 0.999 | 2026-12-03 |

## The cabin and the open slots

`cockpit_interior.obj`, drawn by `tools/procgen/parts/ea_shuttle_cockpit.py` with the small Earth civilians' kit
(`parts/ea_cockpit_kit.py`). What the hull and the interior share (the eye, the window, the slots, the space inside) is in
`parts/ea_shuttle_cabin.py`.
- **The view ahead** is the hood's own window. The pilot has the port seat, square behind the port pane: from the middle, the wall
  between the two panes would stand in the line of sight. The starboard pane is sunk behind its mouth, so from the port seat only a
  narrow part of it is open.
- **The ten slots are openings.** Each slot's floor is a hidden face (`HIDDEN`: it still closes the hull's shape, and is not drawn), with a
  dark space 0.8 m deep behind it, nine flat sides a slot (`wells`). Their paint takes a sliver of the atlas. Over the half-high
  bulkhead the pilot sees them along the passenger hold, looking over either shoulder.
- **Inside:** dark charcoal, two seats, pale square grips on pedestals, a console with green keys between the seats, red slanted
  strips on the starboard wall, gray-blue screens on the port one, two small red lights high on the bulkhead, yellow and red lines on
  the dash's gray blocks, the uniform three screens with a square radar and the lamp row.
- **Cockpit view:** the hull's faces that run through the cabin (`in_cabin`: the nose's roof, some of the hood) wear the hull's paint
  under a name with `canopy` in it, so the game leaves them out while the pilot looks through it; the livery paints them as before.
- The body's origin moved 2 mm and the center of mass 12 mm with the slots' faces.
- `tools/procgen/tests/test_ea_cockpits.py` holds the cabin against the hull, the slots too.
