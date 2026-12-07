# `brakiri_bokmai` and the `brakiri` style (T22)

`tools/procgen/assets/brakiri_bokmai.py`, `tools/procgen/styles/brakiri.py`, parts in `tools/procgen/parts/brakiri.py`,
built through the shared civilian pipeline `tools/procgen/core/civilian.py` (pieces, mirroring, sampling with burial,
paint, chunk sources, the GDGS flip, level and model writers; the four older generators keep their own copies for now).

The M10-T97 measured-shell rebuild is documented in the [Bokmai rebuild page](brakiri-bokmai.md).

**As built (2026-11-03).** 79.95 x 31.60 x 30.88 m. The maintainer confirmed the turret seats, the colours and the bolt
colour on the review sheet (Q19, Q22; `reports/refs/brakiri_bokmai/sheet/`).

| Part | As built |
|---|---|
| Bow | a `section_loft` stacked up y through 24 horizontal sections of the blade (front and rear z, half-widths at 2 to 98 % of the way aft), measured off the STL; the rear is concave in side view; from y 9.9 up it runs on into the spine |
| Flank insets | a `hull_dark` stepped panel on each flank's skin in the inset's measured outline (two strips 1.2 m tall, the upper one further forward); the inset's 0.3 m recess is not cut (under a spacing). The turret's seat is the middle of the full-height step, (±2.04, 8.45, 6.58) |
| Windows | a dark strip at y 10.9 from z 3.5 to 10.5 on each flank with six small windows (0.36 x 0.5 m) |
| Spine | a `section_loft` along z through 11 measured sections (bottom, top and half-widths at nine heights) from inside the crown (z 12) to the fork (z 48) |
| Keel web | the fillet from the keel into each arm's root (lofted out along x through seven sections, z 9 to 15.6), as the keel flares into the arms |
| Lower arms | a rounded section (2.0 x 1.3 m; 2.6 x 1.4 at the root) swept along the measured centre line from inside the keel out to x 12.6 by z 22 and straight aft, rising from y -1.45 to +2.3, into the joint |
| Fork struts, posts | swept rounded sections (2.4 x 2.5 m at the fork to 1.9 x 2.0 at the post); posts 1.6 x 2.5 m at x 12.9, y 3.4 to 11.2 |
| Joints, necks, nacelles | one loft per side through 22 stations (centre, width, height, roundness): the joint, the 2.0 x 4.0 m neck with its yellow band (z 63.5 to 65.5), the nacelle (4.6 x 6.6 m) and its tail closing to the cup's rim at z 78.9; the cup's dark inner wall runs back to its floor at z 76 |
| Engine domes | an ellipsoid 1.70 x 2.83 x 3.89 m in each cup, its aft end at z 80 |
| Fins | `section_loft`s of chamfered plates stacked along y every 0.5 m (measured leading and trailing edges and thickness); yellow top (bottom) 1.5 m and the upper fins' insets |
| Spindle | a `lathe` rod 1.93 m across on (0, 1.70), z 12.5 to 58, with its coupling drum |

| Level | Spacing | Hull | Pod (each) |
|---|---|---|---|
| LOD0 | 0.30 m | 41 924 (`bow` 16 506, each arm 3 999, each engine 8 710; budget 32 000 to 49 000) | 11 644 (9 000 to 14 000) |
| LOD1 (the chunks) | 0.60 m | 10 498 (25.0 %) | 2 906 |
| LOD2 | 1.20 m | 2 622 (6.3 %) | 726 |
| LOD3 | 2.40 m | 644 (1.5 %) | 180 |

Hull and three pods at LOD0: 76 856, over the planned 75 000 by 2.5 % (the new totals are below the plan table). Every piece is sampled at the hull's spacing
(the arms, struts and fins too: the splat check shows the loss, 0.972 side coverage); the inset, windows and domes finer.

The pod files (`brakiri_bokmai_pod.ply`, `_lod1` to `_lod3`, a `.light` each, one `brakiri_bokmai_pod.obj`) keep the
pod's own frame, origin at the mount, +y up, -z forward; GDGS centres an imported PLY on its mean, so each of
`pod.lods[]` carries its `offset`, where that level's mean sits in the pod's frame (LOD0 (0, 0.47, 0); LOD3 (0, 0.68,
-0.14)). Each entry also has its file, lighting record, splats and spacing; `pod` has `mass_kg` 120 000, `size_m` and one
collision box, `body` (18.29 x 12.42 x 14.09 m about (0, 0.16, 0), with the side plates, sleeve and top blocks).

The plan this was built from, from the survey of 2026-11-03 ("Brakiri Bokmai transport" in
`docs/design-references.md`). The maintainer confirmed the bow, the pale green pods and the turrets in the bow's flank insets (Q22), then the
turret seats and the rest of the scheme on the review sheet (as built above). Authored frame as in the design references: y from the model's box centre, z from the prow, so the
fidelity check needs no model offset. The generator writes the hull without its pods and one pod model,
`brakiri_bokmai_pod.*`, LOD0 to LOD3 at the hull's spacings so it switches with the hull (D59).

| Part | How to build it | Size |
|---|---|---|
| `bow` | `section_loft` (`parts/starfury.py`) along z through the blade's measured sections: wide top, waist, flared keel. The prow's rounded edge and the crown's rise come from the side profile. The two stepped flank insets are the turret mounts (Q22): recess them and seat a turret in each. | z 0 to 14, 13.5 m tall, at most 5.7 m across |
| `spine` | `section_loft` of rounded rectangles (`superellipse_ring`) from the crown to the fork | 5.24 x 3.5 m at z 15 to 30, 8.2 m wide at the fork (z 47.6) |
| `fork_strut`, `post` | `section_loft` along the strut's centre line from the fork to the post's top, then down the post | struts 2.6 x 2.0 m, posts 1.6 x 2.5 m |
| `lower_arm` | `section_loft` along the measured centre line: out from the keel, then straight aft, rising from y -1.45 to +1.9 | about 2.0 x 1.3 m, z 10 to 60 |
| `neck`, `nacelle` | `loft` of upright ovals (`superellipse_ring`) along the nacelle axis (±13.16, 2.09): the neck's 2.0 x 4.0 m oval swelling to the nacelle's 4.6 x 6 m body. The open cup at the aft end is an inner wall in `nozzle`. | z 62 to 79.5 |
| `engine_dome` | `ellipsoid_cap` (or a short `lathe`) in the cup | 1.70 x 2.83 x 3.89 m, aft end at z 80.0 |
| `fin` | `section_loft` along y through thin sections (leading edge z, trailing edge z, thickness) from the fin rows of the design references. The upper fins' insets are `stripe` faces; every fin's top 1.5 m is `stripe`. | upper to y 15.45, lower to -15.43 |
| `spindle` | `lathe` rod and coupling drum, `hull_dark` | rod 1.93 m x 45.5 m; drum 2.43 x 1.87 m |
| `cargo_pod` (the pod model) | `loft` of `superellipse_ring` sections (17.81 x 11.74 m, corners about 3.5 m, the crowned top) with domed ends from the end stations. The sleeve is a `lathe` tube, the straps `sweep_rect` hoops, the top and side plates `box`es, the saddles `ellipsoid_cap`s, the corner rails `lathe` rods. | 17.81 x 11.74 x 13.39 m |

The pod model's origin is its mount point, the pod's centre on the spindle axis, with +y up and -z forward. In the
model the corner rails run unbroken from the front pod's middle to the aft pod's, with couplers over the gaps, and touch
only the pods. The pod model carries its own rails, from its saddles to its end faces, and leaves the couplers out, so
an empty mount shows no floating rail. The rods are 0.38 m across and lie inside the pods' outlines from above and from
the side, so the silhouettes barely see the difference.

The spindle runs through every pod's sleeve. D59's test that the hull alone has no splats inside the pod volumes
therefore leaves out the bore, a cylinder of radius 1.48 m (the sleeve's) round the spindle's axis; with no pods the
bare spindle is what an empty mount looks like.

**Budget.** The surfaces come from the reference's shells table: the frame 3 112 m², the spindle and drum 298, the domes
52, the fin insets 102 and the bow insets 15; a pod's body 896 m², its straps 68, plates 26, and rails, saddles and
couplers about 60 (the sleeve's 145 m² lies mostly inside the pod). Scaling the 60 m hulls' switch distances, the
Bokmai is LOD0 inside about 280 m, LOD1 to 930 m and LOD2 to 3.5 km.

| Asset | Surface | LOD0 target (range) | Start spacing | LOD1 | LOD2 | LOD3 |
|---|---|---|---|---|---|---|
| `brakiri_bokmai` (hull) | about 3 600 m² | 40 500 (32 000 to 49 000) | 0.30 m | 10 100 | 2 500 | 630 |
| `brakiri_bokmai_pod` (each) | about 1 000 m² | 11 500 (9 000 to 14 000) | 0.30 m | 2 900 | 720 | 180 |
| Hull and three pods | about 6 600 m² | 75 000 | | 18 800 | 4 660 | 1 170 |

All nine hulls at LOD0, the Bokmai with its three pods: the eight planned in "Splat budgets" make 810 000 and the
Bokmai as built 76 856, 886 856 in all. With the hero (975 058), the sky (16 000) and five buoys (38 000) that is
1 915 914, 95.8 % of `settings.splat_budget` (2 000 000) (the plan said 75 000 and 95.7 %). All nine at LOD1 make 221 300, at LOD2 55 360, at LOD3 13 870. The
Bokmai keeps about 80 000 splats resident (LOD0 to LOD3, its chunks and the pod's levels), about 19 MB at M3-T24's
240 bytes a splat. The generated surfaces will come out 10 to 30 % smaller than the reference's, as on the other
hulls, so tune the spacing into the ranges.

**Hardpoints (T22 build, historical; superseded by the T97/T108 map on the rebuild page).** In the body frame after the centroid shift, like every hardpoint.

| Hardpoint | Position (authored frame) |
|---|---|
| Mains (`l`, `r`) | on the nacelle axis just behind the engine dome, (±13.16, 2.09, 80.06) as built (the plan's cup rim at z 79.3 was inside the dome, where the depth proxy hides the plume), exhaust (0, 0, 1), radius 1.0 |
| Retros (`l`, `r`) | the nacelles' front shoulders beside the necks, on the skin at (±14.5, 2.09, 67.1) as built (the plan's (±14.8, 2.09, 68.5) was 0.7 m inside), exhaust (0, 0, -1), radius 0.6 |
| RCS | the four fin tips (up or down: (±12.92, 15.45, 71.95) and (±12.92, -15.43, 73.33)), the prow (0, 9.2, 0.06) forward, the bow's flanks on the skin at (±1.67, 4.0, 7.0) and the nacelles' outboard flanks at (±15.8, 2.09, 74.0) sideways (as built; 9 ports) |
| `cockpit_camera` | in the bow behind the window insets, (0, +8.5, 6.5) |
| `cabin` | the same point, `cabin_range_m` 4 (0.05 L) |
| Port / starboard lights | just outside the arms' outer faces at mid-length, (±14.12, -0.15, 40.0) (as built) |
| `top`, `top_lamp` | just above the spine's crown, (0, +13.45, 15.0); lamp (0, +18.97, 40.0), 6.2 m over the spine there, range 24 m (as built) |
| Turrets (Q22) | `flank_l` and `flank_r` in the stepped insets high on each flank of the bow, at (±2.04, +8.45, 6.58), the middle of the inset's full-height step (as built, confirmed on the review sheet); up (±1, 0, 0), outboard; `arc_deg` 200, `barrel_m` 3.0. Bolts bright green #7CFF4F (`styles/brakiri.py` `BOLT_SRGB`) |
| `cargo_pods[]` | `pod_fwd` (0, 1.70, 24.63), `pod_mid` (0, 1.70, 39.07), `pod_aft` (0, 1.70, 53.57); `up` (0, 1, 0), `forward` (0, 0, -1) |

The thrust line is the nacelle axis (y 2.09), so the centre of mass is trimmed onto it, as on the Saturns. The pods'
axis lies 0.4 m below it, so a loaded and an empty Bokmai trim alike; each pod's mass goes in the manifest's `pod`
entry for T16's `ShipSpec`.

Collision, hull without pods: the bow a box 5.7 x 13.6 x 14 m; the spine a box 5.3 x 3.6 x 33 m and one over the fork;
each strut an oriented box; each post a box 1.6 x 7 x 2.5 m; each lower arm an oriented box for its root and one along
its straight run (it rises 3.3 m); each neck and nacelle a capsule of radius 2.3 m along z; each fin an oriented box;
the spindle a capsule of radius 0.97 m. The pod: one box 17.81 x 11.74 x 13.39 m about its origin, in the manifest's
`pod` entry; its saddles and rails lie inside it, and the side plates stand 0.25 m out, inside the coverage test's
one-spacing margin.

**Chunks** (`core/chunks.py`, cut from LOD1, the pods left out): `bow` (bow, spine to the fork, spindle and drum),
`arm_l`, `arm_r` (the lower arms), `engine_l`, `engine_r` (fork strut, post, neck, nacelle, fins, dome). Each mounted
pod comes off whole as its own debris piece (D59), so a destroyed Bokmai sheds five chunks and up to three pods.

**The `brakiri` style.**

| Role | sRGB | Where |
|---|---|---|
| `hull` | #5A6B59 | the frame: bow, spine, struts, posts, arms, necks, nacelles, fins |
| `hull_dark` | #3A4538 | recesses, the spindle and drum |
| `hull_panel` | #ABAE9A | the pods' plating |
| `stripe` | #D8B840 | the yellow: the upper fins' insets, every fin's top 1.5 m, a band round each neck (z 63.5 to 65.5), the turret's band and muzzle rings |
| `hazard`, `hazard_dark` | #D8B840, #3D4530 | required roles; nothing is painted with them since T97 |
| `pod` (extra) | #ABAE9A | the pods' body: pale putty green in plain paint, as written (Q22, T97) |
| `pod_plate` (extra) | #5F6B46 | the pods' straps, side plates, lugs, top plate, saddles, rails and sleeve: the frame's darker olive (T97) |
| `canopy_glass`, `canopy_frame` | #1E2620, #3A4538 | any bridge glazing on the bow (our choice; the flank insets are turret mounts) |
| `window` (extra) | #E8F0DC | small windows, if any |
| `nozzle`, `nozzle_throat` | #2E3530, #121512 | the cups' walls and depths |
| `engine_dome` (extra) | #F2EDC4 | the domes |
| `barrel`, `bore`, `interior`, `rcs` | #2E3530, #101210, #101210, #3A4538 | our choice |

Texture pack (M5-T27; Brakiri ship.jpg): a mottled satin olive. Darker seams (line darkness 0.7), a mild plate-to-plate
tint (6 %), edges worn to primer (no bare metal), light grime, satin paint (roughness 0.65); the pods take the same pack
on 2.0 m plates. The window strips glow pale green-white and the engine domes yellow-white #FFF0B0 (`GLOW_SRGB`, also
T16's `ShipSpec` tint). Turret bolts bright green (the maintainer, Q22). The frame green is lighter than the Narn's #3A5A48, but the raider's warning about dark albedo
still applies: T16's GPU check decides whether it needs a lift.

**The turret model** (as built, the maintainer's sheet): the inset's full-height step is only 1.6 m long, so a turning
ring 1.6 m across from 0.05 m below the seat to 0.35 m above it in `hull_dark`; on it a lens-shaped housing 2.0 m wide,
0.9 m tall and 2.4 m long (centre 0.8 m up) with a yellow band round its rim; twin barrels 0.24 m across at x ±0.3 with
yellow muzzle rings, the muzzles 3.0 m ahead (`barrel_m` 3.0); 1 602 splats at 0.11 m. The plan was: a round base 2.4 m
across and 0.4 m tall in `hull_dark`; on it a flattened lens-shaped
housing 2.2 m wide, 1.0 m tall and 2.6 m long in `hull`, with a yellow band round its rim; twin barrels 0.24 m across and
0.7 m apart with yellow muzzle rings, the muzzles 3.0 m ahead of the turning axis (`barrel_m` 3.0). About 2 000 splats
at 0.11 m, like the others. The lens shape follows the frame's rounded, organic lines.

**Fidelity.** The mapping for the compare run, with the three pods drawn from `hardpoints.json`:

```
.venv/bin/python3 -I tools/refview/compare.py references/Brakiri_Bokmai_transport_80m.STL brakiri_bokmai --length 80 \
    --right=+x --up=+z --aft=-y --pods-from-hardpoints
```

The arms (2.0 m), struts (2.6 m) and fins (1 to 1.7 m) are only a few spacings across. The verdict scores the mesh, so
build them at their measured size and let the splat check show the reading loss.

## Shared-guide records

### Mesh and texture budget

| Hull | Length | Triangles | Texel | Atlas fill | Turret triangles |
|---|---:|---:|---:|---:|---:|
| `brakiri_bokmai` (hull) | 80 m | 9 284 | 6.0 cm | 0.71 | 1 296 |
| `brakiri_bokmai_pod` | 13.4 m | 3 284 | 5.6 cm | | |

Per-hull test caps: 20,000 triangles; 6 cm maximum texel; cargo pod shares the 5,000-triangle turret/pod cap.

### Fidelity comparison with cargo pods

The Bokmai takes its three pods from its `hardpoints.json`; T22 fills in
its file mapping from the reference:

```
.venv/bin/python3 -I tools/refview/compare.py references/Brakiri_Bokmai_transport_80m.STL brakiri_bokmai --length 80 \
    --right=+x --up=+z --aft=-y --pods-from-hardpoints
```

`--pods-from-hardpoints` draws the pod's mesh, the manifest's `pod.mesh.file` (`<id>_pod.glb`) beside the asset
(`--pod-mesh FILE` names another, a `.glb` or an `.obj`), at every `cargo_pods[]` mount of `hardpoints.json`. A mount's `position`, `up` and optional `forward` are in the body frame (the centroid offset removed,
like the other hardpoints) and the pod files' origin is the mount point; the pod's +y is turned onto `up` and its forward
(-z) onto `forward` (a pod that is not fore-aft symmetric needs it; without it the shortest turn is used). `--pod-at
X,Y,Z` (repeatable) gives a mount by hand.

### Fidelity scores from the shared guide

| Ship | Part | Top IoU | Side IoU | Front IoU | Length | Width | Height | Date |
|---|---|---|---|---|---|---|---|---|
| `brakiri_bokmai` | whole ship with its three pods (`--pods-from-hardpoints`, no shift) | 0.966 | 0.977 | 0.954 | 0.999 | 0.999 | 0.999 | 2026-11-07 |

### Turret positions

| Hull | Turrets |
|---|---|
| Bokmai (2) | `flank_l` (-2.035, +8.45, 6.58), `flank_r` (2.035, +8.45, 6.58), on the bow's flank inset plates, up (∓1, 0, 0) outboard (Q22; 2.04 before M10-T97) |

### Surface layout (M5-T40)

- **Read.** A smooth skin in a few big plates with fine seams that follow the limbs, clusters of small raised
  rectangular hatches, and rows of small rounded ports (the lit ones exist as windows). The fins carry seams across the
  chord and one along the span. Tone differences are slight.
- **Layout.** Bow, spine, arms, struts and nacelles: A two or three long seams and frames; B big plates broken unevenly
  with thin seams; C a slight tone and gloss per plate and scattered proud hatches. Fins: chordwise seams every 4 m, then
  every 2 m and the spanwise seam, then hatches. Cargo pod: the belt and girth seams, then plating and hatches.

### Open question carried from the shared guide

- The Bokmai's flank turrets stand about 1.25 m out of the bow's insets, facing straight outboard (the insets lean 9
  degrees); the insets are painted dark rather than recessed; the olive frame (#5A6B59) against its pale pods on the GPU.
