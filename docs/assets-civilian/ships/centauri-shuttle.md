# Centauri shuttle (centauri_shuttle)

The ship has its own asset, parts and style modules on the shared civilian small-craft pipeline. Unarmed reaction drive (Q93).

## Measurements

| Measure | Value |
| --- | --- |
| Size (L x W x H) | 36.00 x 51.96 x 13.47 m |
| Triangles (budget 30 000) | 3 774 (1 794 without the wing lamps) |
| Texel | 3.4 cm |
| Texture memory, high / low set (budget 16.0 / 6.0 MB) | 13.3 / 3.3 MB |
| Video memory on the GPU, high set (RX 6950 XT, sheet run) | about 13 MB |
| Chunks | `body`, `stern`, `wing_l`, `wing_r` |
| 90 % compare: top, side, front IoU | 0.957, 0.959, 0.925 |

## Parts

| Craft | Authored parts (x starboard, y up, z aft from nose) |
| --- | --- |
| centauri_shuttle | A flat delta body lofted with hard edges through 12 stations: flat deck faces from the centre line to a blunt rim, a keel that bulges a little at half width, deeper aft (y -2.8 at the nose, -5.75 at the stern face, z 33.6); the half width grows from 2 m to 9 m at z 20.5 and on to 15 m along the wing roots. On it: a spine from z 6.3 to 34.8 with the canopy on its first runs; a blister either side (x 3.66, 12 m long); five louvres either side at z 29.4 to 33.8 with gold tops. Under the stern a keel pod (y -5.9) on a strut; one nozzle either side of it (x 3.3, y -2.28, radius 2, exit z 35.5). The wings: eight sections from x 11.5 inside the body to the tips at x 26 and y 6.6, the leading edge swept from z 23.6 to 32, the trailing edge at z 35.5 to 36; gold leading edges; nine round lamps (radius 0.28 m) along each trailing edge, for a style with a `running_light` finish. |

## Reference corrections

The STL has no tail fin; the tall swept side shape is the upswept wing tip. It has one large nozzle on each side of the keel.

## Appearance

- **Centauri shuttle: D2, chosen by the maintainer (2026-11-25, Q89).** Violet #7540B0 (machinery #3A1F60), between the earlier,
  too dark "Centauri violet" #5A3A86 and the too bright #8A44D0, with a touch of the stills' magenta. Q83's skin as a soft mottle:
  darker clouds at 6, 2.4 and 0.9 m (seeded noise, the edges blended; no plates, no seam lines). Gold (#DEBA60) on the deck: three
  lines across it and one along each side, 44 small panels of mixed size, a crest of our own either side of the spine (a ring open
  at the top round a rising crescent and a spike, on a bar); a 0.5 m brass strip (#B8913E) down the middle of the violet spine;
  gold on the louvres' tops and the wings' leading edges. Nine round lamps glow red with an orange tinge (#FF3418) along each
  wing's trailing edge, readable at 60 m; the nozzles glow pink-white. Option sheet of the last round:
  `centauri_shuttle_option_sheet.png`; D2's views: `shots/centauri_shuttle_d2_top.png`, `_d2_60m.png`.

- **Shine: dull, as in the stills.** The paint is rough (0.65, drifting by 0.07 over 1.5 m), the gold 0.57 at 0.7 metal, the nozzles 0.55; a fifth of
  the hulls' clear coat at roughness 0.8 (`coat`), and a weak mirror (`glint.specular` 0.2), so the violet keeps its color where the star
  lies ahead. The numbers are at the top of `styles/centauri_shuttle.py`.

## T58 first-build hardpoints (historical)

No docking_ports entry; the shuttle lands in a bay (Q93).

| Hardpoint | Location and notes |
| --- | --- |
| Thrust line and centre of mass | y -2.28 (the nozzles' axes) |
| `pods[]` main | `l`, `r`: the two nozzles either side of the keel, (±3.3, -2.28, 35.5), radius 1.6 |
| `pods[]` retro | the nose, (±1.2, -2.25, 1.0), radius 0.3 |
| `rcs[]` | the nose each side, up and down; the side thrust on the outer (lower) face of each wing's root, (±16.0, -0.62, 31.0), with a port up and a port down beside it at x ±17.0 (Q97), the root ports 0.2 m in radius; none at the wing tips (10, Q93) |
| `muzzles[]` | none (Q93) |
| `cockpit_camera`, `nav_lights.cabin`, `screens` | in the cabin, (0, -0.25, 8.06), 0.6 m behind the canopy's middle pane ("The cabin", below) |
| `nav_lights` port and starboard, top | the wing tips; the spine's crown aft |
| Chunks | `body`, `stern`, `wing_l`, `wing_r` |
| Collision | 28 boxes: the body's runs, the spine, blisters, louvres, keel pod and nozzles; each wing a box per pair of sections, leaning with its rise but square to the hull's length (the tip's upright) |

## Current hardpoints (M10-T97)

Coordinates below are authored-frame points on the measured hull before `hardpoints.json` subtracts the generated centroid
offset. Main pods and retro pods mirror across x; the centreline nose ports do not. The current generator is
`tools/procgen/assets/centauri_shuttle.py`, using the measured anchors in `tools/procgen/parts/centauri_shuttle.py`.

| Hardpoint | Current location and notes |
| --- | --- |
| Thrust line | y -2.28 m |
| Main pods | `l/r`: (±3.29, -2.28, 35.531) m, radius 1.838 m |
| Retro pods | (±1.2153, -2.4465, 0.24) m, radius 0.2 m: a pipe from each housing out to the nose's edge (`BRAKE`); at the housing itself (z 1.546) the jet burns inside the nose |
| Nose side RCS | `r/l_nose`: x ±2.018, y -2.2865, z 2.0 m; exhaust sideways |
| Nose lift RCS | `nose_up/down`: (0, -1.3763 / -3.0426, 4.0) m |
| Wing-root side RCS | `r/l_root`: x ±15.0, y -1.3482, z 30.6284 m; radius 0.2 m |
| Wing-root lift RCS | `r/l_root_up`: x ±16.0, y +0.4877, z 30.9571 m; `r/l_root_down`: y -0.7591 m at the same x/z; radius 0.2 m |
| `muzzles[]` | none (Q93) |
| Cockpit camera | the pilot's eye in the cabin, authored anchor (0, -0.25, 8.06) m |
| Navigation lights | wing tips; spine crown aft |
| Docking | none; it lands in a bay (Q93) |
| Chunks | `body`, `stern`, `wing_l`, `wing_r` |
| Collision | measured body and stern parts plus wing boxes following the rise; see `test_centauri_shuttle_recipe.py` |

## In the game

| Ship data | Value |
| --- | --- |
| Mass (the generator's estimate) | 87 t |
| Drive | `reaction`: two pods of 0.61 MN (14 m/s²), retros 0.2 MN each (4.6 m/s²) |
| Sideways and vertical thrust | 0.435 MN (5 m/s²) |
| Turn rates (pitch, yaw, roll) | 30, 30, 40 deg/s |
| Inertia; RCS torque | (10.6, 11.4, 7.6) x 10⁶ kg m²; (9.3, 10.0, 6.7) MN m |
| Hull points (`loadouts.json`) | 250 |
| Guns | none |
| Plumes | pink-white, one from each of the six nozzles in its own size (`mouths[]`; `main_plume_scale` 3.2), retros and RCS as every small craft |

## Compare command

.venv/bin/python3 -I tools/refview/compare.py references/Centauri_Shuttle.stl centauri_shuttle --length 36 --right=+y --up=+z --aft=+x

## Centauri shuttle: the rebuild (M10-T97, Q115)

The first build (T58) drew the shuttle from a handful of stations: silhouettes 0.958 / 0.959 / 0.926, 3 of 27 section planes at
0.90, 3 774 triangles against the reference's 88 179. T97 rebuilds it to the fighter recipe (`docs/howto-faction-fighter.md`).
The maintainer approved the rebuild on 2026-12-03: its look, its waivers (below) and the lower bay clearance against Q99's.

**Measured, then built.** `tools/refview/centauri_shuttle_measure.py` reads `references/Centauri_Shuttle.stl` (mapping
`+y, +z, +x`, 36 m) into `tools/procgen/parts/centauri_shuttle_data.json`: numbers only, no triangle copied. The table keeps the STL's licence
(CC BY 4.0, Q118): the script writes its `"_licence"` key, and `docs/third-party.md` credits it ("Reference-derived data").

| Table | What it holds |
|---|---|
| `body`, `recess` | 49 hull sections (a true diamond: deck and belly flat across) and the stern's pocket (z 32.12 to 33.71) |
| `lofts` | spine (rails, ribs, ridge), stern column, keel housing, wing (both skins, x 8.2 to 25.98), blister, the frame at its front |
| `nozzles` | three a side at x 3.29 / 6.81 / 9.44, y -2.28: bell profile (outside and inside), dished throat ring, 24 teeth, three housings of 11 fins, two pipes |
| `thrusters` | four a side: axis, eight fins each (where they stand, reach, crest) |
| `pieces` | the other 94 shells of 0.3 m or more (starboard and centre), each a small loft: deck fins, rails and posts, 28 radiator slats a side, thruster tubes, nose fin and plates, retro housings, canopy bars, tanks, hooks, skids, tip pod |

Every reference shell of 0.3 m or more is in the table (the script prints the ones left out: none).

**The mesh** (`parts/centauri_shuttle.py`) lofts every table and thins it (T94's `lean`: 3.5 cm on the hull, 1.2 cm on the wing,
a tenth of its thickness on a fitting): 29 144 triangles of the small craft's 30 000 (the whole table is 93 456). Mass
(87 400 kg, shared by skin area) and hit boxes come from the whole table. Fittings thinner than 0.6 m are one atlas chart each and
the hull's skin is cut into five runs, which brings the texel from 5.8 to 4.97 cm on the 2 048 px atlas (the first build: under
4 cm with a third of the skin). The limit is 5 cm, so the margin is thin: the packer's result moves by 0.2 cm with small changes.

**Scores** (`tools/procgen/tests/test_centauri_shuttle_recipe.py`):

| Check | Before | After |
|---|---|---|
| Silhouettes top / side / front | 0.958 / 0.959 / 0.926 | 0.997 / 0.994 / 0.991 |
| Section planes at 0.90 | 3 of 27 | 63 of 64 (worst three passing: wing tip x 25.5 0.903, fuselage x 10 0.907, stern pocket z 32.4 0.911) |
| Per-piece fill (274 shells of 0.3 m+) | not run | 169 filled, 105 waived by kind |
| Triangles | 3 774 | 29 144 |

Three ways of reading a plane (`SECTION_PLANES` flags), because the reference is 420 shells and nearly all are open:
`outline` (rows filled between their outer edges: the blisters are sheets with no floor, a bell is a thin hollow shell),
`no_wings` (against the reference less its four wing skins, which are open at the root and make every row through them
'solid' across the pocket), `turned` (an x cut read up the hull, for the long low blister).

**Waivers.**
- Plane `collar z 32.7` (middle nozzle): 0.872, the whole table 0.895. Its window holds two stern thrusters (hollow 0.02 m
  tubes, 0.05 m fins) and the collar's own fins stand 0.08 m tall: all under the 0.3 m bar, at a 2 cm pixel.
- Per-piece fill, by kind (`piece_waiver` in the test): 62 thruster fins (0.05 m thick, built as three-cornered blades); 16
  thruster tubes and studs (hollow in the reference, solid in the build); 10 sheets of the blister frames (0.1 m slots, built
  solid); 4 rods ahead of the blisters and 2 tip pods (built, scored against an open sheet or the open wing); 4 throat rings
  (single sheets); 7 near misses at 0.87 to 0.90 (canopy bars, studs, posts, the belly's dome plate, the main collars).
  `tools/refview/piece_fill.py` assumes closed shells; the test reads each cut plain, without wings and by outline, and takes the best.
  The four rods and the frames are scored inside open sheets. A tip pod is not: it is 0.3 x 0.5 m and lies aslant with the wing, and
  its loft, read across at six points, rounds its upper and lower shoulders off by 0.05 m (0.78; the whole table 0.81).
- Not built, under 0.3 m: the 144 teeth in the bells' mouths (0.26 m, each a two-face sheet; counted in the table).
- The inboard collar's side cut (`nozzle x 3.29`) is read by outline (0.968). Read plain it scores 0.76, from two artefacts of
  the even-odd fill and no missing part: the cut passes through the top and bottom teeth, single sheets, so the reference
  reads as solid across the whole bore for the teeth's 0.25 m (0.81 without them); and the build's lowest collar fin stands in
  the cut plane, buried in its housing, which the fill reads as a hole. The surfaces themselves lie within 1 cm of the
  reference's along the cut; there is no back plate behind the bell.

**Detail checklist** (components of 0.3 m or more, by region; all built unless noted):
nose fin with side plates, two retro housings, ear bumps; canopy with two bars, three dark glass panes, buttresses; spine rails,
ten ribbed rods, ridge and blade; two blisters with their front frames (slots filled) and rods; five deck fins a side, each a
body, a rail and posts; the diamond hull, rim, stern lip, pocket and back wall; 28 radiator slats a side; stern column with two
tanks and three hooks; four thrusters a side with eight fins (tubes solid); mount plates; six bells with throat rings, 18 finned
housings (198 fins), 12 pipes; keel housing, rails and skids; belly dome; wings at full thickness with strakes and tip pods.
Scribed in the skin (the reference's grooves are 0.05 m, so they are painted lines 0.12 m wide in the machinery's dark, measured
into the table's `skin`): four six-sided belly hatches (2.4 m), two split panels (the I-marks, 3.2 x 4.7 m), the nose's panel
astride the centre (3.2 x 4.7 m), four nested frames under the keel, three dimples in each flank of the canopy.
37 of 37 component kinds built, 2 simplified (frame slots, thruster tubes); the teeth (0.26 m) waived.

**Kept from T58:** Q89's D2 paint (violet, dark machinery, gold lines, panels and crest, brass spine strip, red-orange lamps, Q83's
mottle) laid on the new UVs; Q93's reaction drive with plumes from the two main nozzles and retros under the nose; no weapons, no
docking ports; Q97's nose and wing-root thruster ports; the ShipSpec and catalogue entry; chunks `body`, `stern`, `wing_l`,
`wing_r` for `WingFold`.

**Changed with the true wing (approved by the maintainer, 2026-12-03).**
- The wing rises 6.6 m to its tip and its root falls 2 m to the trailing edge, so the fold's joint moved to the root's highest
  point (x 14.0, y 0.16; T58: x 13.0, y about -1.4): the only line a wing can turn 110 degrees about without passing through
  the hull. Folded, the wings stand 1.2 m taller: 4.2 m clear of Babylon 5's bay mouth centred and 2.1 m off by 2 m and 2
  degrees (Q99 recorded 5.7 and 3.6; the maintainer accepted the lower clearance on 2026-12-03), the tips 7 m apart over the
  spine (was 1.4 m). `test_ea_craft_bay_clearance.py` now asks 4.0 and 2.0 (was 5.5 and 3.5).
- Q89's lamps: nine a side, still 0.28 m across at 93 % of the chord, but the wing is now 0.7 to 1.3 m thick and hid a row on
  its upper face from ahead, abeam and below. Each lamp is now a low lens (0.1 m proud) on the upper face and another on the
  lower, so the row reads from every side without thickening the wing's outline.
- All six throats glow (the reference has six nozzles), and each has its plume; the thrust acts at the two main ones.
- The atlas texel is 4.97 cm, so `CentauriShuttleTests.TEXEL_MAX` in `test_centauri_minbari_craft.py` is 0.05 (as the Flyer's).

Sheets: `references/screenshots/M10-T97 civilian rebuild/centauri_shuttle/` (`compare_visual/compare_visual.png`,
`section_planes.png`, `piece_fill.png`, `before_after_look.png`, `folded_wings.png`).

```
.venv/bin/python3 -I tools/refview/centauri_shuttle_measure.py
```

## Shared-guide records

### Fidelity scores from the shared guide

| Ship | Part | Top IoU | Side IoU | Front IoU | Length | Width | Height | Date |
|---|---|---|---|---|---|---|---|---|
| `centauri_shuttle` | whole craft at 36 m (M10-T58 stage 1) | 0.957 | 0.959 | 0.925 | 1.000 | 1.000 | 0.997 | 2026-11-25 |

## The cabin

`cockpit_interior.obj`, drawn by `tools/procgen/parts/centauri_shuttle_cockpit.py` with the kit both Centauri civilians share
(`parts/centauri_cabin.py`: windows, shafts, key desks, dash, seats, the fan) and the Sentri's `st_cockpit_*` materials.
- **The view out** is the canopy's own window: its sloping plane, three panes and the bars between them. Each pane is framed from inside
  as a six-sided window. The hull itself is unchanged, but for faces nobody could see: the panes' and bars' backs are not drawn.
- **Inside:** the uniform three screens and lamp row on a wide dash, side consoles with rows of lit keys, violet lattices on the walls and
  overhead, teal seats, a fan-shaped ornament on the bulkhead.
- **Cockpit view:** the hull's pieces round the cabin carry `canopy` in their paints' names, so the game leaves them out while the pilot
  looks through it (`centauri_cabin.cleared`). The textured hull keeps its two surfaces.
