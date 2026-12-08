# Civilian ships: what the generators build (M5-T11, for T12 to T15)

Eight civilian hulls from four generators (D59, Q16): `saturn_family` builds `saturn_3_freighter`,
`saturn_4_transport`, `saturn_4_tanker`, `saturn_8_transport` and `saturn_8_tanker`; `skylark_transport`,
`narn_transport` and `centauri_brezebel` build one hull each. The shapes, sizes and colours come from
`docs/design-references.md` ("Civilian ships (M5)"), measured off the maintainer's reference models with
`tools/refview`. This page turns them into parts, budgets, hardpoints, chunks and styles. It is a plan: T12 to T15 build
against it and replace each section with the as-built numbers, the way `docs/assets-raider.md` reads.

Positions here are in the authored frame of the design references: x to starboard, y up, z aft from the nose tip,
metres, Godot's axes. As with every asset, the generator then centres its meshes and hardpoints on the centroid of the
visible surface (every piece sampled, the parts buried in another left out) and records the shift as
`manifest.centroid_offset`. For the Saturns y is measured from the spine axis; for
the others from the hull's box centre or centre plane, as the design references say.

## Ships are meshes (the maintainer, 2026-11-04)

Gaussian splats are dropped from the project (M4 Q29 to Q31; the M5 directive in the milestone file, `3fb15cc`). Every
civilian ship is drawn as a textured mesh. As built in M5-T27: each generator writes the hull, the turret and the Bokmai's
pod through `core/civilian.py`'s `write_hull` and `write_model`, which call M4's `core/textured_mesh.py`
(`write_textured_mesh`): a UV atlas and four maps (colour, normal, occlusion with roughness and metal, emissive), the
`.glb` and the manifest's `mesh` section, the break-up chunks as cuts of the hull's mesh on its atlas. Godot's importer
builds the levels of detail. The parts, the burial solids, `hardpoints.json` and the collision primitives are unchanged;
the splat levels, lighting records and painted meshes are gone, and so is `core/paint_mesh.py`. The fidelity check
(Q18) scores the `.glb`, what the game draws.

**Textures (the maintainer, 2026-11-04).** Every model's textures come from images from the show of that ship, or of
similar ships where it has none (the Bokmai's from the Brakiri cruiser), so a faction's colour scheme and texture pack
stay consistent: base plating, panel layout, markings, wear, windows and engine glow. One texture pack per style
(`ea_civilian`, `narn`, `centauri`, `brakiri`), each ship's colours and markings on top. The colour schemes and their
sources are already in each ship's section of `docs/design-references.md` (Q11); the texture work adds panel, marking and
wear references from the same images. The images stay references (`reports/refs/<ship>/web/`, gitignored).

**Colour round (the maintainer, 2026-11-04).** From approval shots of every ship from five sides: no ship carries the
painted panel grid any more (every civilian style paints its lines at 1.0 and its tint jitter at 0; panel layout comes
with the texture pack, which M5-T27 added: "Styles" below); the Saturns' greys are cooler and their whites and reds closer to the captures (Achilles.jpg,
Red Star 9.jpg, Epsilon.JPG); the Skylark's plating is a greyer khaki, as Transport 1.png shows it; the Narn green is
lifted (#2E4A3B to #3A5A48, its recesses #1E2E25 to #26392F). The Centauri and Brakiri colours stand as approved.
The shots exposed a colour step in M4-T27's paint shader (`paint_mesh.gdshaderinc`, `paint_colour`): it runs
`srgb_to_linear` on an albedo that is already linear, so a painted mesh reads darker and more saturated than its
written colour (the old Narn green came out #0C180C, nearly black). M4's textured path encodes its albedo map with
`linear_to_srgb` and shows the written colours, so the shots were taken with that step removed, as the textured meshes
will look after the rebase. Anyone who draws the painted meshes before then should drop the step too.

## Output contract

The same as `starfury_aurora` and `raider_fighter` (`docs/architecture.md` §9, §15.11 and §17), per asset id in
`assets/generated/<id>/`:

| File | What it is |
|---|---|
| `<id>.glb` + `<id>_albedo/_normal/_orm/_emissive.png` (and their `.import`) | the hull as a textured mesh, what the game draws: one opaque primitive on a 2 048 px atlas; manifest `files.mesh` and the `mesh` section (`core/textured_mesh.py`); Godot builds its levels of detail |
| `<id>.obj` + `.mtl` | the same triangles: the hull depth proxy, `files.obj` |
| `<id>_chunk_<name>.obj` + `<id>_chunk_<name>.glb` | break-up chunks (`core/chunks.py`): the hull's faces of one group, the `.glb` a cut of the hull's textured mesh on its atlas (it draws with the hull's maps), both centred on the chunk's visible surface |
| `<id>_turret.glb` + its four maps, `<id>_turret.obj` | the style's turret model (D61) in the turret frame: the pivot at the origin, +Y the mount's `up`, the barrels along -Z, on its own 1 024 px atlas |
| `brakiri_bokmai_pod.glb` + its four maps, `brakiri_bokmai_pod.obj` | the Bokmai's cargo pod in its own frame, the origin at its mount |
| `hardpoints.json` | below |
| `manifest.json` | AABB, `centroid_offset`, `files`, `mesh`, `chunks`, `surface_spacing_m` (the visible surface's sampling), `dimensions_m`; a `turret` entry `{obj, mesh, barrel_m, trunnion, muzzles}`; the Bokmai's `pod` entry `{obj, mesh, mass_kg, collision, size_m}` |

## Mesh budgets

The meshes are the parts' own triangles; the texture is one 2 048 px atlas per hull with the normal map at the same size,
VRAM-compressed with mipmaps, and the packer grows the texel until every chart fits. The style's wear, seams and noise
are sized for a fighter at a centimetre a texel and scaled to the hull's texel (`core/civilian.py` `at_texel`), so the
plating reads the same on every hull. As built (M5-T27, seed 42):

| Hull | Length | Triangles | Texel | Atlas fill | Turret triangles |
|---|---|---|---|---|---|
| `saturn_4_transport` | 158.5 m | 45 202 | 14.1 cm | 0.59 | 1 012 |
| `saturn_4_tanker` | 158.5 m | 43 698 | 9.6 cm | 0.67 | 1 012 |
| `saturn_8_transport` | 258.5 m | 54 998 | 19.2 cm | 0.60 | 1 012 |
| `saturn_8_tanker` | 258.5 m | 52 506 | 13.1 cm | 0.70 | 1 012 |
| `saturn_3_freighter` | 96.8 m | 41 518 | 11.3 cm | 0.64 | 1 012 |
| `skylark_transport` | 60 m | 23 121 | 4.4 cm | 0.68 | 1 012 (at two thirds; M10-T97's rebuild) |
| `narn_transport` | 70 m | 3 534 | 7.4 cm | 0.70 | 388 (M10-T97's rebuild) |
| `centauri_brezebel` | 60 m | 16 810 | 5.8 cm | 0.72 | 2 572 |
| `brakiri_bokmai` (hull) | 80 m | 9 284 | 6.0 cm | 0.71 | 1 296 |
| `brakiri_bokmai_pod` | 13.4 m | 3 284 | 5.6 cm | | |

The tests hold each hull under a triangle budget (70 000 for a Saturn, 30 000 for the Skylark (the small-craft class, M10-T97), 25 000 for the Brezebel,
20 000 for the Bokmai, 30 000 for the Narn (the small-craft class, M10-T97), 5 000 for a turret or the pod) and its texel at the default atlas under a
bound (20 cm for the Saturns, 8 cm for the Narn, 6 cm for the others). Four maps of 2 048 px, VRAM-compressed with
mipmaps, are about 11 MB per hull type; T16 measures the real figure on the GPU.

## Hardpoints

`hardpoints.json` has the keys the `Hardpoints` and `ThrusterLayout` parsers read (the raider's file is the model),
plus `turrets[]`. Vectors are `[x, y, z]` in the centred body frame, rounded to 5 decimals.

- `center_of_mass`: x = 0; y on the main thrust line, so main thrust makes no pitch torque (as the raider); z from the
  part masses. `mass_kg` and `inertia_estimate_kg_m2` are informational; `ShipSpec` (T16) is the authority.
- `pods[]`, each `{"name": "l", "side": "left", "center": [...], "main": {"position": [...], "exhaust": [0, 0, 1],
  "radius": r}, "retro": {"position": [...], "exhaust": [0, 0, -1], "radius": r}}`. `side` is `"left"` or `"right"`,
  and `ThrusterLayout` needs at least one of each. Hulls with one centre engine split it into a left and a right half.
- `muzzles`: an empty array. The parser requires the key; turrets carry their own barrels.
- `rcs[]`, each `{"name", "pod", "position", "exhaust", "tags"}`, cosmetic ports for plume glow. `tags` holds pilot terms
  from `parts.propulsion.pilot_tags` (`sway_left`, `heave_up`, `yaw_right`, ...); `pod` names the pod it belongs to.
- `collision[]`, each `{"name", "type": "box", "position", "size", "basis"}` or `{"name", "type": "capsule",
  "position", "radius", "height", "axis": "z", "basis"}`, also the hit volumes. Coverage test as the raider's, scaled:
  at least 97 % of the visible surface samples inside the primitives inflated by one sample spacing, and no primitive
  more than 1 m past the surface's box.
- `cockpit_camera` `{"position", "forward": [0, 0, -1], "up": [0, 1, 0]}` on the bridge and `chase_anchor`
  `{"position"}` at (0, 0.3 L, 1.2 L behind the centroid), L the length: the parser requires both, though nobody flies a
  civilian in M5.
- `nav_lights` `{"port", "starboard", "top", "top_lamp", "top_lamp_range_m", "cabin", "cabin_range_m"}`: port and
  starboard at the widest points near mid-length, `top` on the highest point, `top_lamp` above it with a range of about
  0.3 L, `cabin` at the bridge windows with a range of about 0.05 L.
- `turrets[]` (D61), each `{"name", "position", "up", "arc_deg", "barrel_m"}`, positions from the design references.
  `arc_deg` 200 for a dorsal or ventral mount (a hemisphere plus 10 degrees below its base), 220 for the Narn's tower
  tops.
- `chunks[]`, each `{"name", "obj", "mesh", "offset", "joint"}`, per group below.

### Saturn family

The lead ship gives every variant the same reverse thrusters, cockpit, RCS and two turrets:

| Hardpoint | Position (authored frame) |
|---|---|
| Retros (`l`, `r`) | the reverse thrusters: the two lower drums' black front caps (Q131, M10-T97), (±9.26, -10.55, 41.9), exhaust (0, 0, -1), radius 1.4 |
| Mains (`l`, `r`) | the bell's exit split in two, (±0.95, 0, length), exhaust (0, 0, 1), radius 2.2; on the Saturn 3's slim engine (Q20, 0.583 scale) (±0.55, 0, length), radius 1.28 |
| `cockpit_camera` | inside the disc's front rim, (0, +0.8, 8.0) |
| `cabin` | the same point, `cabin_range_m` 0.05 L |
| RCS | the aft ends of the two lower drums, (±9.27, -10.55, 50.1), and of the top drum, (0, +5.55, 50.1), exhausting +z (the lower drums' fronts are the reverse thrusters, Q131; the top drum's is behind the crossed plates; 9 ports); the disc's flanks (±14.13, 0, 19.06) exhausting ±x; four on the engine collar 1.06 m behind its front (M10-T97), (±4.78, 0, z) and (0, ±4.78, z), exhausting outward |
| Turrets | `flank_l` (-14.43, 0, 19.1), up (-1, 0, 0), and `flank_r` (14.43, 0, 19.1), up (1, 0, 0), on slim posts (0.8 m radius) sunk into the disc rim (Q32, which replaced Q19's `dorsal_fwd` on the hub) |

Per variant:

| Variant | Length L | Mains at z | More turrets | Port / starboard | Top, top lamp | Chunks |
|---|---|---|---|---|---|---|
| `saturn_4_transport` | 158.5 | 158.48 | `dorsal_aft` (0, +9.3, 124.4) | the first pods' outboard tips (±53.4, -7.29, 74.3) | (0, +8.9, 75.0), lamp (0, +16.6, 99.4), range 48 m | `bow`, `hull`, `engine`, `pods_l`, `pods_r` |
| `saturn_4_tanker` | 158.5 | 158.48 | `dorsal_aft` (0, +9.3, 124.4) | the lower tanks' flanks (±25.6, -13.53, 99.4) | (0, +8.9, 75.0), lamp (0, +16.6, 99.4), range 48 m | `bow`, `spine`, `engine`, `tank_l`, `tank_r` |
| `saturn_8_transport` | 258.5 | 258.48 | `dorsal_mid` (0, +7.2, 149.4) | (±53.4, -7.29, 74.3) | (0, +8.9, 75.0), lamp (0, +21.5, 149.4), range 78 m | `bow`, `hull_1`, `junction`, `hull_2`, `engine`, `pods_1l`, `pods_1r`, `pods_2l`, `pods_2r` |
| `saturn_8_tanker` | 258.5 | 258.48 | `dorsal_mid` (0, +9.0, 149.4) | (±25.6, -13.53, 99.4) | (0, +8.9, 75.0), lamp (0, +21.5, 149.4), range 78 m | `bow`, `spine_1`, `junction`, `spine_2`, `engine`, `tanks_1l`, `tanks_1r`, `tanks_2l`, `tanks_2r` |
| `saturn_3_freighter` | 96.8 | 96.80 | none (Q19, Q20) | the lower pods' outboard ends (±46.8, -5.46, 79.7) | the top pod's ridge (0, +21.03, 74.08), lamp (0, +27.8, 79.7), range 36 m | `bow` (with the cross-beam and blocks), `pod_top`, `pod_l`, `pod_r`, `engine` (with the truss behind the drum frame) |

Collision, per part (the main shapes; `hardpoints.json` has every primitive): the disc a box 28.26 x 7.6 x 27.63 m with the antenna inside it; each
frame (forward and aft) a box 9.56 x 11.3 x 12.0 m round its members and a box round each side box and plate; the drum
frame a box 21.7 x 19.3 x 8.2 m; each hull cylinder or tank a capsule of radius 8.77 m (it covers the 17.53 x 17.27 m polygon) and
height 81.21 m along z (with its domes); each pod a box 35.2 x 17.22 x 44.8 m (turned for the Saturn 3) that also wraps its rail and blocks; each arm
a box 13.0 x 4.5 x 6.0 m; the engine section a capsule of radius 4.8 m and height 22.6 m; the Saturn 8 transport's
junction a box 15.36 x 13.3 x 24.52 m; the Saturn 8 tanker's three junction modules boxes of 18.3 x 16.8 x 19.1 m.

The Saturns' thrust line is the spine axis, so their centre of mass is trimmed onto it although the cargo hangs below.

### Skylark, Narn and Brezebel

| Hull | Pods (`l`, `r`): main / retro | RCS | Cockpit camera | Port / starboard light | Chunks |
|---|---|---|---|---|---|
| Skylark | main: the bells' exits on the nacelles' axis, (±13.026, -0.259, 55.477), radius 1.49; retro: the intakes' mouths, (±13.026, -0.259, 35.641), radius 1.194 (M10-T97: measured off the reference's recesses; T13's ±13.03, -0.26) | the tips of the nacelles' two pods each, the four nose vanes' tips, the outer pylons' tips, the dorsal fin's crest and the keel aft (12) | in the bridge plate behind its glazing, (0, +3.6, 11.8) | the nacelles' outboard flanks, (±15.84, -0.26, 46.5) | `capsule` (nose, vanes, capsule, bridge, belly fins, spine and its vanes, collar, side tanks and their fittings), `body` (body, dorsal fin, centre engine, aft blocks), `nacelle_l`, `nacelle_r` (intake, pods, ribs, claws, pylons) |
| Narn | main: a 0.9 m bell on each tower's aft face (z 43.87), its exit at (±15.0, +5.0, 44.72), radius 1.4; retro: on the middle vane's front face on the thrust line, (±15.0, +5.0, 35.69), radius 1.0 (M10-T97: T14's sat 6 cm inside it) | the prong tips (forward and outboard), the fin tips (up and down), the box's aft corners (up, outboard, down); all on the skin | in the canopy hood under the cockpit's roof, (0, +0.7, 10.4) (M10-T97: at T14's y 1.2 the measured roof filled the top of the view) | the crescent's widest points (±23.0, 0, 27.0) | `cockpit` (cockpit block and hood, dorsal block and bar, the plates, the crescent's centre), `wing_l`, `wing_r` (prong, crescent half, fin, tower and vanes), `box` |
| Brezebel | main: the arm tips, (±12.0, 0, 60.0), radius 1.2, in the middle of the arm's flat tip face (z 59.4, x 10.67 to 13.2; T15: at x 12.2 the bell would stand out of it); retro: on the fairings' axis where it leaves the bow's rim, (±14.6, 0, 5.7), radius 1.0, firing forward clear of the hull (T15 review: at the fairing's front, z 22.1, it sat 2.6 m inside the arm and the depth proxy hid its plume) | the twelve blocks on the engine bay's walls (their top or bottom faces, exhausting up or down), the four fins' outer faces near their tips (outboard) | inside the middle window's pane, 0.05 m behind the face, (0, 2.93, 2.02) (M10-T97: behind the row it saw the panes' glowing backs) | the bow's widest points (±19.6, 0, 17.0) | `bow` (bow, dorsal fitting, engine bay, main engine), `arm_l`, `arm_r` (arm, fairing, fins) |

The Narn's thrust line is 5 m above its centre plane, the Brezebel's on it (y -0.105 in the box-centred frame). Centre engines (the Skylark's cone, the
Brezebel's drum) glow but are not pods.

## Fidelity (Q18, T23)

Every civilian model must lie within 90 % of its STL, measured as silhouettes and size. `tools/refview/compare.py` is the
measuring stick: each generator task (T12 to T15, T22) runs it on its asset, fixes what falls under the bar and records
its scores in the table at the end of this section. Turrets are left out (the models have none, and they are not in the
hull's mesh); the Bokmai is scored with its three pods mounted.

**One check.** The verdict scores the model's *geometry*, the triangles of its textured mesh `<id>.glb` (the manifest's
`mesh.file`; `<id>.obj` holds the same triangles and is the fallback), against the STL. Until M5-T27 a second check held
the LOD0 splats to their own mesh; with the splats gone it went too.

| Check | What is drawn | Bar | Shift |
|---|---|---|---|
| Geometry (Q18) | the STL's triangles and the asset's mesh, top (x-z), side (y-z) and front (x-y), on one grid | each view's intersection over union (IoU) at least 0.90, and the mesh's length, width and height each within 10 % of the STL's (a ratio from 0.90 to 1.10) | the mesh may move up to 2 % of the length per axis, reported |

`overlay_<view>.png` shows where the two differ. Exit status is 0 when the check passes, 1 when it fails, 2 on bad input
(an output folder that cannot be written included). The terminal gets one line per view, the sizes, the shift and a
`verdict:` line last.

**How the two are put on one grid.**

- The STL goes through `refview`'s frame with the same `--length`, `--right`, `--up` and `--aft`: x to starboard, y up,
  z aft from the nose tip, x and y centred on the model's box. A generator that authors about another origin shows up as
  a shift beyond the window below. The Saturns measure y from the spine axis, not from the box centre, so they pass
  `--model-offset 0,<dy>,0` (metres added to the model, whole ships only; dy is minus the spine axis's height above the
  model's box centre, pinned per model below). When the silhouettes only meet further away than the window, the tool
  prints a `note` with a value from a wider silhouette search (up to 10 % of the length in x and y).
- The asset's `.glb` (and `.obj`) is written in the Godot frame centred on the visible surface's centroid;
  `manifest.centroid_offset` is the authored position of that centre, which the tool adds back. A test pins this on the
  built raider (its mesh starts at z = 0 with the offset).
- The pixel is 0.25 % of the part's length (`--pixel-frac`, never above 0.5 %). The move is the same for all three views,
  whole pixels, to where they overlap best; it is printed and written to `fidelity.json`, and the scores are taken there
  (`iou_unshifted` is the score without it).

**Running it** (the STLs are in the main checkout's `references/`; the mappings and lengths are from
`docs/design-references.md`):

```
.venv/bin/python3 -I tools/refview/compare.py references/EA_Skylark_transport.stl skylark_transport --length 60 --right=-x --up=+z --aft=+y
.venv/bin/python3 -I tools/refview/compare.py references/Narn_Transport.stl narn_transport --length 70 --right=+y --up=+z --aft=+x
.venv/bin/python3 -I tools/refview/compare.py references/Centauri_Brezebel_Transport.stl centauri_brezebel --length 60 --right=+y --up=+z --aft=+x
.venv/bin/python3 -I tools/refview/compare.py references/EA_Saturn_4_transport.stl saturn_4_transport --length 158.48 \
    --right=-x --up=+z --aft=+y --model-offset 0,-3.643,0
```

The Saturn models are scaled to the family scale of Q16, so their `--length` is the model's length there: 158.48 m for the
Saturn 4 transport, 266.2 m for `EA_Saturn_8_transport.stl`, 255.1 m for `EA_Saturn_Fuel_tanker.stl` and 91.13 m for
`EA_Saturn_3_Freighter.stl` (no engine section). The Bokmai takes its three pods from its `hardpoints.json`; T22 fills in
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

**Output.** `reports/refs/<ship>/compare/` (`.../compare/<part>/` for a part; gitignored): `overlay_top.png`,
`overlay_side.png` and `overlay_front.png` (STL only in orange, mesh only in blue, both in dark grey, with a legend and a
metre scale) and `fidelity.json` (the mesh file and its triangles, the per-view IoU and pixel counts, dimensions, shift,
part alignment and suggested offset, the thresholds, failures and verdict).

**Saturn model offsets (T12).** The spine axis's height above each model's box centre, read off the model's cylinder or
tank (the Saturn 3: its disc's rim): `--model-offset 0,-3.643,0` for `EA_Saturn_4_transport.stl` (length 158.48),
`0,-2.804,0` for `EA_Saturn_8_transport.stl` (266.2), `0,-6.835,0` for `EA_Saturn_Fuel_tanker.stl` (255.1) and `0,-1.293,0`
for `EA_Saturn_3_Freighter.stl` (91.13). The Saturn 3's pod group is scored against the model's scaled to the shared pod
(`--model-scale 1.2436,1.093,1`, an option T12 added: 43.03/34.6 across, 17.27/15.8 tall, Q20).

**Scores.** One row per ship and part, re-measured on the textured meshes (M5-T27, 2026-11-07, `oscar`; the generators'
default build, seed 42). The geometry is the T12 to T22 geometry, so the numbers match the earlier fallback-mesh scores to
within a pixel; the splat column is gone with the splats.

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
| `narn_transport` | whole ship (no shift; rebuilt in M10-T97, T14's build scored 0.991 / 0.985 / 0.974) | 0.997 | 0.997 | 0.991 | 1.000 | 1.000 | 1.000 | 2026-12-04 |
| `brakiri_bokmai` | whole ship with its three pods (`--pods-from-hardpoints`, no shift) | 0.966 | 0.977 | 0.954 | 0.999 | 0.999 | 0.999 | 2026-11-07 |
| `centauri_brezebel` | whole ship (best shift x -0.15 m, the model's fins sit 0.2 m to port; unshifted 0.972, 0.983, 0.945) | 0.965 | 0.983 | 0.970 | 1.000 | 1.000 | 0.999 | 2026-11-07 |
| `skylark_transport` | whole ship (no shift; rebuilt in M10-T97, T13's build scored 0.979 / 0.980 / 0.956) | 0.992 | 0.992 | 0.986 | 1.000 | 1.000 | 0.999 | 2026-12-04 |
| `ea_shuttle` | whole craft at 38 m (no shift; rebuilt in M10-T97, T57's build scored 0.984 / 0.984 / 0.971) | 0.999 | 0.998 | 0.996 | 1.000 | 1.000 | 0.999 | 2026-12-03 |
| `ea_atmo_shuttle` | whole craft at 29 m (best shift x +0.07 m, the model's vanes sit 0.15 m to starboard; unshifted 0.979, 0.974, 0.917; M10-T57, re-run at T69's size) | 0.973 | 0.974 | 0.932 | 1.000 | 0.999 | 0.988 | 2026-11-23 |
| `ea_panama` | whole hull at 121.6 m (no shift; rebuilt from the measured shells in M10-T97, T51's build at T71's size scored 0.982, 0.983, 0.972) | 0.999 | 0.999 | 0.997 | 1.000 | 1.000 | 1.000 | 2026-12-03 |
| `ea_construction_tender` | whole craft at 8 m (no shift; M10-T55, re-run at T69's size) | 0.934 | 0.959 | 0.926 | 1.000 | 1.000 | 1.000 | 2026-11-23 |
| `centauri_shuttle` | whole craft at 36 m (M10-T58 stage 1) | 0.957 | 0.959 | 0.925 | 1.000 | 1.000 | 0.997 | 2026-11-25 |
| `minbari_flyer` | whole craft at 40 m (Q67; rebuilt from the measured shells in M10-T97, with Q97's holes; T58's build scored 0.941, 0.972, 0.912) | 0.991 | 0.997 | 0.980 | 1.000 | 0.996 | 1.000 | 2026-12-02 |

**The generator sections below** record each task as it was built on splats (T12 to T22). Their geometry, hardpoints and
fidelity stand; their splat counts, level shares, lighting records and splat-check numbers are history since M5-T27,
which moved every output to the textured meshes above ("Output contract", "Mesh budgets") and re-scored the fidelity.

## `saturn_family` (T12)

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

One module, `tools/procgen/assets/saturn_family.py`, registering the five ids; each id is a variant record. The shared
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
| `pod_rail` | a `lathe` rod with `box` end blocks | 2.74 m x 41.4 m |
| `transport_pod` | `prism` of the kite outline (inboard end face 6.02 m, ridge 17.27 m at 31 % of the width, outboard end face 3.80 m) extruded along the pod's length and turned so the extrusion runs along z (along x for the Saturn 3). The end faces are recessed: an inset ring (`inset_convex_polygon`) with ladder ribs as `box`es inside. The 3.65 m end bands are a second, slightly larger prism. Trim (stripe, hazard band, rust-red top) is material bands on the prism's faces. | 31.06 x 17.27 x 43.03 m |
| `transport_section` | a hull cylinder, four arms, four rails and four pods at the section-local stations of the design references | 100 m |
| `tank_section` | three hull cylinders (the spine tank and two lower tanks at x ±16.51, 13.53 m below) with `sweep_rect` braces between them | 100 m |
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
variant's z table are in the design references. Per-variant trim is variant data: the transports' pods get the red
top stripe and the hazard band, the Saturn 3 pods rust-red tops, every tank the red and off-white bands.

### Saturns: the rebuild, stage 1: the lead ship and the engine (M10-T97, Q129)

The Saturns follow the capital-ship recipe (`docs/howto-capital-ship.md`) in the cruiser class (Q129: Q38's 60 000 triangles, one
4 096 px atlas, the low texture set a mip level down). Q16 stands: one lead ship and one engine for every Saturn. The rebuild runs
in four stages: the lead ship and the engine (this one), the transport section, the tanks and junctions, the Saturn 3's pods. The
cargo is untouched here.

**Measured, then built.** `tools/refview/saturn_measure.py` reads `references/EA_Saturn_4_transport.stl` (mapping `-x, +z, +y`,
158.48 m) into `tools/procgen/parts/saturn_lead_data.json` with the crew shuttle's readers: numbers only, no triangle copied. The
table keeps the STL's licence (CC BY-NC-SA 4.0, Q118; `"_licence"` key; `docs/third-party.md`, "Reference-derived data"; the
Thingiverse link is pending, the maintainer supplies it). The reference's lead ship and engine stand off its centre line (0.24 m and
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
the pods' retro nozzles stand at their exits, (±9.26, -10.55, 41.9), plume radius 1.4 m inside the 1.6 m cap, exhaust forward
(`parts/saturn.py`, `RETRO_EXIT`). Reverse thrust is 40 % of forward (`pod_retro_thrust` = 0.4 x `pod_main_thrust` in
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
arc length along the profile. The Panama builder is defining a middle patterning tier for mid-size hulls (the Panama's checker read
too large); the Saturns may move onto it.

Sheets: `references/screenshots/M10-T97 civilian rebuild/saturn lead ship/` (close-ups STL / before / after, the failing planes,
the GPU shots loaded and unloaded; the review's in `review/`).

## `skylark_transport` (T13)

Rebuilt from its reference in M10-T97 ("Skylark: the rebuild", below the Panama's); this section is T13's build.

As built (2026-11-03): `tools/procgen/assets/skylark_transport.py` places the pieces of `tools/procgen/parts/skylark.py`
in the authored frame of the design references (x and y from the model's box centre, the nose vanes' tips at z = 0), so
the fidelity check needs no model offset. 60.04 m long, 40.2 m across the claw tips, 10.25 m tall.

| Part | As built |
|---|---|
| Capsule, nose | one `lathe` from the dark nose face through the neck, a front dome, the barrel with its two bands (z 6.6 to 7.8 and 15.6 to 16.8), an aft dome and the spine to z 29.6; both domes are spheres of the capsule's 3.73 m radius |
| Nose vanes | four `sweep_rect` plates square to their radius, narrowing from 2.09 m to 1.13 m, 0.22 m thick, each with a strut back into the neck |
| Bridge | a `section_loft` of hexagons: straight walls up from inside the capsule to y 3.39, sides leaning in to a ridge that peaks at y 4.29 (z 14.7); its faces ahead of z 12.6 are dark glass |
| Belly fins | `prism` trapezoids 0.32 m thick, 24.1 degrees below the horizontal, root chord z 6.0 to 12.75, tip chord 7.8 to 9.95 |
| Spine vanes, collar | twelve `prism` wedges per ring round the spine; a `lathe` collar 6.34 m across |
| Side tanks | `lathe` tanks with their band (z 23.8 to 25.0) and neck, `lathe` dumbbells, a flat bracket at each tank's nose, a flat plate to the spine, a pointed flat bar beside each neck |
| Body | a `section_loft` through 18 stations of an 18-point flattened diamond (ridge, flanks, side faces, a knee on the bottom, the keel), from the measured plan and sections; olive patches on the ridge's flanks and the side faces; `prism` corner fins; two dark blocks on its aft face |
| Dorsal fin | a `section_loft` of lens sections stacked up y, from the root inside the body to the crest at y 5.13 |
| Centre engine | a `lathe` drum, a `lathe` exhaust cone (dark metal) with a dark bore, twelve dark vanes round its neck |
| Turret seat | none built: the turret sits on the body's ridge at (0, 2.766, 37.5), as low as the hull under its 2.4 m base (the ridge is 2.87 on the centre line and falls away aft and outboard), so the base meets the hull all round and its front edge is buried about 0.2 m (`BodySpec.turret_seat`, the `body` piece's `turret` anchor) |
| Nacelles | a `lathe` about (±13.03, -0.26): dark ribbed intake ring, sand body, dark bell with its bore; 16 intake ribs and 24 bell ribs as `prism` plates; two pods as lofts of elliptic sections |
| Claws, pylons | each claw two `section_loft` prongs either side of a `section_loft` web, from stations measured along it; flat `prism` pylons from the nacelle |

Budget at the default spacing of 0.26 m (thin parts are sampled finer, the body a little coarser): LOD0 60 924 splats
(capsule 23 018, body 15 014, each nacelle 11 446), LOD1 15 176, LOD2 3 798, LOD3 962; the turret 2 372 at 0.08 m. The
0.26 m spacing (not the planned 0.33 m) follows from the built surface being smaller than the reference's (no inner
faces). The Godot import test lets a coarse level of a hull whose box is 30 m or more across fall short of LOD0's box by 1.25 of
its spacing, and reach past it by at most max(0.3 m, 0.25 of its spacing) (T14).
Hardpoints: the table above. The centre of mass is on the nacelles' axis, the thrust line. Collision: 44 primitives
(a capsule for the capsule's barrel, boxes elsewhere, oriented boxes for the belly fins, pods and claws); every LOD0
splat centre lies inside them grown by one spacing (the neck ahead of the barrel capsule and the engine's vane ring have
their own boxes).

## `narn_transport` and the `narn` style (T14)

`tools/procgen/assets/narn_transport.py`, `tools/procgen/styles/narn.py`.

Rebuilt from its reference in M10-T97 ("Narn transport: the rebuild", above "Styles"); this section is T14's build.

As built (M5-T14); the parts are in `tools/procgen/parts/narn.py`. Numbers the design references leave open were measured
off the STL's shells and sections. Authored frame: y from the crescent's centre plane, z from the prong tips.

| Part | As built |
|---|---|
| Crescent | a centre body (z 15 to 51.3, out to x ±13.2) and two halves (each prong from its tip, then the plate outboard of x 13.2 to z 46.65): faceted `section_loft`s whose seams are left open, the notch's walls and back built. Section in the table below. A red band on each half's top, z 18.5 to 22.5, from 15 % to 85 % of the way from the cap's corner to the bevel |
| Cockpit | a hexagonal `section_loft` (stations below) with a flat top at y -0.16; a `canopy_glass` panel z 6.6 to 12.9 out to 84 % of the top's half-width, in a 0.4 m `canopy_frame`; a windscreen block (y -0.5 to 2.0; x ±4.48, z 10.06 to 15.8 at its foot; x ±2.45, z 11.1 to 15.8 at its top) whose front face is glass |
| Dorsal block and bar | a frustum (x ±3.4, z 20.32 to 26.46 at y 2.25; x ±2.01, z 21.49 to 25.30 at y 4.78); a trapezoid bar z 25.44 to 35.28, half-width 1.25 at y 2.52 and 0.84 at y 4.21 (the model's bar, not a `lathe` rod); two plates 0.44 m thick at y 4.36 beside its end, outline (x, z) (0.9, 30.86), (2.95, 33.4), (2.95, 35.29), (0.9, 35.29) |
| Fins | `prism` 0.5 m thick at x ±17.1, outline (z, y) (28.4, 0), (28.7, 8.1), (38.0, 8.1), (44.1, 0), (38.0, -8.6), (28.7, -8.6) |
| Flank towers | a frustum from y 0 (x 12.98 to 16.96, z 34.82 to 43.82) to y 7.93 (x 13.36 to 16.58, z 39.03 to 43.90); a slotted crown x 14.15 to 15.54, z 40.36 to 43.07, y 7.8 to 9.0, its slot x 14.61 to 15.08 down to y 8.55; three vanes (`sweep_rect`, 0.67 m square) at x 14.09, 15.04 and 15.99 along (z, y) (34.0, 0.3), (35.75, 4.4), (36.1, 5.05), (36.6, 5.5), (37.3, 5.75), (38.2, 5.87), (39.2, 5.87); a `propulsion.nozzle` (throat 0.95, exit 1.4, 0.9 m long) on the aft face at x 15.0, y 5.0 |
| Cargo box | a chamfered `section_loft` along z: x ±12.75, y -9.0 to 5.0, the chamfers from x ±11.6 to (±12.75, 4.35) and (±12.75, -8.5); the wedge front's edge at z 31.2, y 0.52, its top rising 1.158 and its bottom falling 2.70 per metre; the top's rear chamfer from z 69.2 down to y 4.35 at z 70; the aft cut from (z 66.4, y -9.0) to (70.0, 0.55). Paint as facets: `cargo_panel` z 41 to 61, y -6.5 to 2.5 on each side; 1.2 m hazard checkers z 35.2 to 40.0 and 61.4 to 66.2, y -8.3 to -7.1. Two `wing.vent_grille`s (five slats, 4.58 m across, 5.55 m long) at x ±8.88, z 65.09 |

| Crescent section | Measured |
|---|---|
| Outline (z, half-width) | (0, 10.0), (3.6, 15.3), (15.3, 22.0), (27.0, 23.0), (38.8, 19.1), (45.0, 15.5), (51.3, 6.7); the notch's inner edge (0, 10.0), (6.3, 10.0), (9.4, 13.2), (15.0, 13.2) |
| Thinning to the rim | top 0.62 + 0.137 d, bottom -(0.89 + 0.135 d), d the distance in from the rim; beveled over the last 1.2 m to an edge at y -0.15 (1.84 m thick where the bevel starts, 2.33 m 3 m in; the STL's bevel is about 1.9 m wide and reads 2.2 m 3 m in, T14) |
| Centre body caps, z: top / bottom | 15: 2.5 / -2.85; 27: 3.76 / -4.04; 45: 2.2 / -2.4; 51.3: 1.0 / -1.2 |
| Prong caps, z: top / bottom | 0: -0.15 / -0.15; 0.3: 0.02 / -0.28; 1.5: 0.43 / -0.70; 2.5: 0.77 / -1.05; 4.5: 0.88 / -1.16; 6: 1.04 / -1.32; 8: 1.13 / -1.41; 12: 1.20 / -1.48; 15: 1.33 / -1.61 (the plate steps up behind them) |

| Cockpit station z | Widest half-width (at y -1.43) | Top: half-width, y | Keel: half-width, y |
|---|---|---|---|
| 2.8 | 4.5 | 1.5, -1.43 | 1.5, -1.43 (a sharp front edge) |
| 5.85 | 6.75 | 3.76, -0.16 | 2.1, -2.05 |
| 6.9 | 7.5 | 4.4, -0.16 | 2.3, -2.27 |
| 8.75 | 8.1 | 5.65, -0.16 | 2.6, -2.6 |
| 9.8 | 8.3 | 5.85, -0.16 | 2.87, -2.85 |
| 11.7 and 15.8 | 8.52 | 6.29, -0.16 | 2.87, -2.85 |

The turret model: a six-sided base 2.6 m across its corners and 0.5 m tall, a wedge housing (z -1.0 to 1.1, half-width
0.7 to 0.95, top 0.95 to 1.7 m) with a red band at z 0.15 to 0.45, twin barrels at x ±0.42, y 0.7 with the muzzles 3.0 m
ahead of the turning axis; 1 894 splats at 0.11 m on its own 0.65 m panel grid.

## `centauri_brezebel` and the `centauri` style (T15)

`tools/procgen/assets/centauri_brezebel.py`, `tools/procgen/styles/centauri.py`.

As built (M5-T15); the parts are in `tools/procgen/parts/centauri.py`. M10-T97 rebuilt the fittings from the reference ("Brezebel:
the rebuild"); the lens hull below is unchanged. Numbers the design references leave open were
measured off the STL's shells and sections. Authored frame: y from the box centre, the hull's centre plane at
`CENTRE_Y` -0.105 (heights below are above that plane), z from the nose.

| Part | As built |
|---|---|
| Bow | a smooth `section_loft` of ellipses from z 0.02 (a small cap) to z 19: half-width W and half-height H from a quarter ellipse (W = 19.56 s, H = 4.375 s, s = sqrt(1 - ((17 - z) / 17)^2)), straight on behind z 17 (W 19.56 - 0.1402 (z - 17), H 4.375 - 0.0389 (z - 17)); 64 points a ring, 33 stations dense at the nose. The `trim_light` band is the rim's 9 degrees either side of the centre plane, bow only. The rear face between the inner walls is a flat `hull_dark` panel |
| Arms | one smooth `section_loft` per arm from z 19 to 59.4 through the same ellipses outboard of the flat inner wall at x 10.67 (33 points); the wall is `hull_dark` up to z 25.4 (the bay). From z 58.3 the section shrinks towards the wall's middle by (1 - t^2.5)^(1/2.5), t = (z - 58.3) / 1.7, to a flat tip face at z 59.4 holding a `propulsion.nozzle` (throat 0.85, exit 1.2, 0.6 m long) at x 12.0 whose exit is the reference's tip at z 60. A `hull_dark` rail box x 10.39 to 10.75, y -0.64 to 0, z 18.6 to 58.8 |
| Engine bay | `hull_dark` boxes: the block x ±7.40, ±2.89 about the centre plane, z 18.8 to 25.43; low side boxes x 7.40 to 10.75, ±0.90, z 19.0 to 25.28; engine mounts x 2.2 to 5.6, ±1.53, z 25.3 to 28.7. Twelve `rcs` blocks x 7.43 to 9.34, 0.635 to 1.955 above and below, 1.29 m long at z 20.11, 22.0 and 23.85. The main engine: a `lathe` drum (radius 1.2 from z 25.3, 1.58 from 26.4 to 29.5, a 1.62 ring at 29.8 to 30.1, 1.25 to 30.47) and a `propulsion.nozzle` (throat 0.85, exit 1.2, 0.9 m) to z 31.37 |
| Dorsal fitting | a `section_loft` along y through horizontal rectangles (y, half-width, z front, z back): (0.9, 4.90, 1.30, 10.88), (3.95, 3.86, 2.30, 11.58), (4.2, 2.80, 2.42, 11.45), the front raked back 18 degrees; five `window` boxes 0.6 by 1.2 m, 0.95 m apart, centred 2.95 m up on the raked front and standing 0.08 m proud of it; a `hull_dark` turret ring 2.4 m across from y 4.12 to 4.3 at z 7.0, the turret's mount |
| Arm fairings | a smooth `section_loft` per arm, upper and lower halves alike, through stations (z, x in, x out, peak): (22.1, 11.13, 18.48, 3.865), (24, 11.04, 18.32, 3.765), (27, 10.86, 18.0, 3.565), (30, 10.83, 17.58, 3.305), (33, 10.85, 17.1, 3.015), (36, 11.01, 16.43, 2.645), (38, 11.25, 15.89, 2.335), (40, 11.56, 15.25, 1.995), (41.5, 12.06, 14.49, 1.585), (42.6, 12.7, 13.6, 1.0); the top at u of the way out is peak times 0.80, 0.885, 0.964, 1.0, 0.997, 0.972, 0.927, 0.868, 0.792, 0.686, 0.548, 0.40, 0 at u 0, 0.03, 0.1, 0.2 ... 0.9, 0.97, 1. Only the part outside the arm shows: the lip at z 22.1 and up to 1 m of bulge |
| Tip fins | a `section_loft` along y through thin chamfered sections (h, leading edge z, trailing edge z): (1.0, 44.40, 57.15), (2.1, 44.38, 56.22), (2.6, 44.92, 55.78), (3.1, 45.52, 55.32), (4.1, 46.68, 54.72), (5.1, 47.58, 54.08), (6.1, 48.12, 53.48), (7.1, 48.28, 52.88), (8.1, 48.12, 52.22), (9.1, 47.72, 51.62), (9.6, 47.42, 51.32), (10.1, 46.88, 50.98), (10.6, 46.02, 50.68), (10.9, 44.42, 50.48), (11.1, 43.18, 50.38), (11.3, 42.18, 50.28), (11.5, 41.62, 50.12), (11.9, 41.42, 49.88), (12.3, 41.48, 49.62), (12.4, 41.58, 49.48), (12.53, 42.0, 49.2). Inner face x 10.785 - 0.178 (h - 3.105), outer 12.145 - 0.272 (h - 3.105) (the mean of the model's port and starboard fins). The top 0.65 m is the gold cap; a gold light 0.28 m across stands on each upper hook's tip (h 12.58, z 41.95). The lower fins mirror the upper ones in the centre plane |

| Level | Spacing | Splats (seed 42) |
|---|---|---|
| LOD0 | 0.26 m | 67 230 (`bow` 34 128, `arm_l` and `arm_r` 16 551 each; budget 55 000 to 85 000) |
| LOD1 (the chunks) | 0.52 m | 16 774 (24.9 %) |
| LOD2 | 1.04 m | 4 198 (6.2 %) |
| LOD3 | 2.08 m | 1 060 (1.6 %) |

The turret model: a `hull_dark` flange 1.5 m across and 0.15 m tall, a stalk 0.64 m across up to 0.8 m, a teardrop pod
2.2 m across lying fore and aft on its axis 1.75 m up (a round front from z -1.2, widest at z -0.1, tapering to a point at
z 1.9), twin barrels at x ±0.45 on the pod's axis with the muzzles 2.6 m ahead of the turning axis, and two gold collars
on each barrel (where it leaves the pod, and near the muzzle); 2 080 splats at 0.11 m.

## `brakiri_bokmai` and the `brakiri` style (T22)

`tools/procgen/assets/brakiri_bokmai.py`, `tools/procgen/styles/brakiri.py`, parts in `tools/procgen/parts/brakiri.py`,
built through the shared civilian pipeline `tools/procgen/core/civilian.py` (pieces, mirroring, sampling with burial,
paint, chunk sources, the GDGS flip, level and model writers; the four older generators keep their own copies for now).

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

**Hardpoints.** In the body frame after the centroid shift, like every hardpoint.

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

## `ea_shuttle` and `ea_atmo_shuttle` (M10-T57)

`tools/procgen/assets/ea_shuttles.py` (both builds), parts in `tools/procgen/parts/ea_shuttle.py` and
`parts/ea_atmo_shuttle.py`, looks in `tools/procgen/styles/ea_shuttle.py`, built through the shared civilian pipeline
(`core/civilian.py`). Both are **small craft** by the class budgets (`docs/assets-capital.md`, "Class budgets", M10 Q38):
one 2 048 px atlas, the low texture set a mip level down. Neither carries a turret.

**The crew shuttle was rebuilt from its reference's measured shells in M10-T97** ("EA shuttle: the rebuild", below): it is
now modelled at 38 m, and the shuttle's rows in this section's tables describe T57's first build.

**The Kestrel was rebuilt the same way in M10-T97** ("Kestrel: the rebuild", below): its rows in this section's tables describe
T57's first build.

**Built at Q65's lengths (M10-T69, 2026-11-23).** The maintainer re-sized the small EA craft: the shuttle **38 m** (it
was modelled at 18.64 m), the atmospheric shuttle **29 m** (modelled at 25.59 m), the construction tender **8 m** (modelled
at 50 m). The parts stay authored at the old size; `Craft.scale` grows the assembled pieces, their seams, plating and paint,
the buried volumes, the collision and every hardpoint by one factor (`core/civilian.py`, `scaled_pieces`), so the
proportions, and the 90 % scores, are the STL's at the new length. The tables below give the **authored** numbers; multiply
positions and sizes by 2.039 (shuttle), 1.133 (atmospheric shuttle) or 0.16 (tender) for the built ones.

**As built (2026-11-20, seed 42; sizes, texels and spacings as T69 builds them).**

| | `ea_shuttle` | `ea_atmo_shuttle` |
|---|---|---|
| Size (L x W x H) | 38.00 x 18.76 x 10.72 m (authored 18.64 x 9.20 x 5.26) | 29.00 x 51.56 x 9.59 m (authored 25.59 x 45.50 x 8.46) |
| Triangles (budget 30 000) | 1 456 | 3 074 |
| Texel, atlas fill | 3.8 cm, 0.74 | 3.5 cm, 0.70 |
| Texture memory, high / low set (budget 16.0 / 6.0 MB) | 13.3 / 3.3 MB | 13.3 / 3.3 MB |
| Video memory on the GPU, high set (RX 6950 XT, read off the sheet run) | about 13 MB | about 14 MB |
| Chunks | `bow`, `cabin`, `stern` | `body`, `wing_l`, `wing_r`, `tail`, `engines` |
| Collision primitives | 65 | 71 |
| Sample spacing (authored 0.20 and 0.25 m, grown with the craft) | 0.41 m | 0.28 m |

| Craft | Parts (authored frame: x to starboard, y up, z aft from the nose, x and y on the reference's box centre) |
|---|---|
| `ea_shuttle` | An octagonal hull lofted through four stations of the tapered nose (z 0.55 to 5.45) and level from there to the stern bulkhead (z 17.41), its centre line 0.31 m under the box centre; it is cut at z 5.45 and 12.8 into the three chunks. On it: the docking and sensor blocks on the nose face (off centre to port, as the reference has them; the only parts that are not mirror symmetric), the cockpit hood with its window, a pipe slab along each nose flank, six framed blocks along each flank, three pipes and a manifold each side of the roof with a ridge between, pipes and boxes under the keel, the raised spine and the tall stern plate with the hatch, three cross fins and a crown box on the roof, a box on each of the four chines aft, the bulkhead's wing plates with the two engine panels, and six flaps flaring out behind the bulkhead to z 18.64. |
| `ea_atmo_shuttle` | A lens-shaped lifting body lofted smooth through 15 stations (a half ellipse over the rim, a deeper one under it, the rim a blunt band at y -0.22), flat at the stern (z 17.95); the canopy spine with its windshield; an intake hump on each shoulder, standing proud at its mouth (z 9.2) and sinking into the body aft; a wing each side through seven sections (root chord 3.2 m at x 9.5, a step in the trailing edge at x 13, the tip at x 22.75 and y 3.2: 15 degrees of dihedral); a thin fin on the centre line carrying the swept tailplane (span 14.6 m); three nacelles on y -0.47 at x 0 and ±4.43, each with a forked vane above and below it. |

**Fidelity (Q10).** Both pass the 90 % rule (the table in "Fidelity" above). The reference's vanes sit 0.15 m to
starboard of their engines; here they are centred on them, which costs the front view a little (0.932).

**Looks (Q11).** The `ea_civilian` texture pack at a small craft's scale (seams 3 cm, plates of mixed size 0.2 to
2.4 m, a scatter of small proud hatches), then the paint. The maintainer chose both from A/B/C sheets on 2026-11-20
(`references/screenshots/M10-T57 EA shuttles/`):

- **EA shuttle: option C**, a worn darker grey (#8D8F8A, panels #73756F, mechanical parts #3F4144), heavier grime and
  edge wear, a **green band** (#2E8B4E) round the nose from z 1.35 to 2.25 with the number **03** (#62D0BE) on the roof,
  five dark slots on each upper chine, the stern panels glowing warm red-white (#FFB89A). Not chosen: A, pale grey-white
  with a red-orange band 25; B, the fleet's grey with a blue band 18 (the show's stills carry all three bands).
- **EA atmospheric shuttle: option C**, the fleet's cool grey (#A4A7AA, panels #8A8D90) with **one red band** (#A8322C)
  across the back from z 5.2 to 6.1 between two thin off-white ones, dark nacelles and vanes, the throats glowing orange
  (#FFB060). Not chosen: A, stained pale grey with two orange-red bands; B, grey and olive camouflage with a cream tail.

**Hardpoints.** The civilians' contract ("Hardpoints" above) with `turrets: []`, plus `docking_ports[]`, each
`{"name", "position", "out", "up"}`: where another hull's lock meets this one and the way out of the hull there.

| | `ea_shuttle` | `ea_atmo_shuttle` |
|---|---|---|
| Thrust line and centre of mass | y -0.31 (the hull's centre line) | y -0.47 (the nacelles' axes) |
| `pods[]` main | `l`, `r`: the engine panels on the bulkhead's wing plates, (±2.36, -0.31, 17.96), radius 0.6 | `l`, `r`: the outer nozzles, (±4.43, -0.47, 21.67), radius 0.6; `cl`, `cr`: the centre nozzle as two halves at x ±0.3, radius 0.3 |
| `pods[]` retro | the nose face, (±1.5, -0.31, 0.55) | the nose's rim, (±2.0, -0.22, 0.8) |
| `rcs[]` | bow and stern flank, roof and keel, each side (12) | the nose rim each side, the outer face of each wing's root at (±11.0, -0.14, 16.17) for the side thrust with a port up and a port down beside it (Q97), nose up and down (10); none at the wing tips (Q93, M10-T58) |
| `cockpit_camera`, `nav_lights.cabin` | behind the hood's window, (0, 1.2, 2.9) | behind the windshield, (0, 0.72, 2.6) |
| `nav_lights` port and starboard, top | the third flank block; the roof's crown box | the wing tips; the tailplane's crest |
| `docking_ports[]` | `stern_hatch` at (0, -0.31, 18.30), out aft | none (no hatch stands out on the reference) |
| Collision | the hull's eight sides as slabs 0.8 m deep per chunk with a core box inside the chines; boxes for the fittings | the lens as 36 patches of its skin (three across each side of crown and keel per run of stations), boxes along the wings' and the tail's sweep, a capsule per nacelle, a box per vane |

Every visible surface sample lies inside a primitive grown by one sample spacing, and no primitive reaches more than
0.5 m past the hull's box (`test_ea_shuttles.py`).

**In the game.** `assets/ships/ea_shuttle.tres` (250 t, two pods of 1.5 MN: 12 m/s², 28/28/42 deg/s, 400 hull points)
and `assets/ships/ea_atmo_shuttle.tres` (115 t, four pods of 0.44 MN: 15 m/s², 33/33/47 deg/s, 300 hull points). T69
scaled T57's numbers by size: mass, thrust and fuel by the length squared (the accelerations stay), inertia by its fourth
power, torque by its cube, turn rates by one over its square root, hull points by the length; first numbers, to be tuned when a mission flies them (M24 makes the shuttle a player ship). Both are catalogue civilians of
`earth_alliance` with `random_pool: false`: `ShipCatalog.is_civilian` holds, but random traffic, encounters and
`random_civilian` spawns do not draw them, so the seeded picks of older scenarios stay as they were; a mission places them
by type. Callsigns `SHUTTLE` and `KESTREL` (TBP's class name for the atmospheric shuttle, Q50).

```
.venv/bin/python3 -I tools/refview/compare.py "references/EA Shuttle.stl" ea_shuttle --length 38 --right=-x --up=+z --aft=+y
.venv/bin/python3 -I tools/refview/compare.py references/EA_Atmospheric_Shuttle.stl ea_atmo_shuttle --length 29 --right=-x --up=+z --aft=+y
```

## `ea_panama` and `ea_construction_tender` (M10-T51, M10-T55)

`tools/procgen/assets/ea_work_ships.py` (both builds), parts in `tools/procgen/parts/ea_panama.py` and
`parts/ea_construction_tender.py`, looks in `tools/procgen/styles/ea_work_ships.py`, built through the shuttles'
`build_craft` on the shared civilian pipeline (`core/civilian.py`). Both are unarmed (Q49, Q53).

**The Panama was rebuilt from its reference's measured shells and repainted to the show in M10-T97** ("Panama: the rebuild",
below): the Panama's rows in this section's tables describe T51's first build (its parts, paint, hardpoints and collision).

**Lopsided hulls.** The pipeline gained a third side for a piece, `LONE`: built where it is authored, neither symmetrised
(`CENTRE`) nor mirrored (`RIGHT`). Every piece of the Panama is `LONE`; on the tender the claws, the shoulder blocks and
the landing gear are. The body origin stays on the reference box's centre plane (x = 0).

**Classes (Q38).** The Panama is a **cruiser**: one 4 096 px atlas. It is a civilian, but 122 m long (T71, Q66: 20 m tall) and it flies into
Babylon 5's docking bay, so it is seen from a few metres; a 2 048 px atlas would put a texel at 7 cm. The tender is a
**small craft**: one 2 048 px atlas. Both write the low texture set a mip level down.

**As built (2026-11-21, seed 42).**

| | `ea_panama` | `ea_construction_tender` |
|---|---|---|
| Size (L x W x H) | 121.59 x 30.28 x 20.00 m (T71, Q66; authored 180.00 x 44.83 x 29.61, 41.7 x 26.3 without the aerials; its part and hardpoint numbers below are the authored ones, times 0.6755 as built) | 8.00 x 11.15 x 3.84 m (T69, Q65; authored 50.00 x 69.70 x 24.01, its part numbers below are the authored ones, times 0.16 as built) |
| Triangles (budget) | 3 862 (60 000) | 11 756 (30 000) |
| Texel, atlas fill | 3.5 cm (5.2 cm at 180 m), 0.72 | 1.0 cm (a fighter's), 0.66 |
| Texture memory, high / low set (budget) | 53.3 / 13.3 MB (56.0 / 16.0) | 13.3 / 3.3 MB (16.0 / 6.0) |
| Video memory on the GPU, high / low set (RX 6950 XT, read off the sheet runs) | about 53 / 13 MB | about 14 / 4 MB |
| Chunks | `bow`, `hold_fore`, `hold_aft`, `stern` | `body`, `stern`, `boom_l`, `boom_r`, `claws_l`, `claws_r` |
| Collision primitives | 49 | 92 |
| Sample spacing | 1.01 m (authored 1.5 m) | 0.064 m (authored 0.4 m) |

| Craft | Parts (authored frame: x to starboard, y up, z aft from the bow, x and y on the reference's box centre) |
|---|---|
| `ea_panama` | The **hold** (z 43.3 to 153.9, cut at 98 into two chunks): a wedge in section, mirrored top to bottom about y -0.175: a flat port face at x -20.85, a round tube (radius 3.3) along its upper and its lower edge, the roof falling 0.215 a metre to a blunt starboard edge at x 19.3; open aft, with a wall set 4.4 m into it. On it: a raised band along the port face, a plate over its after end (the cargo lock), a broad slab and a small one on the roof and under the keel aft. The **fore body** (z 21.6 to 43.3): the same wedge smaller, with a tube along its starboard edge whose nose stands forward of it. The **bow spine** on the port side (x -15, z 0 to 21.6) with a tapered nose, a fairing and rods. The **stern**: an octagonal core to z 169, an engine each side of it (x -11.7 and 11.5: a drum, a waist, a bell to z 180, four rails), a flattened tank above and below the core, two drums by the port engine, a disc tank on the port side. Six thin aerials at two stations (no hit volume). |
| `ea_construction_tender` | The **body**: a hexagonal prism (x ±5.7, y -5.9 to 7.1, z 14.8 to 36.5) with a glazed pyramid nose (tip at z 9.6) framed by thin bars (radius 0.09) from a hexagonal ring at z 11 back to the body, leaving one open front pane ahead of the ring for a Starfury-like forward view (M10-T97), a box and four tubes along its corners, housings at the bow corners with canted drums, shoulder blocks (z 26.9 to 32; the two sides differ in height, as the reference). Two **grab arms** on the centre line (y 7.1 and -5.6, z 0 to 15). The **stern** block (z 36.5 to 46.3) with a fan panel, two domes and two pointed tanks. A **boom** each side (x 4 to 27.2, z 38.5 to 43.3): four chords falling 0.035 a metre outboard, six leaning uprights fore and aft, cross bars, a zigzag of diagonals over and under, two tanks inside. A **pod** at each tip (x ±29.92, y 4.646, z 32.2 to 50): a drum between two collars, a bell at each end, three small thrusters. Four **claws**, each three sickle blades 16.6 m long at 120° round its own axis on an arm from a ball joint; the starboard pair points 24° outboard, the port pair 30°. The **landing gear**: a mount, four legs and feet, 0.95 m to port of the centre line. |

**Fidelity (Q10).** Both pass the 90 % rule (the table in "Fidelity" above). The tender's claws were placed by a fit of
each claw's three silhouettes against the reference's (hub, axis and roll), since the reference poses the two sides
differently. What the tender's front view loses is the reference's pipe runs and brackets inside the boom.

**Looks (Q11).** The `ea_civilian` texture pack, then the paint. The maintainer chose both from A/B/C sheets on 2026-11-21
(`references/screenshots/M10-T51 T55 Panama and tender/`):

- **Panama: option B**, the still in open space: a warm brown-grey (#8A7F72, tubes #6E655C) that wanders strongly from
  plate to plate (plates 1 to 9 m), a **pale roof and keel** (#B5AB9B) with five cargo hatches each, dark tanks
  (#5C5650), two rows of lit ports along the port face and one each side of the bow spine, the throats warm white
  (#FFC8A0). Not chosen: A, dark grey with a lighter roof and tan tanks; C, near-black with red trim and bands.
- **Construction tender: option A**, the still's work pods: yellow ochre all over (#C29A2C, panels #A5852A), grey
  machinery (#45464A), pale tanks, **yellow claws and grabs striped black**, four black bands round each pod, the after
  bells cold blue-white (#BFD8FF). Not chosen: B, fleet grey with yellow tools; C, worn orange with dark claws.

**Engine glow.** Only the throat's plate and a 1 m collar round it are lit in the Panama's bells; their insides are dark
metal (a Saturn's bell is lit all the way to its lip). From astern at 60 m the two throats show less lit area than one
Saturn 8 bell (the look sheet's last row). On the tender only the pods' after bells are lit; the forward ones brake.

**Hardpoints.** The shuttles' contract (`turrets: []`, `docking_ports[]`).

| | `ea_panama` | `ea_construction_tender` |
|---|---|---|
| Thrust line and centre of mass | y -0.175 (the section's mirror line), x 0 | y 4.646 (the pods' axes), x 0 |
| `pods[]` main | `l`, `r`: the throats, (-11.7 and 11.5, -0.175, 175.0), radius 1.55 | `l`, `r`: the pods' after bells, (±29.92, 4.646, 48.6), radius 1.4 |
| `pods[]` retro | the fore body's face, (±4.0, -0.175, 21.6) | the pods' forward bells, (±29.92, 4.646, 33.5) |
| `rcs[]` | four round the fore body, four round the hold's after end (8) | three thrusters round each pod, two on each bow housing (10) |
| `cockpit_camera`, `nav_lights.cabin` | in the bow spine, (-15.0, 0, 9.5) | behind the nose's glass, (0, 0.7, 13.6) |
| `nav_lights` port and starboard, top | the port band and the starboard edge amidships (not mirror images); the upper tube's crown | the pods' outboard thrusters; the stern's domes |
| `docking_ports[]` | `port_lock` at (-22.4, -0.175, 142.7), out to port: the plate on the port side aft | none |
| Collision | per hull section a tall port box, boxes stepping down to starboard and a slab lying in the roof and one in the keel; boxes for the fittings, a capsule and a box per engine | boxes and slabs for the hexagon's sides, a capsule per arm, leg and pod, three boxes along each blade's sickle (36 in all) |

Every visible surface sample lies inside a primitive grown by one sample spacing, and no primitive reaches more than
0.5 m past the hull's box (`test_ea_work_ships.py`); the Panama's aerials are left out of it.

**In the game.** `assets/ships/ea_panama.tres` (4 930 t, two engines of 2.465 MN: 1.0 m/s², 1.1/1.5/3 deg/s, 185 hull
points; T71 took T51's 16 000 t, 600 points, fuel and RCS force by the volume left, x 0.308 (Q74), and its inertia and RCS torque
by the fifth power of the scale, so every acceleration and turn rate holds) and `assets/ships/ea_construction_tender.tres` (10 t, two pods of 10 kN: 2.0 m/s², braking at half that,
30/30/45 deg/s, 50 hull points; T69 scaled T55's 50 m numbers to 8 m as the shuttles'); first numbers, to be tuned when a mission flies them. Hull points and "unarmed" are
T03's (`data/capitals/loadouts.json`, where the Panama's class is now `cruiser`, as its budget). Both are catalogue
civilians of `earth_alliance` with `random_pool: false` and no docking class: random traffic, encounters and station
traffic do not draw them, so older scenarios' seeded picks stay as they were; a mission places them by type. Callsigns
`PANAMA` and `TENDER`.

```
.venv/bin/python3 -I tools/refview/compare.py "references/EA Panama class.STL" ea_panama --length 121.6 --right=-x --up=+z --aft=+y
.venv/bin/python3 -I tools/refview/compare.py references/EA_construction_tender.stl ea_construction_tender --length 8 --right=-x --up=+z --aft=+y
```

## `centauri_shuttle` and `minbari_flyer` (M10-T58)

`tools/procgen/assets/centauri_shuttle.py` and `assets/minbari_flyer.py`, parts in `tools/procgen/parts/centauri_shuttle.py` and
`parts/minbari_flyer.py`, looks in `tools/procgen/styles/centauri_shuttle.py` and `styles/minbari_flyer.py`, built through the
shuttles' `build_craft` (`assets/ea_shuttles.py`). Both are **small craft** (M10 Q38): one 2 048 px atlas, the low texture set a
mip level down. The shuttle wears its chosen look (Q89); the Flyer wears `p1`, the bluer of the three patterns
the maintainer was shown (Q90), its only look. The shuttle is unarmed on a reaction drive (Q93); the Flyer carries two plasma
guns on a gravitic drive (Q91, Q92).

**As built (the shuttle 2026-11-25, the Flyer as rebuilt 2026-12-02 in T97, below; seed 42).**

| | `centauri_shuttle` | `minbari_flyer` |
|---|---|---|
| Size (L x W x H) | 36.00 x 51.96 x 13.47 m | 40.00 x 18.41 x 8.20 m (Q67's length; T01 had 29.19) |
| Triangles (budget 30 000) | 3 774 (1 794 without the wing lamps) | 28 336 (the reference has 25 830; T58's build had 8 284) |
| Texel | 3.4 cm | 4.8 cm (T58's build 3.7: the lobed hulls have two thirds more skin on the same atlas) |
| Texture memory, high / low set (budget 16.0 / 6.0 MB) | 13.3 / 3.3 MB | 13.3 / 3.3 MB |
| Video memory on the GPU, high set (RX 6950 XT, sheet run) | about 13 MB | about 14 MB |
| Chunks | `body`, `stern`, `wing_l`, `wing_r` | `body`, `bow`, `tail`, `crossbar`, `spindle_l`, `spindle_r` |
| 90 % compare: top, side, front IoU | 0.957, 0.959, 0.925 | 0.991, 0.997, 0.980; 77 of 77 section planes and 42 of 43 pieces (T97, below) |

| Craft | Parts (authored frame: x to starboard, y up, z aft from the nose, x and y on the reference's box centre) |
|---|---|
| `centauri_shuttle` | A flat delta body lofted with hard edges through 12 stations: flat deck faces from the centre line to a blunt rim, a keel that bulges a little at half width, deeper aft (y -2.8 at the nose, -5.75 at the stern face, z 33.6); the half width grows from 2 m to 9 m at z 20.5 and on to 15 m along the wing roots. On it: a spine from z 6.3 to 34.8 with the canopy on its first runs; a blister either side (x 3.66, 12 m long); five louvres either side at z 29.4 to 33.8 with gold tops. Under the stern a keel pod (y -5.9) on a strut; one nozzle either side of it (x 3.3, y -2.28, radius 2, exit z 35.5). The wings: eight sections from x 11.5 inside the body to the tips at x 26 and y 6.6, the leading edge swept from z 23.6 to 32, the trailing edge at z 35.5 to 36; gold leading edges; nine round lamps (radius 0.28 m) along each trailing edge, for a style with a `running_light` finish. |
| `minbari_flyer` | Every part lofted from the reference's measured shells (T97, below). A round fuselage (6.1 m across, z 1.7 to 39.5) with a nose cap and a ring of 12 petals (z 1.6 to 6.4); each side an inner hull (z 3.8 to 39.5, from x 3.6 at the gun's mouth in to x 1.3 at the tail fork) and an outer hull (z 2.0 to 31.3, sweeping in from x 7.4 beside the blade to x 2.9), a 0.4 m web between them; a tall bow blade at x 8.35 (z 1.0 to 13.5, 4.1 m above and below its middle, a diamond with hollow sides in section) with a thruster pod above and below its middle (x 8.33, y ±1.28, z 0 to 4.2); a waist pod above and below the middle plane (x 2.2, z 23.4 to 29.3) and an inner fin outboard of them (x 3.2, 3.4 m tall, z 21.9 to 33.0); the crossbar (z 29.9 to 34.75, 16.7 m across, a thin lens) with a spindle at each tip (x 8.33, z 29.5 to 40, 3.67 m above and below), its tail glowing from z 37, and two rods running forward from it to bulbs at z 25.2 and 26.7. |

**The references differ from T01's descriptions.** The Centauri shuttle's STL has no tail fin: the tall swept shape in its side
view is the upswept wing tip. It carries one large nozzle either side of the keel. The Flyer's blades and spindles are diamonds in
section, wide at their middle and thin at their edges. T58's Flyer read its reference as pods joined by flat webs and a strake;
the reference has long lobed hulls, tall inner fins and twin rods, and T97 rebuilt it from them (below).

**Looks.** Sheets in `references/screenshots/M10-T58 Centauri shuttle and Minbari Flyer/`.

- **Centauri shuttle: D2, chosen by the maintainer (2026-11-25, Q89).** Violet #7540B0 (machinery #3A1F60), between the earlier,
  too dark "Centauri violet" #5A3A86 and the too bright #8A44D0, with a touch of the stills' magenta. Q83's skin as a soft mottle:
  darker clouds at 6, 2.4 and 0.9 m (seeded noise, the edges blended; no plates, no seam lines). Gold (#DEBA60) on the deck: three
  lines across it and one along each side, 44 small panels of mixed size, a crest of our own either side of the spine (a ring open
  at the top round a rising crescent and a spike, on a bar); a 0.5 m brass strip (#B8913E) down the middle of the violet spine;
  gold on the louvres' tops and the wings' leading edges. Nine round lamps glow red with an orange tinge (#FF3418) along each
  wing's trailing edge, readable at 60 m; the nozzles glow pink-white. Option sheet of the last round:
  `centauri_shuttle_option_sheet.png`; D2's views: `shots/centauri_shuttle_d2_top.png`, `_d2_60m.png`.
- **Minbari Flyer: pattern P1, accepted by the maintainer (2026-11-25, Q90).** The hexagonal grid (Q45) on every surface; a
  low-gloss pale grey-blue body (#A4C4F2); a dark blue line running lengthwise, meandering a little, only on the fuselage, the two
  pods (the inner hulls since T97, the line following each as it sweeps in) and across the crossbar; thick, uneven curved bands
  branching from it (and, without a line, on the outer hulls, waist pods, webs and inner fins) towards the lobe's edges, tapering and fading, each a violet purple core (#7A3CB6) inside a blue outline about 2.2 m
  wide at the root that fades into the body (`assets/minbari_flyer_pattern.py`); the blades and spindles darker blue under the
  same bands, their outboard faces bright blue with purple bands; a soft mottled blue glow under the crossbar from 16 overlapping
  pools of light. Sheet: `minbari_flyer_p1_round3_sheet.png`.

**Hardpoints (stage 2).** The shuttles' contract (above), authored frame; neither has a `docking_ports[]` entry: both land in
bays (Q93).

| | `centauri_shuttle` | `minbari_flyer` |
|---|---|---|
| Thrust line and centre of mass | y -2.28 (the nozzles' axes) | y 0 (the spindles' axes) |
| `pods[]` main | `l`, `r`: the two nozzles either side of the keel, (±3.3, -2.28, 35.5), radius 1.6 | `l`, `r`: the spindles' tails, (±8.3, 0, 40); the gravitic drive, drawn with no plume |
| `pods[]` retro | the nose, (±1.2, -2.25, 1.0), radius 0.3 | each bow blade's nose, (±8.35, 0, 0.96), between its two thruster pods, which draw it (Q97) |
| `rcs[]` | the nose each side, up and down; the side thrust on the outer (lower) face of each wing's root, (±16.0, -0.62, 31.0), with a port up and a port down beside it at x ±17.0 (Q97), the root ports 0.2 m in radius; none at the wing tips (10, Q93) | each blade's two thruster pods, (±8.33, ±1.28, 0), firing forward from their holes and tagged `retro` (they draw their side's braking), radius 0.34; the outer hull's front just inside each blade, (±7.42, 0, 1.7), a vectored port: `"vector"` 85° up and down, 80° inboard, 20° outboard, radius 0.27 (6, Q97) |
| `muzzles[]` | none (Q93) | `l_gun`, `r_gun` at the mouths of the bores in the inner hulls' fronts either side of the fuselage, (±3.59, 0, 3.8), firing forward (Q91, Q97) |
| `cockpit_camera`, `nav_lights.cabin` | in the canopy's middle pane, (0, -0.25, 7.5) (M10-T97: behind it at (0, 0.1, 8.6) the deck behind the window hid the lower half of the view) | inside the glass cap, (0, 0.3, 1.35) (M10-T97: at (0, 1.4, 4.2) the petals filled the view) |
| `nav_lights` port and starboard, top | the wing tips; the spine's crown aft | the spindles' flanks; the fuselage's crown |
| Chunks | `body`, `stern`, `wing_l`, `wing_r` | `body`, `bow`, `tail`, `crossbar`, `spindle_l`, `spindle_r` |
| Collision | 28 boxes: the body's runs, the spine, blisters, louvres, keel pod and nozzles; each wing a box per pair of sections, leaning with its rise but square to the hull's length (the tip's upright) | 55 boxes, round runs of the full measured table (T97): the fuselage in four runs, its cap and petals; per side the inner hull, the outer hull and the web in four runs each, the blade in three and its two thruster pods, the two waist pods, the fin and the spindle in two runs each and the rods; the crossbar |

Every visible surface sample lies inside a box grown by one sample spacing, no box reaches more than 0.5 m past the hull's
own box, and every port, retro and muzzle lies on the surface (`test_centauri_minbari_craft.py`). Stage 2 found and closed the
gaps: the Flyer's pods (boxed at 0.8 of their size), blades (their ends, root lobes and intake pods), waist pods and spindles
(their pointed ends); the shuttle's wing boxes turned with the sweep and stood 0.9 m past the straight trailing edge.

**In the game (stage 2; first numbers from size and mass as T57's, to be tuned when a mission flies them, Q93).**

| | `assets/ships/centauri_shuttle.tres` | `assets/ships/minbari_flyer.tres` |
|---|---|---|
| Mass (the generator's estimate) | 87 t | 73 t |
| Drive | `reaction`: two pods of 0.61 MN (14 m/s²), retros 0.2 MN each (4.6 m/s²) | `gravitic`, fraction 0.5: two pods of 0.65 MN (17.8 m/s²; a Starfury 30), braking 0.325 MN each (8.9 m/s²) |
| Sideways and vertical thrust | 0.435 MN (5 m/s²) | 0.433 MN sideways (5.9 m/s²), 0.65 MN vertical (8.9 m/s²; a Starfury 15) |
| Turn rates (pitch, yaw, roll) | 30, 30, 40 deg/s | 40, 40, 55 deg/s (a Starfury 60, 60, 90) |
| Inertia; RCS torque | (10.6, 11.4, 7.6) x 10⁶ kg m²; (9.3, 10.0, 6.7) MN m | (7.5, 9.0, 1.9) x 10⁶ kg m²; (9.0, 10.8, 2.9) MN m |
| Hull points (`loadouts.json`) | 250 | 300 |
| Guns | none | `assets/weapons/minbari_flyer_plasma.tres`: the Starfury's `pulse_cannon_ef` numbers (10 a shot, the pair 8 shots a second, the same capacitor). Since 2026-12-03 (Q122, M10-T58) each shot is a green beam pulse, not a bolt: an instant lance 1.5 km long, drawn for 0.1 s, the Nial's green (`beam_kind` pulsed, `beam_range_m` 1500; `docs/assets-fighters.md`, "The gun"; architecture §22, "Fighter lances") |
| Plumes | pink-white, from the two main nozzles at 3.2 times the Starfury's size (`main_plume_scale`: 1.28 m across the root, 8.3 m long), retros and RCS as every small craft | none from the drive: its nozzle lights follow the thrust and the spindles' tails glow on the hull; plumes from the blades' four forward pods when it brakes or turns, and from the inner pods, swung against the thrust, when it slides sideways or vertically (Q97) |

`ShipSpec.main_plume_scale` (new, default 1) sizes a hull's main plumes against the Starfury's. `ShipSpec.propulsion`
`gravitic` on a fighter or civilian ship now means its main nozzles draw no plume (`ThrusterVisuals.main_plumes`); it flies by
its own thrust numbers like any other. Both craft are catalogue civilians (`centauri`, `minbari`), `finalized` and parked in the ship
line-up, and `traffic_only` (Q97): out of `ShipCatalog.civilian_types`, so the scenarios made before them keep their seeded
hulls, and in the traffic of a scenario whose encounter pools list them (free flight: two of each). Both land in
Babylon 5's main docking bay (Q99, `docking: tunnel`): drawn for it only where pooled, the shuttle with its wings folded
110 degrees up from before the mouth until it is clear again (`wing_folds.json`, `StationTraffic`). The shuttle flies the `civilian` profile; the Flyer flies
`civilian_armed`: it runs first and turns on one pursuer it cannot shake (after 8 s, the pursuer no more than three times its
size, its own hull above half). The Flyer's bow pods open forward in modelled holes with dark insides (the inner pods' a
rounded rectangle). An `rcs[]` port may carry `radius` (m), the tag `retro` (it draws its pod's braking thrust in place of the
pod's own retro nozzle) and `vector` (`up_deg`, `down_deg`, `left_deg`, `right_deg`: how far its plume swings against the side
thrust asked). The Kestrel's wing-tip RCS moved to its
wing roots in the same change (Q93, table above).

Tests: `test_centauri_minbari_craft.py` and `test_ea_shuttles.py` (129 together at T58; the first has 79 since T97) and
`tests/integration/test_centauri_minbari_craft.gd` (6: import with the low set, flight, the Flyer's drive, blade pods and
vectored inner pods, its guns against a Starfury's and the shuttles' plumes and wing-root ports, in play and break-up, the
armed Flyer against a raider). Both in flight: `references/screenshots/M10-T58 Centauri shuttle and Minbari Flyer/stage2/`; how they look is (H).

```
.venv/bin/python3 -I tools/refview/compare.py references/Centauri_Shuttle.stl centauri_shuttle --length 36 --right=+y --up=+z --aft=+x
.venv/bin/python3 -I tools/refview/compare.py references/Minbari_Flyer_diplomat_transport_40m.stl minbari_flyer --length 40 --right=+y --up=+z --aft=+x
```

### Minbari Flyer: the rebuild (M10-T97, Q115)

The review of 2026-12-02 put T58's Flyer at 52 % against `docs/howto-faction-fighter.md`: its outlines passed, its parts did not
(the outer hulls built as a flat web, the inner hulls as 15 m pods, the inner fins as a strake, four waist pods of another
shape, one plain tube for two bulb-tipped rods). T97 rebuilt it by the fighters' recipe: the reference's shells measured into a
table, every part lofted from it and thinned, a section plane through every part, and a per-piece check.

**The table.** `tools/refview/minbari_flyer_measure.py` reads the reference's 49 shells into
`tools/procgen/parts/minbari_flyer_data.json` (16 lofts, 564 stations, 4 boxes; numbers only, credited in `docs/third-party.md`):
one of each mirrored pair and one petal of the twelve. A round shell is read as its reach round its centre, the others as half
breadths; the crossbar, a thin lens, along its chord (`"xf"`), or its flat faces fall between levels; the web across (its
trailing edge is notched, so a cut across z meets it twice); each waist shell as its upper lobe alone (two lobes joined by a
neck). `parts/minbari_flyer.py` lofts the table and thins it (`sky_serpent.lean`, T94: 1 cm, looser on the petals, tighter on
the fins, web, spindles, crossbar and rods): 28 336 triangles from 85 024 for the whole table, the sections within 0.023 of the
whole table's (the worst an inner hull's tail at z 37.4, a section 0.3 m across; the rest within 0.014). The burial volumes,
the collision boxes and the masses come from the whole table; the hull's 72.9 t is shared out by each shell's measured skin
(the fuselage and petals 19.5 t, the cap 0.3; a side's inner hull 5.3, outer hull 3.4, web 4.4, blade and thruster pods 4.6, waist pods
1.2, fin 1.4, spindle and rods 3.6; the crossbar 5.4), which moves the centre of mass 0.4 m aft of T58's (z 16.4).

**The detail checklist** (every component of the reference 0.3 m or more, by region; all 49 shells accounted for):

| Region | Component | Count | Size (x, y, z) and place | State |
|---|---|---|---|---|
| Bow | Nose cap: the cockpit window | 1 | 2.5 m across, z 0.7 to 1.9; its own part (`canopy`) in glossy tinted `canopy_glass` (blue-violet #2C3080, lighter #4856B4 towards the rim; the maintainer, 2026-12-02), no grid or pattern on it | built |
| Bow | Petals round the nose | 12 | 2.0 x 1.1 x 4.8 m each, z 1.6 to 6.4, every 30 degrees | built |
| Bow | Blades | 2 | 1.4 x 8.2 x 12.6 m at x ±8.35, z 1.0 to 13.5 | built |
| Bow | Thruster pods on the blades | 4 | 1.3 x 1.6 x 4.2 m at (±8.33, ±1.28), z 0 to 4.2 | built; the reference's shallow dimple in each front is the game's hole instead (0.34 m radius, 0.9 m deep; Q97) |
| Bow | Studs on the webs | 6 | 0.2 m, z 4.4 to 5.0 | built as boxes (under 0.3 m, not held to a score) |
| Middle | Fuselage | 1 | 6.1 m across, z 1.7 to 39.5 | built |
| Middle | Outer hulls | 2 | 5.7 x 3.0 x 29.6 m, z 1.7 to 31.3 | built; the front is the vectoring thruster's rounded rectangle (0.54 x 1.5 m, 0.5 m deep; Q97), cut at z 2.0 |
| Middle | Inner hulls, to the tail fork | 2 | 3.9 x 2.7 x 35.8 m, z 3.6 to 39.5 | built; the front is the gun's bore (0.9 x 1.2 m, 0.9 m deep; Q91, Q97), cut at z 3.8 |
| Middle | Webs | 2 | 6.1 x 0.4 x 27.0 m, z 3.0 to 29.9 | built |
| Aft | Waist pods | 4 | 1.3 x 1.2 x 5.8 m each at (±2.2, ±0.63), z 23.4 to 29.3 | built; the 0.2 m neck joining each side's two is waived (under 0.3 m; the pods all but touch there) |
| Aft | Inner fins | 2 | 0.9 x 3.4 x 11.1 m at x ±3.2, z 21.9 to 33.0 | built |
| Aft | Crossbar | 1 | 16.7 x 0.6 x 4.9 m, z 29.9 to 34.75 | built; see the waiver below |
| Aft | Spindles | 2 | 1.8 x 7.3 x 10.5 m at x ±8.33, z 29.5 to 40 | built, the tail glowing from z 37 (Q92) |
| Aft | Rods forward of each spindle | 4 | 0.47 m across and 4.7 m long at y 0.42; 0.39 m and 4.0 m at y -0.27 | built |
| Aft | Bulbs at the rods' tips | 4 | 0.66 m at z 25.2 to 25.9; 0.51 m at z 26.7 to 27.2 | built |
| Aft | Strut between a spindle's rods | 2 | 0.13 x 0.81 x 0.24 m at z 27.6 | built, mirrored; see the waiver below |

16 of 16 built. **Per-piece fill** (`tools/refview/piece_fill.py`, new: each reference shell 0.3 m or more is cut through its
middle across its longest side, and the filled section is compared inside the shell's own box): 42 of 43 at 0.96 or more
(T58's build: 11 of 43).

**Section planes** (`SECTION_PLANES` in `assets/minbari_flyer.py`, 77 cuts at 4 cm a pixel, 2 cm on the thin parts; a Python test
runs them and the silhouettes): fuselage 13 (lowest 0.983), inner hulls 10 (0.953), the tail fork 1 (0.989), outer hulls 9
(0.939), web 2 (0.927), blades 8 (0.948), thruster pods 7 (0.959), waist pods 5 (0.972), inner fins 4 (0.961), crossbar 5
(0.975), spindles 7 (0.952), rods and bulbs 6 (0.971). All 77 pass; T58's build passed 13 of the same 77.

**Waivers proposed** (the maintainer's to confirm):

1. **Crossbar, cuts along it.** The reference's crossbar shell is open (48 of its 168 edges have no partner face), so a y or z
   cut through it does not fill and scores 0.0 to 0.34 against any closed build. It is held to five cuts across it (x 0, 1.8,
   4.5, 6.0, 7.2: 0.975 to 0.984), the silhouettes and its piece check (1.000); no plane's window crosses it lengthwise.
2. **The port strut.** The reference offsets the 0.13 m strut between a spindle's rods the same way on both sides; the build
   mirrors the starboard one, so the port one sits 0.18 m off and its piece check reads 0.0 (starboard 0.972).
3. **The forward holes.** The first metre behind each gun bore, thruster hole and vectoring mouth is the game's (Q91, Q97), where
   the reference has a blunt front with a shallow dimple; the planes start behind the holes' floors.
4. **Texel 4.8 cm** against the small craft's 4 cm: the true hull has two thirds more skin than T58's on the same 2 048 px
   atlas (Q38's budget); the test's bound for the Flyer is 5 cm.

**Kept.** Pattern P1 (Q90) on the new parts: the body's grey, the violet cores (#7A3CB6) in blue outlines, lines only on the
fuselage, the inner hulls (following each as it curves) and the crossbar, the blades' and spindles' bright blue outer faces,
hexagons everywhere; the inner fins wear the body's bands. The guns' modelled bores with the hardpoint at the mouth (Q91), the
gravitic glow and the blades' forward thrusters (Q92), the vectoring thrusters' limits (85, 85, 80, 20 degrees; their plumes
clear the hull at every limit) and holes (Q97), Babylon 5's bay clearance (Q99, `test_ea_craft_bay_clearance.py`), the ShipSpec,
the catalogue and the low texture set. Sheets: `references/screenshots/M10-T97 civilian rebuild/minbari_flyer/`.

```
.venv/bin/python3 -I tools/refview/minbari_flyer_measure.py
.venv/bin/python3 -I tools/refview/piece_fill.py references/Minbari_Flyer_diplomat_transport_40m.stl minbari_flyer --length 40 --right=+y --up=+z --aft=+x
```

### Centauri shuttle: the rebuild (M10-T97, Q115)

The first build (T58) drew the shuttle from a handful of stations: silhouettes 0.958 / 0.959 / 0.926, 3 of 27 section planes at
0.90, 3 774 triangles against the reference's 88 179. T97 rebuilds it to the fighter recipe (`docs/howto-faction-fighter.md`).
The maintainer approved the rebuild on 2026-12-03: its look, its waivers (below) and the lower bay clearance against Q99's.

**Measured, then built.** `tools/refview/centauri_shuttle_measure.py` reads `references/Centauri_Shuttle.stl` (mapping
`+y, +z, +x`, 36 m) into `tools/procgen/parts/centauri_shuttle_data.json`: numbers only, no triangle copied. The table keeps the STL's licence
(CC BY-NC-SA 4.0, Q118): the script writes its `"_licence"` key, and `docs/third-party.md` credits it ("Reference-derived data").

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
- All six throats glow (the reference has six nozzles; the plumes still come from the two main ones).
- The atlas texel is 4.97 cm, so `CentauriShuttleTests.TEXEL_MAX` in `test_centauri_minbari_craft.py` is 0.05 (as the Flyer's).

Sheets: `references/screenshots/M10-T97 civilian rebuild/centauri_shuttle/` (`compare_visual/compare_visual.png`,
`section_planes.png`, `piece_fill.png`, `before_after_look.png`, `folded_wings.png`).

```
.venv/bin/python3 -I tools/refview/centauri_shuttle_measure.py
```

### EA shuttle: the rebuild (M10-T97, Q115)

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

**The mesh** (`parts/ea_shuttle.py`) builds every stack and thins it (T94, `slabs.lean`: 3 cm, 1 cm on a pipe or a rail under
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
skin; the style module is untouched. The reaction drive's two plumes, now out of the measured engine panels (radius 1.22 m), the
braking ports on the nose's face, the six cosmetic RCS ports a side, the running lights, the hatch's docking port (z 37.24), the
three chunks, the ShipSpec, the catalogue entry and its size on the catalogue page (38.0 x 18.8 x 10.7 m).

**Changed.**
- The pilot's eye sits behind the hood's measured window, (0, 2.38, 5.9) in the authored frame (0.39 m lower and 0.58 m further
  forward than T57's in the body frame); `test_cockpit_views.py` passes.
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

### Kestrel: the rebuild (M10-T97, Q115)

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
docking port. The Hyperion's Kestrel pose (`SHUTTLE_POSES` in `parts/ea_hyperion.py`) is re-measured on the new hull: 23.3 m across
and 19.5 m tall folded; the Asimov's bay berth and T70's clearances pass unchanged.

**Changed.**
- The pieces are named for the table (`body`, `spine`, `intake_r`, `wing_r`, `tail`, `engine_c`, `engine_r`, `vanes`).
- The windshield's glass is its three panes only (0.66 m²): a forward-facing canopy face ahead of z 2.95 sunk more than 2 cm inside
  its section's convex outline (`_sunk`, `PANE_DEPTH_M`); the solid front, the frames and the posts are hull grey, as on the
  reference (T57 and the first rebuild glazed the whole slope). The eye stays at (0, 0.85, 3.2); `test_cockpit_views.py` passes.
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

### Panama: the rebuild (M10-T97, Q123, Q130)

T51's build (resized by T71) modelled the hull at 180 m as a wedge mirrored top to bottom: silhouettes 0.982 / 0.983 / 0.972, 7 of
the 64 section planes below at 0.90 (2 of the baseline's 24 plain, 18 by outline), 11 of the reference's pieces filled (of 70 in the
baseline's count), 3 862 triangles. T97 rebuilds it to the **capital recipe** (`docs/howto-capital-ship.md`): Q123 puts every big
hull on it, and the Panama is a 122 m cruiser by its budget (Q38, "Which class" in `docs/assets-capital.md`), as the Saturns are
(Q129). It stays on the civilian pipeline (`build_craft`): the recipe's steps for guns, turrets and capital damage do not apply.

**Measured, then built.** `tools/refview/ea_panama_measure.py` reads `references/EA Panama class.STL` (mapping `-x, +z, +y`, 121.6
m) into `tools/procgen/parts/ea_panama_data.json` with the crew shuttle's readers: numbers only, no triangle copied. The table keeps
the STL's licence (CC BY-NC-SA 4.0, Q118; `docs/third-party.md`, the Thingiverse link pending). The reference is 96 shells of 0.3 m
or more (331 slabs, 6 784 corners). The hull is lopsided, so every shell is measured where it sits (side `a`), nothing mirrored. The
hold is a hollow sleeve with two end walls set into it and the fore body runs forward inside it; the walls and two sets of three
crossed vanes are bare planes in the reference, each given 0.1 m of thickness (on the walls, inward; the fore set 0.06 m, as it passes
through a 0.17 m brace whose sides a thicker vane would z-fight). The tube's nose stands 0.17 m clear of its socket in the fore body
in the reference, a loose part in the game: its part inside the socket is grown 0.2 m to the socket's wall (`_seated`). One engine
rail reads 0.938 against its own shell.

**The mesh** (`parts/ea_panama.py`) builds every stack, thins it (T94: 1 cm) and redraws each flat side; faces shut inside another
shell (the fore body inside the sleeve, the sleeve's inner walls between its end walls) are left out of the drawn mesh (Q125).
9 944 triangles drawn of the cruiser's 60 000 (16 516 for the whole table). Texel 4.5 cm on the 4 096 px atlas (T51: 3.5 cm, with
faces sharing texels), atlas fill 0.68. Mass (828 400.8 kg, T71's) is shared out by measured skin. The hit volumes: the hold and the
fore body in runs and strips that step down to starboard, the spine in runs, a capsule round each bell and a box round its mouth,
boxes round the rest; 90 against 49. The six lamp posts (T51's aerials, 17 cm thick) have none, as in T51, so the hull still fits
Babylon 5's bay lying level (Q122). 19 pieces in T51's four chunks (`bow`, `hold_fore`, `hold_aft`, `stern`); the posts are
`aerials_fore` and `aerials_aft`.

**Paint (Q130, `styles/ea_work_ships.py`, `dress_panama`).** To the show's stills (`references/show/m10/ea_panama/`):
- a pale quilted roof (#CFC6B0) in square plates, a larger, higher-contrast checker of cream, grey (#9C978E) and brown (#7E6A57)
  squares over it, darker under the keel (#70675D, #4A423B);
- the pattern's size (squares, plates, panel grid, lines) from the **middle tier** for 50-300 m hulls (`styles/pattern_tiers.py`,
  `MID_HULL`, between a fighter's and a capital's): the first repaint's 3.4 x 2.6 m squares read too large, and the maintainer chose
  a third of them (1.13 x 0.87 m squares, 0.87 m panels, 0.13 m lines) over a half and a quarter (2026-12-03, `pattern_sizes.png`);
- a darker grey-brown belly and sides (#5E554D), dark charcoal-brown edge tubes and tanks (#2F2A27), orange-tan stern domes (#B9814A);
- the **accent**: a 0.8 m stripe along the crest of the hold's rounded starboard edge, the hold's front and aft rims (the frame
  round each end) and a ring round the tube's end where it enters the hold (the Vancori and 11719 stills), and pairs of rings round
  the edge tubes (every 7.5 m), in the show's red (#B3241E) in the atlas. The game repaints it per ship as the Asimov's bands (Q86): the manifest's `band_tint` (red,
  blue, green, teal, amber; `PANAMA_LIVERIES`) draws through `BandTintMaterial`, and `Ship.apply_band_livery` picks the colour from
  the ship's name (`BandTintMaterial.variant`; no names list, so the name's hash, and no name the red). A renamed pooled hull
  repaints (`ShipPool`);
- **red corner lamps**: the six thin posts at the hold's corners (two on the port edge tubes and one on the starboard edge, at each
  end) carry a red running light at their tips (`nav_lights.corners`, read by `Hardpoints` and drawn by `NavLights` after the three
  markers);
- the lit rows along the port face and on each side of the bow spine, the throats' warm glow, kept from T51.

**Scores** (`tools/procgen/tests/test_ea_panama_recipe.py`; "before" is the T51/T71 build on the same planes):

| Check | Before | After |
|---|---|---|
| Silhouettes top / side / front | 0.982 / 0.983 / 0.972 | 0.999 / 0.999 / 0.997 |
| L / W / H against the reference | 1.000 / 0.999 / 1.006 | 1.000 / 1.000 / 1.000 |
| Section planes at 0.90 (`PANAMA_SECTION_PLANES`, 56 plain, 8 closed) | 7 of 64 | 64 of 64; each the same against the unthinned table |
| Baseline's 24 planes plain / closed | 2 / - | 20 / 24 |
| Per-piece fill (96 shells of 0.3 m+): the best of plain, filled and outline | 11 | 90; the 6 others are the bare vanes (waiver) |
| Triangles drawn | 3 862 | 9 944 |
| Texel | 3.5 cm | 4.5 cm |
| Hit volumes | 49 | 90 |
| One hull / flicker / bleed (LOD0; no authored LOD1 or far mesh on a civilian craft) | - | none / none / none |

Eight planes read the reference CLOSED (each shell's gaps filled): the two bells' mouths (the reference's bells are open shells,
0.55 plain) and the long profile and plan cuts (its fore body and sleeve are open shells, 0.59 to 0.85 plain). Closed, all read
0.995 or better.

**Proposed waivers** (for the maintainer):
- Piece fill 90 of 96: the six bare vanes have no thickness in the reference, so a cut along one reads nothing to fill.
- One engine rail measured at 0.938 against its own shell.
- No world-detail tile: at 4.5 cm a texel the atlas holds the plates and checker sharply, under the fighter recipe's 5 cm; the tile
  is for hulls whose texel runs to decimetres.

**Kept:** the ShipSpec, the loadout (185 points, unarmed), the catalogue entry (121.6 x 30.3 x 19.9 m), the four chunks, the cargo
lock on the port plate (`port_lock`), the Babylon 5 bay fit, free flight, the eye in the bow spine's nose.

Sheets: `references/screenshots/M10-T97 civilian rebuild/ea_panama/`.

```
.venv/bin/python3 -I tools/refview/ea_panama_measure.py
```

### Skylark: the rebuild (M10-T97)

T13's build modelled the Skylark from the design references in lathes, lofts and prisms: silhouettes 0.979 / 0.980 / 0.956, 12 of the
baseline's 24 section planes plain (18 by outline), 81 of the reference's 332 pieces filled, 26 052 triangles. T97 rebuilds it from
`references/EA_Skylark_transport.stl` on the **fighter recipe** (`docs/howto-faction-fighter.md`), as the crew shuttle and the Kestrel:
at 60 m it is a small craft by its budget (Q38: 30 000 triangles, one 2 048 px atlas), not a cruiser like the Panama, and it has no
guns, decks or capital damage for the capital recipe's steps to serve. It stays on the civilian pipeline.

**Measured, then built.** `tools/refview/skylark_measure.py` reads the STL (mapping `-x, +z, +y`, 60 m) into
`tools/procgen/parts/skylark_data.json` with the crew shuttle's readers: numbers only, no triangle copied. The table keeps the STL's
licence (CC BY-NC-SA 4.0, Q118; `docs/third-party.md`, the Thingiverse link pending). 174 shells (29 centre, 123 starboard of a
mirrored pair, 22 lone), 770 slabs, 18 407 corners:
- the reference is mirrored only to within a few centimetres, so a port twin is built as its starboard twin's mirror image and a
  centre shell from its starboard half;
- many of its parts were placed twice, 0.07 to 0.16 m apart (the body, the aft face's blocks and plates, the cone's neck vanes):
  each pair is one shell, stretched to cover both, so the copies cannot z-fight;
- round shells (the drum, cone, collar) are read ray by ray about their axis, the nacelles cut into body, intake and pods;
- left out: a flat disc on the port intake's floor and the pods' end caps, which have no solid to read;
- the capsule, the bridge and a few nose and spine fittings are built where they sit (lone): the bridge's slot keeps the capsule
  from halving, and the fittings stand up to 3 cm off the centre plane. One small bar on the port pylon has its starboard copy
  fused into the outer claw, so it is measured from port and built as a pair.

**The mesh** (`parts/skylark.py`) builds every stack, thins it (T94: 3 cm; the side tanks 2.5 cm and dumbbells 2 cm, the body 3.5 cm, the capsule 4 cm, the
dorsal fin 6 cm, the nacelles and intakes 8 cm but 4.5 cm under the pods; as far as each part's cuts and volume allow), closes up
every edge under 2 cm the thinning leaves (`welded`) and redraws each flat side; faces shut inside another shell (inside the hollow body and dorsal fin, under the collar and tanks) are left out of the
drawn mesh (Q125). The bands are cut into the capsule and tanks at their painted edges, and the olive patches' edges into the body's upper skin
(painted face by face, the long faces broke them into a sawtooth). Two nose struts lie face to face on their
vanes and are set 3 cm apart (`coplanar.separate_pieces`). 23 121 triangles of the small craft's 30 000 (29 605 before the
reduction pass). Texel 4.4 cm on the 2 048
px atlas, fill 0.68: each shell is charted the cheapest of four ways (by its flat sides, by 26 or 6 directions, or unrolled about
its axis). Mass (1 771 t, T13's) is shared out by measured skin. Hit volumes: a capsule round the capsule's barrel with boxes for
its neck and spine, the body in five bands across its diamond, a capsule along each nacelle with a box at each end, boxes round
the rest; 139 against 44. The turret seat is 3 cm above the lowest hull under the base's rim: (0, 2.724, 37.5).

**Kept:** T13's paint (the sand plating, olive patches on the ridge's flanks and the side faces, the capsule's and tanks' red-orange
bands, dark bells and ribs, the warm throats), the seam layout's piece names (`layouts.skylark`), the ShipSpec, the catalogue
entry (60.0 x 40.2 x 10.3 m), the four chunks, the hardpoints (the axis measured off the recesses: (±13.026, -0.259)), Babylon
5's bay fit, free flight and the cockpit view. The pattern's size is the current one; the `MID_HULL` tier is on the comparison
sheet for the maintainer to choose.

**Scores** (`tools/procgen/tests/test_skylark_recipe.py`; "before" is T13's build on the same planes):

| Check | Before | After |
|---|---|---|
| Silhouettes top / side / front | 0.979 / 0.980 / 0.956 | 0.991 / 0.993 / 0.987 |
| L / W / H against the reference | 1.001 / 1.000 / 0.998 | 1.000 / 1.000 / 0.999 |
| Section planes at 0.90 (`SKYLARK_SECTION_PLANES`, 52: 41 plain, 8 closed, 3 closed + outline) | 30 of 52 | 52 of 52, the worst 0.918 (the front bar); each within 0.07 of the unthinned table |
| Baseline's 24 planes plain / outline | 12 / 18 | 22 / 24 |
| Per-piece fill (332 shells of 0.3 m+): the best of plain, filled and outline | 81 | 296; the 36 others no worse than the reference's own mirror image |
| Triangles drawn | 26 052 | 23 121 |
| Texel | 5.2 cm | 4.4 cm |
| Hit volumes | 44 | 139 |
| One hull / flicker / bleed (LOD0) | - | none / none / none |

The reference's spine plates, collar, dorsal fin and bells are open shells, read CLOSED (the collar's front and the fin also by
outline). Its body is open between z 41.3 and 42.3, where any cut fills whole rows (T13's build read 0.60 there, this one 0.61), so
the body's middle cut is at z 43.

**Proposed waivers** (for the maintainer):
- Piece fill 296 of 332: the other 36 are port copies up to 0.12 m off their starboard twins (the inner claw 0.51, its pylon bars) and
  small centre parts 3 cm off the centre plane; each fills as well as the reference's own starboard twin turned over (within 0.04).
- Silhouettes 0.99 rather than the crew shuttle's 0.999: the port copies' offsets and the pods' end caps left out.
- The mesh is mirror-symmetric except the lone pieces; the visible surface's centroid sits 2.6 mm off the centre plane.

Sheets: `references/screenshots/M10-T97 civilian rebuild/skylark_transport/`.

```
.venv/bin/python3 -I tools/refview/skylark_measure.py
```
### Brezebel: the rebuild (M10-T97)

T15's build modelled the Brezebel's fittings from the design references in lofts and boxes: silhouettes 0.965 / 0.983 / 0.970,
47 of the 72 section planes below at 0.90, 145 of the reference's 565 pieces filled, 16 810 triangles. T97 rebuilds the fittings
from `references/Centauri_Brezebel_Transport.stl` on the **fighter recipe** (`docs/howto-faction-fighter.md`): at 60 m it is a small
craft (Q38: 30 000 triangles, one 2 048 px atlas). The lens hull (the bow and the two arms) stays T15's analytic ellipse law, which
already scores 0.97 or better; the paint is unchanged.

**Measured, then built.** `tools/refview/centauri_brezebel_measure.py` (about 4 minutes) reads the STL (mapping `+y, +z, +x`,
60 m) into `tools/procgen/parts/centauri_brezebel_data.json` with the crew shuttle's readers: numbers only, no triangle copied.
The table keeps the STL's licence (CC BY-NC-SA 4.0, Q118; `docs/third-party.md`, the Thingiverse link pending). 298 shells of
0.3 m or more (32 centre, 266 starboard of a mirrored pair), 477 slabs; 24 smaller shells are left out.
- **The reference is lopsided** (the port fins sit 0.44 m off the starboard ones' mirror image, the dorsal fitting 0.2 m off
  centre, some bay fittings paired only loosely): each pair is built at the mean of its two and mirrored, and the hull is scored
  against the reference moved the same way (`symmetrised`; the Kestrel's `centred` precedent). Needs the maintainer's waiver.
- Each shell gets its cheapest form that still reads as the reference: the whole stack, the stack thinned at a tolerance, or a
  few straight slabs cut where its section changes, scored by its own cuts (0.92; named parts 0.95, the drum 0.975, the upper
  fin 0.96 with an extra cut through its hook top), within a triangle share of its own (a fifth of the reference's). A shell
  no form gives back at its bar (the C-coils, the bent pipes) gets half of that share: its best costs more than it shows. The
  bay block is kept whole (its pocket).
- Faces buried in the lens or a big part (a face's middle and two of its corners inside) stay in the part mesh as `hidden_`
  faces, so shells stay closed for the cuts, and are left out of the drawn mesh.
- Fittings laid face to face in the reference (the bay's stacked panels) are set 3 cm apart (`core/coplanar.separate_pieces`);
  the centre pieces stay put, so the hull stays mirror symmetric.
- Each shell's flat sides are redrawn in the fewest triangles (`flat_fill.redraw`) and its needle edges under 2 cm closed up
  (`welded`, the Skylark's step), which took the drawn mesh from 27 440 to 21 190 triangles with the same scores.
- The lens hull is drawn coarser than T15's (32 points round a section, 17 across an arm, a station every 6 m along it, 18 round
  the bow), still 0.97 against the reference; the retro sits on the bow's drawn rim and the bow's hit boxes break on its stations.
- The lens's hard edges and fan points (the nozzle throat, the bow's crest) shade flat (`core/bleed.split_hard_corners`).
- On the fins and fairings, slabs whose outlines differ by 6 cm or less are made to meet (`_seamless`): the thinned stack's
  millimetre ledges between them caught the light as streaks across those broad faces (review of 2026-12-04).

**Pieces** (`tools/procgen/parts/brezebel.py`): `dorsal` (the fitting, the turret ring) with `windows` (five panes on its raked
face, 0.44 m wide to clear the reference's mullions), `bay` and `bay_r`/`bay_l` (the engine bay's fittings), `engine` (the drum
and its nozzle, which glows), `rim` and `rim_r`/`rim_l` (the bow rim's ports), and on each arm `rail`, `fairing`, `fin_top`, `fin_bot`.

**Detail checklist** (pinned in `test_centauri_brezebel_recipe.py`): the dorsal fitting with its window row and side rails; in the
bay 194 shells: the bay block and its pocket, the drum with its bore and ribs, six RCS blocks a side (three up, three down), each
with its nozzle plate and C-coil, the coil springs, grilles and pipes; on each arm 86 shells along the inboard rail, the fairing,
the two hooked fins with their lamps; 10 rim fittings a side. RCS ports fire from the blocks' nozzle plates; every port, retro and
main sits on the skin and fires clear of it (T108's audit).

**As built:** silhouettes 0.969 / 0.984 / 0.970 against the raw STL, L/W/H 1.000 / 1.000 / 1.003; 71 of 72 section planes at 0.90
against the moved reference, the upper fin's hook top 0.94 to 0.97 between y 11.6 and 12.29 (T15's 0.94 to 0.98; a cut at
y 12.3 runs through the hook tip's corners and reads a slab seam as open); 503 of 565 pieces filled; 18 630 drawn triangles
(T15's build: 16 810); 0.063 m a texel on the 2 048 px atlas (the test's ceiling rises from 0.06 to 0.065: far more skin on the same atlas). One hull,
no flicker, no bleed (`hull_gates`).

**Waivers** (review of 2026-12-04): the symmetrised build (above); `tip` at z 59.7, 0.03 (past the arm's tip face the game's
main nozzle stands in for the reference's cone, T15's design); 62 small pieces under 0.90, none under 0.75 (the rim ports' round
mouths, the C-coils and coil springs, the drum's ribs, fin lamps and grille vanes); the texel ceiling.
### Narn transport: the rebuild (M10-T97)

T14's build modelled the Narn transport from the design references and the STL's measured stations in lofts, prisms and sweeps:
silhouettes 0.991 / 0.985 / 0.974, 56 of the 94 section planes below at 0.90, 15 of the reference's 18 pieces filled (the canopy
hood 0.64, the plates beside the bar 0.21), 5 692 triangles. T97 rebuilds it from `references/Narn_Transport.stl` on the **fighter
recipe** (`docs/howto-faction-fighter.md`): at 70 m it is a small craft (Q38: 30 000 triangles, one 2 048 px atlas), like the
Skylark and the Brezebel at 60 m, not a cruiser like the 80 m Bokmai; it has no decks or capital damage for the capital recipe.

**Measured, then built.** `tools/refview/narn_transport_measure.py` reads the STL (mapping `+y, +z, +x`, 70 m) into
`tools/procgen/parts/narn_transport_data.json` with the crew shuttle's readers: numbers only, no triangle copied. The table keeps
the STL's licence (CC BY-NC-SA 4.0, Q118; `docs/third-party.md`, the link pending). The reference is 18 flat-sided shells, 12 measured
(94 slabs, 1 266 corners): six centre shells (crescent, cockpit, canopy hood, dorsal block, bar, cargo box) from their starboard
halves, and the starboard one of each pair (fin, plate, tower, three vanes).
- **The reference is not mirrored to the centimetre**: the canopy hood and the bar sit 0.11 to 0.14 m to starboard, the box 0.08 m
  to port, the two plates 0.21 m off each other's mirror image, and the crescent's two halves differ (the notch's corners by up to
  2.3 m in where the vertices sit, the same outline). Each centre shell is moved onto the centre plane and each pair to its mean
  (`symmetrised`), and the build is scored against the reference so moved (the Brezebel's precedent). Needs the maintainer's waiver.

**The mesh** (`tools/procgen/parts/narn_transport.py`) builds every stack, thins it (T94: 1 cm; the fin 4 mm, where 1 cm cost a point
on its thin profile; the bent vanes 6 cm, their cuts 0.96 or better) and redraws each flat side, and again region by painted
region after the paint's edges are cut in. The crescent is cut at x 13.2 and z 15 into its centre (the
cockpit chunk) and two halves with their prongs (the wing chunks). Faces shut inside another shell (the hood inside the cockpit's
hump, the bar inside the dorsal block, the vanes' feet in the tower) stay in the part mesh for the cuts and are left out of the
drawn mesh. The bells' fan points shade flat (`core/bleed.split_hard_corners`). Mass (944 t, T14's) is kept, shared by piece.

**Paint kept, cut into the geometry.** T14's scheme is unchanged: the red band (z 18.5 to 22.5, x 14.4 to 20.0) on each half's top,
the grey box with its green panel (z 41 to 61, y -6.5 to 2.5) and the 1.2 m yellow-black checkers (z 35.2 to 40 and 61.4 to 66.2,
y -8.3 to -7.1), the dark vanes and grille slots, the glass on the hood. Each painted edge is now a cut in the faces rather than
T14's painted facets, so the face-based paint tests see it; the hood's visible faces are all glass, so the cockpit's sunk floor
round it (y -0.16) carries the `canopy_frame`.

**Detail checklist** (pinned in `test_narn_transport_recipe.py`): the crescent with its notch, prongs and rim bevel; the cockpit
block in the notch with the hood on its sunk top; the dorsal block, the bar aft of it and the two plates beside its end; on each flank
the fin, the tower with its slotted crown and three bent vanes, the bell on its aft face; the box with its wedge front, the rear
chamfer, the aft cut and the two grilles (five slots each) on its top. Every port sits on the skin and fires clear (T108's audit):
the retros on the middle vane's front (±15.0, 5.0, 35.69, on the thinned vane; T14's were 6 cm inside it), the mains in the bells' mouths (exit z 44.72), the 14 RCS
ports on the prong tips, fin tips and box's aft corners. The cockpit eye moves to (0, 0.7, 10.4), inside the hood under the
cockpit's roof (at T14's y 1.2 the roof, 0.45 m above, filled the top of the view), 1.1 m behind the hood's glass front.

**Kept:** the paint (above), the seam layout (`layouts.narn`), the ShipSpec (mass, inertia), the four chunks, the hardpoints'
contract, the turret seats on the crowns, the catalogue entry (70.0 x 46.0 m; the height reads 18.1 for 18.0: the measured crowns and box floor sit 3 cm further out).

**Scores** (`tools/procgen/tests/test_narn_transport_recipe.py`; "before" is T14's build on the same planes):

| Check | Before | After |
|---|---|---|
| Silhouettes top / side / front (raw STL) | 0.991 / 0.985 / 0.974 | 0.997 / 0.997 / 0.991 |
| L / W / H against the reference | 1.000 / 1.000 / 0.997 | 1.000 / 1.000 / 1.000 |
| Section planes at 0.90 (`SECTION_PLANES`, 94; extra cuts at the fins' and vanes' thin profiles, the crown, the grilles) | 56 of 94 | 94 of 94 (lowest 0.94, the grilles); each within 0.05 of the unthinned table (the vanes 0.041 lower) |
| Per-piece fill (18 shells of 0.3 m+) | 15 | 18 (lowest 0.97) |
| Triangles drawn | 5 692 | 3 534 (the bells 24 sides, 3 steps; 9 774 before the reduction pass) |
| Texel, atlas fill | 7.1 cm, 0.66 | 7.4 cm, 0.70 |
| Hit volumes | | 88 (every visible sample inside, mirror symmetric) |
| One hull / flicker / bleed (LOD0) | - | none / none / none |

**Proposed waivers** (for the maintainer):
- The symmetrised reference (above).
- The texel, 7.4 cm against the recipe's 5 cm: about 8 800 m² of drawn skin (the crescent 3 300, the box 3 400) on one 2 048 px atlas;
  the test's 8 cm ceiling stands.
- The triangles stay an eighth of the budget: the reference has no more detail to spend them on (flat-sided shells, no greebles),
  and the reduction pass (maintainer, 2026-12-04) took out what the thresholds did not need.

Sheets: `references/screenshots/M10-T97 civilian rebuild/narn_transport/`.

```
.venv/bin/python3 -I tools/refview/narn_transport_measure.py
```

### Bokmai: the rebuild (M10-T97, Q128, Q130, Q131)

T22's build drew the Bokmai from the design references in lofts and lathes: silhouettes 0.966 / 0.977 / 0.954, 18 of the
baseline's 24 section planes at 0.90, 18 of the reference's 62 pieces filled. T97 rebuilds it from
`references/Brakiri_Bokmai_transport_80m.STL` on the **capital recipe's numbers** (`docs/howto-capital-ship.md`): at 80 m it is a
cruiser (Q38: 60 000 triangles and 56 MB of textures, counted with its three pods aboard). The Bokmai never appeared on screen, so the STL is the only shape reference and
the paint follows the Avioki (Q128).

**Measured, then built.** `tools/refview/brakiri_bokmai_measure.py` reads the STL (mapping `+x, +z, -y`, 80 m) into
`tools/procgen/parts/brakiri_bokmai_data.json`: numbers only, no triangle copied; the table keeps the STL's licence (CC BY-NC-SA
4.0, Q118; `docs/third-party.md`). 15 frame parts as 681 rings (each cut read round at even angles: the bow up y, the crown, keel,
spine, cup and pod body along z, the web, arm, strut, post, engine, lips and fins along their own lines) and 18 shells as stacks
of slabs (the flank insets, the fin panels, the pod's sleeve, straps, side plates, lugs, top, saddles and rails). Starboard parts
only; the build mirrors them. The centre-line rings are rebuilt from their starboard half and its mirror (the cuts were read
round points a hair off the centre line), so the hull is mirror symmetric.
- Each frame part is a closed loft through its rings, thinned where its neighbours predict a ring within 8 cm (the upper fins 5 cm,
  the domes, retros, insets and panels 1 cm) and a ring's point within 4 cm (not the engine, cup and lips, which share their
  points), each part as far as its section cuts still read 0.91 of the reference's (the reduction pass, 2026-12-04), shaded flat across its hard corners (`core/bleed.split_hard_corners`, charted first so the split keeps the loft's charts).
- The open sheets of the STL (the insets, the fin panels) are thickened 0.15 m into plates before they are measured, so their
  cuts read closed.
- The engine is one loft through the nacelle's rings and back through its cup's, the cup's faces dark and the neck's band
  yellow; the cup opens aft of z 78.3 into two lips (`lip_top`, `lip_bot`) lofted on from the nacelle's last ring (no slit). The
  dome sits in the cup.
- Faces another piece buries whole (the centre 2 cm deep, every corner 5 mm) are left out of the drawn mesh (`brakiri.drawn`);
  the pieces the sections and burial volumes are taken from stay whole.
- Faces laid on each other where the reference's parts share a surface (crown on spine, keel on the webs, the lips on the
  nacelle) are set 3 cm apart (`core/coplanar.separate_meshes`); a centre piece's move is mirrored to both sides.

**Nozzles at the skin (T108).** The retro moved from the nacelle's front (its rim started 0.76 m inside the hull, and the arm
stood in its plume 31 m ahead) to the nacelle's outboard shoulder at (±14.8, 2.09): a 0.6 m bell whose mouth stands 5 cm proud of
the skin, the one spot whose way forward is clear of the arm and pods. The fin-tip RCS ports stand 5 cm off the tips. Every port,
retro and main sits on the skin and fires clear of it for 30 m (`test_brakiri_bokmai_recipe.py`).

**Paint (Q130 item 4, the Avioki's look).** A warmer olive (`#5F6B46`, dark `#3D4530`), fine mottled matte plating (1.2 m panels,
a 3 m mottle at 25 %, a 12 % plate-to-plate tint, speckle and light wear, roughness 0.7), tiny lit windows in eight groups where the Avioki shows them, never
mirrored (`WINDOW_GROUPS`: a big irregular cluster on the hoop's starboard front, a smaller one at its port root, a broken line
along the spine's port side, columns down the starboard upper fin and the port lower fin, a few on a strut, an arm and the port
upper fin; none on the pods), each light a 25 cm square on the skin, single or paired, with gaps of 0.75 m or more, two yellow bands across each fin short of its tip (1.4 m and 2.45 m in, 0.55 m wide; no solid caps,
no sawtooth), no dark bow blocks. The bands round the necks stay. The pods stay pale putty green (`#ABAE9A`) in plain paint (the
plates without the hull's mottle or blotches), the frame's olive (`#5F6B46`) on their straps and raised parts, and carry no
windows: they are cargo containers (the maintainer, 2026-12-04, in place of this item's olive pods).

**The cargo pods (Q131 item 5).** Every pod, mounted, carried or shed, draws with its own texture set: `MeshAssets.chunk_mesh`
takes the manifest's `pod` mesh entry for its file (before T97 it drew with the hull's materials, so its faces read the hull's
atlas and looked camouflaged). The three pods come off the ship like the Saturns' cargo blocks: `hardpoints.json`
`cargo_pods[]` gives each its mount, `slide` (+z, aft) and `slide_m` (how far it slides back along the spindle until its front
end is 1 m clear of the spindle's end). `FreighterCargo` takes them as cargo blocks, innermost first (`pod_fwd`, `pod_mid`,
`pod_aft`); `CargoFerryPlan` slides each straight off the spindle and hands it to a cargo pod past the stern; unloading takes the
outermost first, loading the innermost first (first in, last out). Every pod is taken at the same spot past the stern, so they
are carried one after another, but the convoy goes out in one wave: each later pod's cargo pod waits at its own spot 30 m beside
its way in (`CargoFerryPlan.WAIT_ASIDE_M`, a side each in turn) while the pod before is carried off. Unloading takes about
3 min 31 s and loading 2 min 24 s (`CargoLoadTime`, the pods' own clock; a Saturn 3 3 min 21 s and 1 min 46 s). The hull stays drawn while its pods come and go
(`CargoPods.set_drawn`, `set_count`). The pod is its own model: the rounded body, the sleeve round the spindle, two yellow
straps, the side plates with their lugs, the top plate and saddles, and the corner rails cut to the pod's length.

**Pieces** (`tools/procgen/parts/brakiri.py`): `bow`, `crown`, `keel`, `spine`, `spindle`; on each side `web`, `arm`, `strut`,
`post`, `nacelle` (with its cup), `hood` (the lips), `dome`, `retro`, `fin_top`, `fin_bot`, two `fin_panel`s and the `inset`.

**Detail checklist** (pinned in `test_brakiri_bokmai_recipe.py`): the bow blade with its crown and keel and the flank insets
(the turrets' seats, (±2.035, 8.45, 6.58)); the spine to the fork; the webs from the keel into the arms; the arms, fork struts and
posts; the joints, necks with their bands, nacelles with open cups, lips and domes; the upper fins with two raised panels a
face, the lower fins; the spindle with its drum; the pod's body 17.81 x 11.74 x 13.32 m with its sleeve, straps, side plates,
lugs, top plate, saddles and rails.

**As built:** silhouettes 0.969 / 0.985 / 0.973 against the raw STL with the three pods mounted (`compare.py`), L/W/H 1.000 / 1.000 / 0.999; 100 of 100 section planes
through every part at 0.90 (`SECTION_PLANES`, 21 groups) and 24 of the baseline's 24, the lowest 0.911; 50 of 62 pieces
filled; 34 043 triangles with three pods aboard against the cruiser's 60 000 (the hull 24 635, was 9 284, 44 218 before the
reduction pass; each pod 3 136, was 4 352); 53.7 MB of textures
with the detail tile against 56 (the low set 15.4 against 16): 0.035 m a texel on the hull's 3 840 px atlas, the pod 0.066 m on
its 1 024 px one, the turret 0.014 m on 512 px. One hull, no flicker, no bleed (`hull_gates`).

**Waivers wanted** (not yet the maintainer's): the 12 unfilled pieces are the rails and couplers, which run across all three
pods in the reference but are cut to each pod here so a pod comes off whole; the first lip stations bridge the cup's inner
corner by about 0.15 m; the retro moved off the nacelle's front to its shoulder.

## Styles

Four styles, each a `Style` with the required roles plus extras and the faction's texture pack (M5-T27): plating, seams,
wear and the lit roles, at a fighter's scale, scaled to each hull's texel. Hex values are sRGB from the design references;
`styles/raider.py`'s `_lin` converts them to the linear albedo the styles store.

**`ea_civilian`** (the Saturns; the Skylark overrides the plating in its variant data).

| Role | sRGB | Where |
|---|---|---|
| `hull` | #A4A7AA | plating: disc, truss, drums, arms, rails, engine section, junction modules |
| `hull_panel` | #8A8D90, patches #72757A | pods |
| `hull_dark` | #4F5256 | recesses, pod end frames and ribs |
| `stripe` | #A8322C | the red bands on cylinders and tanks, the pods' top stripe |
| `band_light` (extra) | #DADCDE | the off-white bands |
| `hazard`, `hazard_dark` | #D6AE2A, #262626 | the pods' hazard band, turret bases |
| `disc_ring`, `disc_fin`, `disc_hub` (extras) | #9A5248, #3B3735, #E2E3E4 | the disc's top face |
| `window` (extra) | #F2E6C8 | the disc rim's windows |
| `canopy_glass`, `canopy_frame` | dark glass, #4F5256 | bridge glazing |
| `nozzle`, `nozzle_throat`, `rcs` | #4A4946, #1C1B1A, #6E6C68 | bells and RCS ports |
| `barrel`, `bore` | #5A5955, #101010 | turret barrels |
| Skylark override | `hull` #A9A68E, `hull_panel` #7A7659, `hull_dark` #4A4839, `stripe` #B8452B, `nozzle` #4A4A46 | its grey khaki plating, red-orange bands and dark nacelle bells and ribs (`skylark_transport.STYLE`) |

Texture pack (M5-T27; Achilles.jpg, Red Star 9.jpg, Epsilon.JPG, Transport 1.png): clean industrial paint. Long plates
with fine dark seams (line darkness 0.72) and a few hatches, a light plate-to-plate tint (5 %), edges worn to dark primer
(no bare metal), faint grime and short streaks, flat paint (roughness 0.72), light rivets. The Skylark's plating is finer
(2.4 m) and more patched (10 % tint), as Transport 1.png shows it. The rim windows glow warm white (#F2E6C8, strength 2)
and the engine throats glow (strength 3): Saturns blue-white #DCE8FF, Skylark warm white #FFE9C2 (also `ShipSpec` tints).

**`narn`**

| Role | sRGB | Where |
|---|---|---|
| `hull` | #3A5A48 | crescent, cockpit, fins, towers |
| `hull_dark` | #26392F | recesses |
| `hull_panel` | #B7BAB5 | the cargo box |
| `stripe` | #A3241C | the red band on each side of the crescent (no emblem) |
| `cargo_panel` (extra) | #4E7552 | the green panel on each side of the box |
| `hazard`, `hazard_dark` | #D2B032, #262626 | the box's corner marks |
| `canopy_glass` | #10201A | the canopy |
| `nozzle`, `nozzle_throat` | #3A3A36, #141413 | tower nozzles |

Texture pack (M5-T27; Tal'Quith.JPG, Tal'Quith's collision.JPG, Na'Tan.JPG): hard-used plating. Big plates with dark
seams (line darkness 0.62) and a strong plate-to-plate tint (9 %), chipped edges with some bare metal (0.25), grime and
long streaks aft, matte paint (roughness 0.8); the cargo box takes the same wear. The engine throats glow orange-white
#FFB070 (strength 3); turret bolts green (D61's `WeaponSpec`, per the wiki).

**`centauri`**

| Role | sRGB | Where |
|---|---|---|
| `hull` | #4C3C8E | everything but the trim |
| `hull_dark` | #2B2257 | the engine bay's walls |
| `stripe` | #D9B23A | the gold caps on the tip fins, turret collars |
| `trim_light` (extra) | #D7D2E6 | the edge band round the bow's rim |
| `window` (extra) | #F3F1FF | the five windows |
| `nozzle`, `nozzle_throat` | #3A3448, #141218 | main engine and arm-tip nozzles |

Texture pack (M5-T27; Centauri Liner.jpg): the liner's polished paint. Fine seams barely darker
than the paint (line darkness 0.82), an even tint (3 %), little wear, no bare metal, glossy paint (roughness 0.42), no
rivets. The five windows glow white (strength 2) and the engine throats pink-white #FFB8E0 (strength 3); the fin-tip
lights and the engine flame are T16's. Turret bolts orange. As built (T15): every value as written (Q19). Roles the design leaves open are our choice:
`hull_panel` the hull violet, `hazard` and `hazard_dark` the gold and the dark violet, `canopy_glass` #1A1530 (unused),
`barrel` and `rcs` #3A3448, `bore` and `interior` #141218. `styles/centauri.py` keeps the glow as `GLOW_SRGB` for
T16's `ShipSpec`.

Two warnings from the raider (`docs/assets-raider.md`): on the RX 6950 XT a dark albedo read as a black silhouette, and
civilians are often seen on their dark side. If the Narn green (#3A5A48) or the Centauri violet (#4C3C8E) reads black
in T16's GPU check, lift the value and keep the hue, and record the change here.

### Turret models (one per style, D61)

| Style | Model | `barrel_m` |
|---|---|---|
| `ea_civilian` | a round base 3.6 m across and 0.9 m tall, a dome 3.0 m across, twin barrels 0.8 m apart; plating grey, barrels dark. The Skylark uses it at two thirds of that size (`TurretSpec.scaled`), in the Skylark's paint. | 4.5 (Skylark 3.0) |
| `narn` | a six-sided base 2.6 m across, a wedge-shaped housing, twin barrels; dark green with the red band | 3.0 |
| `centauri` | a teardrop pod 2.2 m across on a short stalk, twin barrels with gold collars (as built: see `centauri_brezebel` above) | 2.6 |
| `brakiri` | a 1.6 m turning ring, a lens housing 2.0 x 0.9 x 2.4 m with a yellow band, twin barrels with yellow muzzle rings (as built: see `brakiri_bokmai` above) | 3.0 |

## Turret positions

From the design references, authored frame; `up` is (0, 1, 0) for dorsal mounts, (0, -1, 0) for ventral ones and (±1, 0, 0) outboard for the Saturns' flank pair (Q32).

| Hull | Turrets |
|---|---|
| Saturn 4 transport (3) | `flank_l` (-14.43, 0, 19.1), `flank_r` (14.43, 0, 19.1), `dorsal_aft` (0, +9.3, 124.4) |
| Saturn 4 tanker (3) | `flank_l` (-14.43, 0, 19.1), `flank_r` (14.43, 0, 19.1), `dorsal_aft` (0, +9.3, 124.4) |
| Saturn 8 transport (3) | `flank_l` (-14.43, 0, 19.1), `flank_r` (14.43, 0, 19.1), `dorsal_mid` (0, +7.2, 149.4) |
| Saturn 8 tanker (3) | `flank_l` (-14.43, 0, 19.1), `flank_r` (14.43, 0, 19.1), `dorsal_mid` (0, +9.0, 149.4) |
| Saturn 3 (2) | `flank_l` (-14.43, 0, 19.1), `flank_r` (14.43, 0, 19.1) |
| Skylark (1) | `dorsal` (0, +2.724, 37.5), seated on the body's ridge; no ventral (Q19) |
| Narn (2) | `tower_l` (-14.85, +9.0, 41.7), `tower_r` (14.85, +9.0, 41.7), on the slotted crowns |
| Brezebel (1) | `dorsal` (0, +4.3, 7.0), on the dorsal fitting's turret ring |
| Bokmai (2) | `flank_l` (-2.035, +8.45, 6.58), `flank_r` (2.035, +8.45, 6.58), on the bow's flank inset plates, up (∓1, 0, 0) outboard (Q22; 2.04 before M10-T97) |

## Surface layouts (M5-T40)

What each hull's surface shows in the maintainer's references (`references/T40 seam references/`, never committed; several
are other artists' renders, so they are inspiration only and nothing is reused or traced), and the layout drawn for it
(`tools/procgen/parts/layouts.py`; how it is baked is architecture §18.30). Every feature is drawn per part, in the part's
own frame: seam grooves, sunk hatches, louvres and raised ribs go into the normal and roughness maps and darken the paint a
little; plating gives each plate its own tone and sheen. No triangles are added. Base colours and markings stay T39's.

Each hull is written with two texture sets, picked by `settings.texture_detail`: **low** draws level A below, **high** (the
default) draws A, B and C together. **A** is the major breaks (grooves), **B** the references' seam density with hatches,
ribs and louvres, **C** the plating: plates of mixed size toned plate by plate (a share of the paint's own value, no new
colours), sheen varied, grime in the joints, small proud hatches. Turrets, trusses, arms, struts, antennas and nozzles stay
plain. The phase 1 option sheets are `references/screenshots/T40 seams/T40_options_<hull>.png`.

### Saturn family (shared parts)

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

### Skylark

- **Read.** The capsule is the busiest part: a ring either side of each orange band, panel courses and about twelve
  strakes between the bands with sunk rectangular ports, petals on both domes, a ribbed neck and spine. Tanks repeat it
  smaller. Nacelles are ringed every metre. The body slab has angular plates that follow its leading edge, a few
  rectangular and rounded hatches and rows of louvres along the flank and beside the ridge. Fins and claws are nearly
  plain. Seams are dense for the size (plates of 1 to 2 m on a 60 m ship).
- **Layout.** Capsule: A the four band rings and the middle joint; B four courses, twelve strakes, dome petals, spine
  ribs, four ports a side; C the courses broken into panels of mixed size in shades of the sand paint. Tanks and nacelles
  the same in small. Body: A two frames and the line inside the leading edge; B a strake, two more frames, five hatches
  and three louvre panels a side (top and belly); C angular plating with tone and small hatches.

### Narn transport

- **Read.** The one capture of the transport is small: a dark green crescent with a blocky pattern of darker
  rectangles and a pale box with a band. The model for its surface is the Frazi fighter (the maintainer, 2026-11-12), the
  consistent Narn construction: framed panels square to the ship's axes, a panel outlined inside a panel, a trim line that
  follows the outline, and over the whole hull small rectangles in slightly varied shades of the paint beneath, with a few
  narrow bars. The angular red and black war paint of the cruisers is a paint scheme, not surface, and is left out.
- **Layout.** Crescent: A the trim line 2.2 m inside the rim (top and belly), two frames and a framed panel on each half
  and on the centre; B a second line at 4.6 m, a strake, three more frames and the panels inside the framed ones; C the
  small rectangles (fields of 3.2 m by 2.4 m split down to 0.55 m, tone 10 % either way, thin joints) and narrow proud bars
  both ways. Box: A frames at the paint panel's ends and middle, the belt and a framed panel on the top and floor; B
  frames every 5 m, the lower belt, two strakes, two inner panels; C the same rectangles at 7 %. Cockpit, towers, fins and
  dorsal block: the rectangles only (plain in the low set).

### Centauri Brezebel

- **Read.** Smooth, glossy hull with no proud detail. Its plating runs fore and aft in long strakes whose plates butt at
  uneven stations, each plate a slightly different violet and gloss; the Centauri fighter's wings are plated across in
  strips, with thin trim lines. The pale rim band and the emblems are paint.
- **Layout.** Bow: A two strake lines a side and one frame; B every 3.25 m strake with uneven butt joints, two rounded
  hatches; C the plates toned and their gloss varied. Arms and fairings the same. Fins: seams across the blade every
  2.5 m and one along it.

### Brakiri Bokmai

- **Read.** A smooth skin in a few big plates with fine seams that follow the limbs, clusters of small raised
  rectangular hatches, and rows of small rounded ports (the lit ones exist as windows). The fins carry seams across the
  chord and one along the span. Tone differences are slight.
- **Layout.** Bow, spine, arms, struts and nacelles: A two or three long seams and frames; B big plates broken unevenly
  with thin seams; C a slight tone and gloss per plate and scattered proud hatches. Fins: chordwise seams every 4 m, then
  every 2 m and the spanwise seam, then hatches. Cargo pod: the belt and girth seams, then plating and hatches.

## Open for the human tester `(H)`

- The Narn's up is read from symmetry, the wiki's draught and one capture; flipping it moves the towers under the
  crescent and the box above.
- The Saturn 3's engine section and its raised, wider pod stack are not in its reference; Q16's shared lead ship needs
  them.
- The texture packs (M5-T27): the plating, seams and wear of each faction, how the scaled wear reads on the Saturns'
  coarser texels (10 to 19 cm a texel; a close fly-by of a Saturn 8 shows it), the glowing windows and engine throats
  (the throats of the retros glow too).
- The Brezebel's violet (#4C3C8E) is painted as written and may read dark on its shadow side; T16's GPU check decides,
  and a lift goes to the maintainer first.
- The Brezebel's retros fire forward from the bow's rim at (±14.6, 0, 5.7), on the fairings' axis, rather than from the
  fairings' fronts the design first named (inside the arm, where the depth proxy hid the plume); judge where the retro
  plumes show.
- The Bokmai's flank turrets stand about 1.25 m out of the bow's insets, facing straight outboard (the insets lean 9
  degrees); the insets are painted dark rather than recessed; the olive frame (#5A6B59) against its pale pods on the GPU.
