# `saturn_family` (T12)

**Fix round (2026-11-04).** The lead ship is traced member by member off the Saturn 4 model's sections rather than the
planned truss: the forward frame is an upper tube and an upper beam a side (the beam forking at z 37 into two bars falling
to the drum frame's middle), a centre beam forking into two bars rising to it, and a lower bar falling to the truss drum,
with a cross of thin plates ahead of the top drum and a box and an upright plate beside it; the aft frame is the forward
frame's mirror about the plane the reference reflects its frames in (z' = 92.1 - z), the truss drum's neck too, its
neck ends carried on to land in the first dome's bracket ring at z 61.3. The drum frame's posts are one 3.2 m plate at z 43.9 and
48.25 with one spoke band a side to the lower drums. The disc's section is elliptic (6.0 x sqrt(1 - (r/R)^2), at least
1.0 m), the corner wedges 2.8 m thick, the neck a box ending at z 32.6 with a 1.3 m keel block. The transport pod's
outline is the end band's (7.74 / 17.22 / 4.73 m at the inboard face, ridge and outboard face), the body 0.8 m in. The
tank sections' A-frames stand at the model's two stations (section z 25.7 and 74.2). Scores in "Fidelity" above. The
tables below are the T11 plan; where they differ, the code and this note are the build.

One module, `tools/procgen/assets/saturn_family.py`, registering the five ids and the bait ship's ([below](#the-bait-ship-saturn_4_bait)); each id is a variant record. The shared
parts go into a new `tools/procgen/parts/saturn.py`. Every part has one size on every variant (Q16); the variants differ
only in how many cargo sections they carry and of which kind.

| Part | How to build it | Size |
|---|---|---|
| `antenna` | a `lathe` dish and cone spike on a `box` boom | dish 7.2 m, spike 3.8 m |
| `command_disc` | `loft` along z through flattened elliptic sections: width from the plan outline (a circle of radius 14.13 m cut square 10.6 m behind its centre, then the 12.7 m neck to the truss), height from the lens profile (6.0 m at the centre, 1.6 m at the rim). The 12 radial fins on each face and the hub are `box`es and a `lathe`; the corner blocks are `box`es. | 28.3 m across |
| `truss_spine` | three longerons (thin `lathe` tubes or `sweep_rect` bars) in a 6.3 m triangle with V braces in bays of about 7 m; the length sets the bay count; a ring of radial brackets where it meets a dome | 28.5 m to the first cylinder; 63.7 m on the Saturn 3 |
| `drum_frame` | a triangular frame of `box`es round the truss holding three `lathe` drums, plus the drum on the truss | drums 3.2 and 4.0 m x 8.2 m |
| `hull_cylinder` | a horizontal `lathe` with 5.9 m domes and a straight barrel, paint bands as per-segment materials. `parts/hull.py`'s `cylinder_hull` paints bands the same way but stands on Y with conical shoulders, so this is a new part. Also every tank. | 17.53 m x 75.5 m |
| `engine_section` | a `lathe` collar, four `lathe` propellant tanks round a central one, U-shaped `sweep_rect` feed pipes, and `propulsion.nozzle` for the bell | 9.6 m collar, bell exit 6.3 m, 22.6 m long |
| `cargo_arm` | a `box` arm and a `sweep_rect` brace | 13.0 x 6.0 x 4.5 m |
| `pod_rail` | a `lathe` rod with `box` end blocks; the box hangs on it, and it stays on the ship when the box comes off (its own collision box, in the hull's or the bow's chunk) | 2.74 m x 41.4 m |
| `transport_pod` | `prism` of the kite outline (inboard end face 6.02 m, ridge 17.27 m at 31 % of the width, outboard end face 3.80 m) extruded along the pod's length and turned so the extrusion runs along z (along x for the Saturn 3). The end faces are recessed: an inset ring (`inset_convex_polygon`) with ladder ribs as `box`es inside. The 3.65 m end bands are a second, slightly larger prism. Trim (red stripe, hazard band) is material bands on the prism's faces, the same on every ship. | 31.06 x 17.27 x 43.03 m |
| `transport_section` | a hull cylinder, four arms, four rails and four pods at the section-local stations of the design references | 100 m |
| `tank_section` | three hull cylinders (the spine tank and two lower tanks at x ±16.51, 13.53 m below) with `sweep_rect` braces between them; the braces' saddles follow the tank's round, belong to the spine tank's chunk and stay on the ship when a lower tank comes off | 100 m |
| `junction` | the Saturn 8 transport's hexagonal `prism` module with struts to both domes; the Saturn 8 tanker's three hexagonal `prism` modules with recessed panels, `lathe` necks and joining plates | 13.3 x 10.6 m; 18.3 x 16.8 x 19.1 m each |
| Saturn 3 cross-beam and pod blocks | `box`, `tapered_box`, and `wing.vent_grille` for the grilles | beam 56.4 m wide; blocks 6.3 x 4.4 x 13.4 m |

| Variant | Cargo | Junction | Engine section | Length |
|---|---|---|---|---|
| `saturn_4_transport` | one transport section at z 49.3 to 149.3 | none | z 135.9 to 158.5 | 158.5 m |
| `saturn_4_tanker` | one tank section at z 49.3 to 149.3 | none | z 135.9 to 158.5 | 158.5 m |
| `saturn_8_transport` | transport sections at z 49.3 to 149.3 and 149.3 to 249.3 | z 137.2 to 161.7, one module | z 235.9 to 258.5 | 258.5 m |
| `saturn_8_tanker` | tank sections at z 49.3 to 149.3 and 149.3 to 249.3 | z 137.2 to 161.7, three modules | z 235.9 to 258.5 | 258.5 m |
| `saturn_3_freighter` | cross-beam, blocks and three pods crosswise (z 48.5 to 95.3), the truss through the stack | none | slim (0.583 scale, Q20), z 83.6 to 96.8, between the lower pods and under the top pod | 96.8 m |

The length rule (Q16) is lead ship plus cargo: 49.3 m of lead ship ahead of the first section, 100 m per section, and
the engine section's last 9.2 m behind the last section. The section's own stations, the Saturn 3's stack and every
variant's z table are in the design references. Per-variant trim is variant data: every tank gets the red
and off-white bands, every transport's and the Saturn 3's pods the standard box's paint.

**The standard cargo box.** The Saturn 3, 4 and 8 carry one box: the same mesh, painted once in its own frame at 5 cm a texel
(`BOX_TEXEL_M`, `core/standard_paint.py`) into the top rows of each hull's atlas, so every box draws the same texels wherever it
hangs; a port box is the starboard one turned half round, not mirrored. Each box is a break-up chunk of its own whose origin is
its middle, so any box fits any arm.

### The bait ship (`saturn_4_bait`)

EAS Jack-in-the-Box (M10-T330, Q645 to Q649) is a Saturn 4 transport whose four boxes hide guns. Lead ship, engine, cylinder, arms and
rails are the transport's, unchanged. Its own parts are in `tools/procgen/parts/saturn_bait.py`, its guns in
`tools/procgen/assets/saturn_bait_turrets.py`.

- **Turret pods.** `turret_pod` keeps the standard box's outline to the millimeter, so it hangs on the same arms and has the same collision,
  but is painted blue with white ends, and each of its two outer slopes has a bay (`BaySpec`: 12.2 x 9.0 m open, 6.2 m deep) with a white rim
  and two door leaves that slide under the skin. A port pod is the starboard one turned half round, as the boxes are.
- **Pod turrets.** `saturn_bait_pod_turret`, two a pod: Babylon 5's small twin turret at two fifths, a rig in the grid kit's format that
  `TurretRig` draws and poses from stowed to out. In every direction at least four of the eight can aim past the hull.
- **Spine.** `saturn_bait_interceptor`, the grid's interceptor scaled down, at `dorsal_aft`'s place.
- **Flanks.** The family's turret 1.3 times as big (barrels 5.85 m), painted as the Omega's.
- **In `hardpoints.json`** a turret with a model of its own has `rig` (the model's and the weapon's id) and `chunk` (what it is shot off with).
- **Tests.** `test_saturn_bait`: the pods against the box, nothing passing through anything from shut to open and over the whole arc, no flicker;
  and the family's contract on the built hull, with checks of its own for the turret table, the turret's size, the seat of each mount (a pod
  turret stands over its bay) and the mirror image (the port pods' bays do not mirror).

What the game does with it: [turrets](../../architecture/combat/turrets-and-target-menu.md), "Guns that hide in cargo pods".

### Saturns: the rebuild, stage 1: the lead ship and the engine (M10-T97, Q129)

The Saturns follow the capital-ship recipe (`docs/howto-capital-ship.md`) in the cruiser class (Q129: Q38's 60 000 triangles, one
4 096 px atlas, the low texture set a mip level down). Q16 stands: one lead ship and one engine for every Saturn. The rebuild runs
in four stages: the lead ship and the engine (this one), the transport section, the tanks and junctions, the Saturn 3's pods. The
cargo is untouched here.

**Measured, then built.** `tools/refview/saturn_measure.py` reads `references/EA_Saturn_4_transport.stl` (mapping `-x, +z, +y`,
158.48 m) into `tools/procgen/parts/saturn_lead_data.json` with the crew shuttle's readers: numbers only, no triangle copied. The
table keeps the STL's licence (CC BY-NC-SA 4.0, Q118; `"_licence"` key; `docs/third-party.md`, "Reference-derived data"). The reference's lead ship and engine stand off its centre line (0.24 m and
0.15 m to port), so each is measured about its own mirror plane, found from its mirrored pairs. The lead ship is 82 shells (215
slabs), the engine 10 (167 slabs, measured from the collar's front). A pair's starboard shell is moved half way to its twin's mirror
image (the reference's pairs differ by a few centimetres); zero-thickness sheets (the crossed plates ahead of the top drum) are built
0.12 m thick; the first dome's bracket ring and blocks are left to the cargo stage. `tools/procgen/parts/saturn_lead.py` builds the
stacks into the pipeline's `Piece`s by the names `part_of` gives (antenna, disc, fins, corner wedges, neck, both frames, cross plates,
side boxes, the three drums with their truss and posts; the engine body, core tank, side tanks, pipes, manifold and struts). The
old build's retro nozzles on the disc rim (not on the STL) are gone: the lower drums are the reverse thrusters (below). The Saturn 3 drops the aft frame and side boxes (its truss runs on there) and scales the
engine to 0.583 (Q20).

**Paint, seams, charts.** The disc's rim carries the window band, its top the red ring and the hub, split on the starboard half and
mirrored, so both halves match. The engine's seam layout (`layouts.saturn_engine`) moved to the measured collar (its first 2.2 m,
piece `engine_body`). Flat shells share six box-projected charts per piece and paint; round shells are unwrapped (`round_charts`).

**Numbers.** Triangles: S4 transport 23 830 (was 45 586), S8 transport 33 626 (55 382), S4 tanker 22 326 (44 082), S8 tanker 31 134
(52 890), S3 19 720 (41 902), after a reduction pass (lead ship 14 724 -> 7 468, Saturn 4/8 engine 8 516 -> 5 166) and the round dish
(below, +1 820): shells thinned at
5 cm (was 3), each flat side's faces of one paint merged (`merged`), edges under 1.5 cm closed (`welded`; not the antenna, whose spike
is a needle by design); no section plane or silhouette lost. Faces hidden inside other parts stay: the section scorer fills through an
open shell, so dropping them cost planes. **The dish** (the maintainer, 2026-12-04: the old one looked better): its measured
half-loops (7 corners, a 12-gon seen face-on) are redrawn as half circles of their radii, 40 sides as the old lathe had
(`round_loops`; the spike keeps its measured loops, whose tip a round loop would split into slivers), shaded smooth with a 35 degree
crease (`smooth_normals`, through `Mesh.vertex_normal`), and painted as the old one: the bowl light `hull`, the lip, rim, back and
spike `hull_dark` (the measured build had the bowl dark and the back light). The antenna is sampled at a quarter of the spacing, as
the old spike was, so the thin spike's tip keeps its samples.
Sheet: `look sheets/saturn_dish_fix.png`. Texel on the 4 096 atlas: 4.6 to 8.7 cm (the S8 transport's the largest), so
`TEXEL_MAX_M` is 0.1. Texture memory 53.3 MB high, 13.3 MB low (the low maps 2 048 px; before this the low set was 4 096 px, 53 MB
against the row's 16). Each hull keeps its ShipSpec mass: the disc and the engine body take what the replaced parts weighed. The
centre of mass moves (0.81 m aft and 0.26 m down on the S4 transport, 1.23 m on the S8 tanker, 0.85 m on the S3), and every
hardpoint moves with it in the body frame; in the authored frame only the four collar RCS moved, 0.33 m (`ENGINE_RCS_Z` 3.0 -> 1.06).
One connected hull on all five; no flicker on the lead ship or the engine.

**Reverse thrusters (Q131).** The two lower drums' black front caps are the reverse thrusters, on all five Saturns, player and AI:
the pods' retro nozzles stand at their exits, (±9.26, -10.55, 41.9), a bell of radius 1.2 m on a dark floor sunk in the 1.6 m rim, exhaust forward
(`parts/saturn.py`, `RETRO_EXIT`, `BRAKE`). Reverse thrust is 40 % of forward (`pod_retro_thrust` = 0.4 x `pod_main_thrust` in
`assets/ships/saturn_*.tres`: 8.4 MN a side, the Saturn 3 6.09 MN; was a third), held by `test_ship_catalog.gd`. The lower drums'
front RCS ports went (the caps are the thrusters now), so the lead ship has 5 RCS ports, 9 in all. The caps stand 10.55 m below the
thrust line, so reversing pitches the ship: both together 1.77e8 N m on a Saturn 4 or 8 against its 6.9e8 of RCS pitch (26 %), 1.29e8
against 3.28e8 on the Saturn 3 (39 %). With the assist on, the pitch thrusters (RCS, fed the pods' torque forward) hold the nose:
0.000 deg after a 10 s reverse, the lower drums' aft ports and the collar's top port glowing at 26 % (39 % on the Saturn 3). With it
off, the bumpers pitch the nose down: 25.6 deg in 10 s on the Saturn 4 transport, 63.9 on the Saturn 3
(`tests/integration/test_saturn_reverse_pitch.gd`).

**Scores** (lead and engine planes at 0.90; "shared" scores every hull's lead ship and engine against the S4 STL's, placed and
scaled, Q16):

| Hull | Before | After, shared |
|---|---|---|
| S4 transport | 2 of 27 | 24 of 27 |
| S8 transport | 2 of 27 | 24 of 27 |
| S4 tanker | 3 of 27 | 25 of 27 |
| S8 tanker | 3 of 27 | 25 of 27 |
| S3 freighter | 0 of 23 | 21 of 23 |

S4 transport silhouettes 0.958 / 0.966 / 0.930 -> 0.969 / 0.989 / 0.935, unloaded 0.952 / 0.954 / 0.850 -> 0.988 / 0.987 / 0.862.

**Waivers.**
- Forward frame x0, 0.814: the plane runs inside the 0.12 m crossed plates (x 0.3 reads 0.963).
- Aft frame x0, 0.894: the old dome's brackets (the cargo stage).
- S4 transport engine z+9, 0.779: the STL's cargo end frame in the cut (the transport stage).
- S3 engine z+1.7: the pod stage.
- The S8 and S3 against their own STLs: not comparable under Q16 (their lead ships and engines differ in scale, offset and layout).
- The tankers against the fuel tanker STL: forward frame y5 0.839 and aft frame x0.3 0.827 (0.924 and 0.918 against the S4 STL).

**For the cargo stage.** The aft frame's end block (z 61.2 to 63.1) pokes through the old dome brackets.

**For a later stage, all five Saturns.** The world-detail tile (Q129; recipe section 3: look sheet and the maintainer's OK first).
The flared collar's texture smears: `round_charts` takes the mean radius and v from z alone; it should use the real radius and the
arc length along the profile.

Sheets: `references/screenshots/M10-T97 civilian rebuild/saturn lead ship/` (close-ups STL / before / after, the failing planes,
the GPU shots loaded and unloaded; the review's in `review/`).

## M5-T27 baseline mesh and texture budget (historical)

These are the pre-rebuild counts and caps. M10-T97 supersedes them: the current hull counts are 23,902 / 22,518 / 33,687 /
31,435 / 20,272 triangles for the Saturn 4 transport, Saturn 4 tanker, Saturn 8 transport, Saturn 8 tanker and Saturn 3
respectively. The cruiser cap is 60,000 triangles, and `TEXEL_MAX_M` is 0.1 m.

| Hull | Length | Triangles | Texel | Atlas fill | Turret triangles |
|---|---:|---:|---:|---:|---:|
| `saturn_4_transport` | 158.5 m | 45 202 | 14.1 cm | 0.59 | 1 012 |
| `saturn_4_tanker` | 158.5 m | 43 698 | 9.6 cm | 0.67 | 1 012 |
| `saturn_8_transport` | 258.5 m | 54 998 | 19.2 cm | 0.60 | 1 012 |
| `saturn_8_tanker` | 258.5 m | 52 506 | 13.1 cm | 0.70 | 1 012 |
| `saturn_3_freighter` | 96.8 m | 41 518 | 11.3 cm | 0.64 | 1 012 |

Historical per-hull test caps: 70,000 triangles; 20 cm maximum texel.

## Shared-guide records

### Saturn family hardpoints

The lead ship gives every variant the same reverse thrusters, cockpit, RCS and two turrets:

| Hardpoint | Position (authored frame) |
|---|---|
| Retros (`l`, `r`) | the reverse thrusters: the bells in the two lower drums' front ends (Q131, M10-T97), (±9.26, -10.55, 41.9), exhaust (0, 0, -1), radius 1.2 |
| Mains (`l`, `r`) | the bell's exit split in two, (±0.95, 0, length), exhaust (0, 0, 1), radius 2.2; on the Saturn 3's slim engine (Q20, 0.583 scale) (±0.55, 0, length), radius 1.28. One plume leaves the whole bell (`mouths[]`) |
| `cockpit_camera` | in the disc's front rim, behind the port front window, (-1.35, -0.06, 6.95) |
| `cabin` | the same point, `cabin_range_m` 0.05 L |
| RCS | the aft ends of the two lower drums, (±9.27, -10.55, 50.1), and of the top drum, (0, +5.55, 50.1), exhausting +z (the lower drums' fronts are the reverse thrusters, Q131; the top drum's is behind the crossed plates; 9 ports); the disc's flanks (±14.13, 0, 19.06) exhausting ±x; four on the engine collar 1.06 m behind its front (M10-T97), (±4.78, 0, z) and (0, ±4.78, z), exhausting outward |
| Turrets | `flank_l` (-14.43, 0, 19.1), up (-1, 0, 0), and `flank_r` (14.43, 0, 19.1), up (1, 0, 0), on slim posts (0.8 m radius) sunk into the disc rim (Q32, which replaced Q19's `dorsal_fwd` on the hub) |

Per variant:

| Variant | Length L | Mains at z | More turrets | Port / starboard | Top, top lamp | Chunks |
|---|---|---|---|---|---|---|
| `saturn_4_transport` | 158.5 | 158.48 | `dorsal_aft` (0, +9.3, 124.4) | the first pods' outboard tips (±53.4, -7.29, 74.3) | (0, +8.9, 75.0), lamp (0, +16.6, 99.4), range 48 m | `bow`, `hull` (with the arms and rails), `engine`, `pod_1l`, `pod_1r`, `pod_2l`, `pod_2r` |
| `saturn_4_tanker` | 158.5 | 158.48 | `dorsal_aft` (0, +9.3, 124.4) | the lower tanks' flanks (±25.6, -13.53, 99.4) | (0, +8.9, 75.0), lamp (0, +16.6, 99.4), range 48 m | `bow`, `spine`, `engine`, `tank_l`, `tank_r` |
| `saturn_8_transport` | 258.5 | 258.48 | `dorsal_mid` (0, +7.2, 149.4) | (±53.4, -7.29, 74.3) | (0, +8.9, 75.0), lamp (0, +21.5, 149.4), range 78 m | `bow`, `hull_1`, `junction`, `hull_2`, `engine`, `pod_1l`, `pod_1r` to `pod_4l`, `pod_4r` (the arms and rails with their `hull`) |
| `saturn_8_tanker` | 258.5 | 258.48 | `dorsal_mid` (0, +9.0, 149.4) | (±25.6, -13.53, 99.4) | (0, +8.9, 75.0), lamp (0, +21.5, 149.4), range 78 m | `bow`, `spine_1`, `junction`, `spine_2`, `engine`, `tanks_1l`, `tanks_1r`, `tanks_2l`, `tanks_2r` |
| `saturn_3_freighter` | 96.8 | 96.80 | none (Q19, Q20) | the lower pods' outboard ends (±46.8, -5.46, 79.7) | the top pod's ridge (0, +21.03, 74.08), lamp (0, +27.8, 79.7), range 36 m | `bow` (with the cross-beam, blocks and rails), `pod_top`, `pod_l`, `pod_r`, `engine` (with the truss behind the drum frame) |

Collision, per part (the main shapes; `hardpoints.json` has every primitive): the disc a box 28.26 x 7.6 x 27.63 m with the antenna inside it; each
frame (forward and aft) a box 9.56 x 11.3 x 12.0 m round its members and a box round each side box and plate; the drum
frame a box 21.7 x 19.3 x 8.2 m; each hull cylinder or tank a capsule of radius 8.77 m (it covers the 17.53 x 17.27 m polygon) and
height 81.21 m along z (with its domes); each pod a box 31.06 x 17.22 x 43.03 m (turned for the Saturn 3) and its rail with the end blocks a box of its own, 4.47 x 5.75 x 44.83 m; each arm
a box 13.0 x 4.5 x 6.0 m; the engine section a capsule of radius 4.8 m and height 22.6 m; the Saturn 8 transport's
junction a box 15.36 x 13.3 x 24.52 m; the Saturn 8 tanker's three junction modules boxes of 18.3 x 16.8 x 19.1 m.

The Saturns' thrust line is the spine axis, so their centre of mass is trimmed onto it although the cargo hangs below.

### The Saturns' bridge

`cockpit_interior.obj`, the same on all five hulls: the bridge the Earth civilians of 60 m and more share (`tools/procgen/parts/ea_bridge.py`), with this
hull's windows in `parts/saturn_bridge.py`.
- **Where:** in the command disc's rim, behind the port one of its two front windows; both panes look out through that one window, the second to
  port. The grid screen is in the upper starboard corner.
- **From outside nothing changes.** The two windows and the disc's inner faces in the cabin's space wear the paints they had under `eac_canopy_*`
  names, which the cockpit view leaves out.
- `tools/procgen/tests/test_ea_cockpits.py` holds the bridge against all five hulls.

### Fidelity compare command

```
.venv/bin/python3 -I tools/refview/compare.py references/EA_Saturn_4_transport.stl saturn_4_transport --length 158.48 \
    --right=-x --up=+z --aft=+y --model-offset 0,-3.643,0
```

### Fidelity model mapping and part checks

The Saturn models are scaled to the family scale of Q16, so their `--length` is the model's length there: 158.48 m for the
Saturn 4 transport, 266.2 m for `EA_Saturn_8_transport.stl`, 255.1 m for `EA_Saturn_Fuel_tanker.stl` and 91.13 m for
`EA_Saturn_3_Freighter.stl` (no engine section).

**Part by part (Q16, Q20).** The Saturns are modular, so only the whole Saturn 4 transport is scored as a whole. Every
other part is scored against the part of the model it was built from, cropped on both sides and aligned on its own:

| Asset part | Model it is scored against |
|---|---|
| the lead ship of every Saturn | the Saturn 4 model's lead ship |
| a transport section (Saturn 4, 8 transport) | the Saturn 4 model's transport section |
| a tank section (Saturn 4 and 8 tanker) | the tanker model's tank section |
| the Saturn 3's pod group | the Saturn 3 model's pods, scaled up to the shared pod size (`--model-scale`, Q20) |

`--model-zrange Z0 Z1` keeps one z range of the model and `--asset-zrange Z0 Z1` one of the asset (meshes are cut exactly
at the planes; a plane inside a ship moves a tenth of a millimetre inward so a face lying in
it goes with its neighbour: cut in a gap). Each cropped side then starts at z = 0, and the asset part is moved in x and y
so that its box centre meets the model part's (`part_align_m` in the JSON), so a part placed differently by design, like
the Saturn 3's raised stack, is scored on its shape; the usual 2 % fine shift follows. `--model-offset` is for whole
ships. `--model-scale SX,SY,SZ` scales the cropped model about its own box centre in x and y and its start in z. `--part
NAME` writes the result to `compare/<name>/`. Take the model's ranges from the part tables of
`docs/design-references.md` and the asset's from its own:

```
.venv/bin/python3 -I tools/refview/compare.py references/EA_Saturn_4_transport.stl saturn_8_transport --length 158.48 \
    --right=-x --up=+z --aft=+y --part transport_2 --model-zrange 61.65 149.3 --asset-zrange 161.65 249.3
.venv/bin/python3 -I tools/refview/compare.py references/EA_Saturn_Fuel_tanker.stl saturn_8_tanker --length 255.1 \
    --right=-x --up=+z --aft=+y --part tanks_1 --model-zrange 49.3 146.2 --asset-zrange 49.3 149.3
.venv/bin/python3 -I tools/refview/compare.py references/EA_Saturn_Fuel_tanker.stl saturn_4_tanker --length 255.1 \
    --right=-x --up=+z --aft=+y --part tanks --model-zrange 49.3 136.0 --asset-zrange 49.3 136.0
.venv/bin/python3 -I tools/refview/compare.py references/EA_Saturn_3_Freighter.stl saturn_3_freighter --length 91.13 \
    --right=-x --up=+z --aft=+y --part pod_group --model-zrange 41.5 91.13 --asset-zrange 41.5 96.8 \
    --model-scale 1.2436,1.093,1
```

### Saturn model offsets for fidelity checks

**Saturn model offsets (T12).** The spine axis's height above each model's box centre, read off the model's cylinder or
tank (the Saturn 3: its disc's rim): `--model-offset 0,-3.643,0` for `EA_Saturn_4_transport.stl` (length 158.48),
`0,-2.804,0` for `EA_Saturn_8_transport.stl` (266.2), `0,-6.835,0` for `EA_Saturn_Fuel_tanker.stl` (255.1) and `0,-1.293,0`
for `EA_Saturn_3_Freighter.stl` (91.13). The Saturn 3's pod group is scored against the model's scaled to the shared pod
(`--model-scale 1.2436,1.093,1`, an option T12 added: 43.03/34.6 across, 17.27/15.8 tall, Q20).

### Fidelity scores from the shared guide

| Ship | Part | Top IoU | Side IoU | Front IoU | Length | Width | Height | Date |
|---|---|---|---|---|---|---|---|---|
| `saturn_4_transport` | whole ship (`--model-offset 0,-3.643,0`; Q32) | 0.958 | 0.966 | 0.930 | 1.000 | 1.000 | 1.026 | 2026-11-07 |
| `saturn_4_transport` | lead ship (Saturn 4 model z 0-49.3, asset 0-49.3; Q32's flank posts, re-scored on every variant) | 0.959 | 0.919 | 0.913 | 1.000 | 1.021 | 0.985 | 2026-11-07 |
| `saturn_4_transport` | transport section (model 49.3-149.3, asset 49.3-149.3) | 0.955 | 0.984 | 0.917 | 1.000 | 1.000 | 1.026 | 2026-11-07 |
| `saturn_4_tanker` | lead ship (Saturn 4 model z 0-49.3, asset 0-49.3; Q32's flank posts, re-scored on every variant) | 0.959 | 0.919 | 0.913 | 1.000 | 1.021 | 0.985 | 2026-11-07 |
| `saturn_4_tanker` | tank group (tanker model 49.3-136.0, asset 49.3-136.0: the tanks on both sides, the model's junction and the asset's engine left out) | 0.987 | 0.976 | 0.938 | 1.000 | 1.000 | 1.026 | 2026-11-07 |
| `saturn_8_transport` | lead ship (Saturn 4 model z 0-49.3, asset 0-49.3; Q32's flank posts, re-scored on every variant) | 0.959 | 0.919 | 0.913 | 1.000 | 1.021 | 0.985 | 2026-11-07 |
| `saturn_8_transport` | transport section 1 (Saturn 4 model 49.3-137.1, asset 49.3-137.1: the aft frame to the cylinder's end on both sides) | 0.955 | 0.990 | 0.923 | 1.000 | 1.000 | 1.005 | 2026-11-07 |
| `saturn_8_transport` | transport section 2 and engine (Saturn 4 model 61.65-149.3, asset 161.65-249.3: the cylinder's front to the engine on both sides) | 0.967 | 0.991 | 0.923 | 1.000 | 1.000 | 1.005 | 2026-11-07 |
| `saturn_8_tanker` | lead ship (Saturn 4 model z 0-49.3, asset 0-49.3; Q32's flank posts, re-scored on every variant) | 0.959 | 0.919 | 0.913 | 1.000 | 1.021 | 0.985 | 2026-11-07 |
| `saturn_8_tanker` | tank section 1 (tanker model 49.3-146.2, asset 49.3-149.3; the model's sections are 96.96 m apart, Q16's 100 m) | 0.947 | 0.935 | 0.917 | 1.032 | 0.993 | 1.012 | 2026-11-07 |
| `saturn_8_tanker` | tank section 2 and engine (tanker model 146.2-255.1, asset 149.3-258.5) | 0.980 | 0.971 | 0.916 | 1.003 | 0.993 | 1.012 | 2026-11-07 |
| `saturn_3_freighter` | lead ship (Saturn 4 model z 0-41.5, asset 0-41.5; Q32) | 0.962 | 0.905 | 0.941 | 1.000 | 1.021 | 0.990 | 2026-11-07 |
| `saturn_3_freighter` | pod group (Saturn 3 model 41.5-91.1 scaled 1.244, 1.093, 1; asset 41.5-96.8): expected exemption (Q23) | 0.768 | 0.644 | 0.927 | 1.114 | 0.989 | 1.022 | 2026-11-07 |

### Turret positions

| Hull | Turrets |
|---|---|
| Saturn 4 transport (3) | `flank_l` (-14.43, 0, 19.1), `flank_r` (14.43, 0, 19.1), `dorsal_aft` (0, +9.3, 124.4) |
| Bait ship (11) | the transport's three, and `pod_1` and `pod_2`, `r` and `l`, `_top` and `_low`: (±42.5, -2.6 top or -11.9 low, 65.4 and 83.2, 115.4 and 133.2) |
| Saturn 4 tanker (3) | `flank_l` (-14.43, 0, 19.1), `flank_r` (14.43, 0, 19.1), `dorsal_aft` (0, +9.3, 124.4) |
| Saturn 8 transport (3) | `flank_l` (-14.43, 0, 19.1), `flank_r` (14.43, 0, 19.1), `dorsal_mid` (0, +7.2, 149.4) |
| Saturn 8 tanker (3) | `flank_l` (-14.43, 0, 19.1), `flank_r` (14.43, 0, 19.1), `dorsal_mid` (0, +9.0, 149.4) |
| Saturn 3 (2) | `flank_l` (-14.43, 0, 19.1), `flank_r` (14.43, 0, 19.1) |

### Surface layout (M5-T40)

- **Read.** Cargo pods: each face is a frame round long slats that run the pod's length (eight or nine to a face), with
  three or four ribbed posts at each end and a break at the middle; the plating is dark grey in plates of clearly
  different value. Hull cylinders and tanks: rings at the edges of every paint band, plate courses round the barrel between
  them, a few long strakes, petals on the domes. Command disc: concentric rings and radial joints outside the fins.
  Collar: close ribs. Seams are sparse for the size (a plate is 5 m or more); the truss, arms, antenna and bell are plain.
- **Layout.** Cylinder and tank: A rings at the four band edges; B three courses a band, six strakes, dome petals and one
  ring a dome, a hatch on each band's back and flank; C every course cut into plates of mixed length with tone, grime and
  a few small hatches. Pod: A the frame lines and the middle break; B slats every 2.46 m inside the frame, the belt on the
  flanks, two ribs at each end; C the slats as planks of mixed length, each its own grey. Disc: A rings at 7.3 m and 11 m;
  B rings at 9.15 m and 12.85 m and radial joints every 30 degrees; C the sectors toned. Collar: one ring, then four ribs
  and eight strakes. Junction modules, the Saturn 3's pod blocks and the drums: plating only (plain in the low set).

### Open question carried from the shared guide

- The Saturn 3's engine section and its raised, wider pod stack are not in its reference; Q16's shared lead ship needs
  them.
