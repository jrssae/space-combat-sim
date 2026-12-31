# Civilian assets: shared guidance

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

The per-hull mesh measurements, triangle caps and texel limits live with each ship. Turret models and cargo pods have a 5,000-triangle cap. Four 2,048 px maps with mipmaps use about 11 MB per hull type; T16 measures the actual GPU cost.

## Hardpoints

`hardpoints.json` has the keys the `Hardpoints` and `ThrusterLayout` parsers read (the raider's file is the model),
plus `turrets[]`. Vectors are `[x, y, z]` in the centred body frame, rounded to 5 decimals.

- `center_of_mass`: x = 0; y on the main thrust line, so main thrust makes no pitch torque (as the raider); z from the
  part masses. `mass_kg` and `inertia_estimate_kg_m2` are informational; `ShipSpec` (T16) is the authority.
- `pods[]`, each `{"name": "l", "side": "left", "center": [...], "main": {"position": [...], "exhaust": [0, 0, 1],
  "radius": r}, "retro": {"position": [...], "exhaust": [0, 0, -1], "radius": r}}`. `side` is `"left"` or `"right"`,
  and `ThrusterLayout` needs at least one of each. Hulls with one centre engine split it into a left and a right half.
- A braking jet (`retro`) leaves a nozzle on the model, never bare plating: `position` is the middle of its mouth and `radius` the mouth's, for the plume
  is as wide as that. Where the reference has none, `parts/braking_nozzles.py` makes a small one, dark at rest, in the ship's own paint; it is drawn but
  neither sampled nor weighed. Moving a mouth along its jet's line changes no force; moving it aside does.
  `.venv/bin/python -m tools.refview.nozzle_outlines --braking <asset>` measures the nozzles, and `test_nozzle_outlines.py` does it for every ship.
- `muzzles`: an empty array. The parser requires the key; turrets carry their own barrels.
- `rcs[]`, each `{"name", "pod", "position", "exhaust", "tags"}`, cosmetic ports for plume glow. `tags` holds pilot terms
  from `parts.propulsion.pilot_tags` (`sway_left`, `heave_up`, `yaw_right`, ...); `pod` names the pod it belongs to.
- `mouths[]` (`parts/mouths.py`; fighters too), only where the main nozzles are not one round opening a pod: a slot, an oval, twin bores, a
  bell two pods share, a nozzle no pod stands for. Each `{"name", "position", "exhaust", "half_m": [half width, half height],
  "of": ["l_main", ...]}` with, where it needs them, `corner_m` (a rectangle with corners of that radius; without it an oval), `taper` (the
  right end's height over the left's, seen from astern) and `up` (the way its height runs). The game draws one plume of that outline at each,
  as bright as the nozzles in `of` burn on average, and none at `pods[]`. List every opening the mains feed. The thrust stays at `pods[]`.
  `.venv/bin/python -m tools.refview.nozzle_outlines <asset>` compares a ship's plumes with the nozzles its model shows from astern, and
  `test_nozzle_outlines.py` does it for every ship.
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
- `chunks[]`, each `{"name", "obj", "mesh", "offset", "joint"}`; each ship page lists its groups.

Hull-specific hardpoint positions, collision notes and chunks are recorded on each ship page.

## Fidelity (Q18, T23)

Every civilian model must lie within 90 % of its STL, measured as silhouettes and size. `tools/refview/compare.py` is the
measuring stick. Ship pages keep the reference mapping, compare command and current scores. Turrets are separate from the
scored hull mesh; the Bokmai is scored with its three pods mounted.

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
  model's box centre; each Saturn page gives its value). When the silhouettes only meet further away than the window, the tool
  prints a `note` with a value from a wider silhouette search (up to 10 % of the length in x and y).
- The asset's `.glb` (and `.obj`) is written in the Godot frame centred on the visible surface's centroid;
  `manifest.centroid_offset` is the authored position of that centre, which the tool adds back. A test pins this on the
  built raider (its mesh starts at z = 0 with the offset).
- The pixel is 0.25 % of the part's length (`--pixel-frac`, never above 0.5 %). The move is the same for all three views,
  whole pixels, to where they overlap best; it is printed and written to `fidelity.json`, and the scores are taken there
  (`iou_unshifted` is the score without it).

**Per-ship comparison details.** Each ship page records its exact command, reference mapping, model-specific alignment and current results.

**Output.** `reports/refs/<ship>/compare/` (`.../compare/<part>/` for a part; gitignored): `overlay_top.png`,
`overlay_side.png` and `overlay_front.png` (STL only in orange, mesh only in blue, both in dark grey, with a legend and a
metre scale) and `fidelity.json` (the mesh file and its triangles, the per-view IoU and pixel counts, dimensions, shift,
part alignment and suggested offset, the thresholds, failures and verdict).

**Scores.** The per-ship rows are on their corresponding ship pages.

**Build history.** The ship pages keep the T12 to T22 task records. Their geometry, hardpoints and fidelity notes remain
useful; splat counts, level shares, lighting records and splat-check numbers are historical since M5-T27 moved outputs to
the textured meshes described above and re-scored fidelity.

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
and the engine throats glow under thrust alone (strength 3, `drive_rest=0`: [engine light](../assets-capital/engine-light.md)): Saturns blue-white #DCE8FF, Skylark warm white #FFE9C2 (also `ShipSpec` tints).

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
| `centauri` | a teardrop pod 2.2 m across and a short stalk, twin barrels with gold collars (as built: see [the Brezebel page](ships/centauri-brezebel-and-centauri.md)) | 2.6 |
| `brakiri` | a 1.6 m turning ring, a lens housing 2.0 x 0.9 x 2.4 m with a yellow band, twin barrels with yellow muzzle rings (as built: see [the Bokmai page](ships/brakiri-bokmai-and-brakiri.md)) | 3.0 |

## Turret positions

Hull-specific turret positions are listed on each ship page. The shared turret models and barrel lengths remain above.

## Surface layouts (M5-T40)

What each hull's surface shows in the maintainer's references (`references/T40 seam references/`, never committed; several
are other artists' renders, so they are inspiration only and nothing is reused or traced), and the layout drawn for it
(`tools/procgen/parts/layouts.py`; how it is baked is architecture §18.30). Every feature is drawn per part, in the part's
own frame: seam grooves, sunk hatches, louvres and raised ribs go into the normal and roughness maps and darken the paint a
little; plating gives each plate its own tone and sheen. No triangles are added. Base colours and markings stay T39's.

Each hull is written with two texture sets, picked by `settings.texture_detail`: **low** draws level A only, **high** (the
default) draws A, B and C together. **A** is the major breaks (grooves), **B** the references' seam density with hatches,
ribs and louvres, **C** the plating: plates of mixed size toned plate by plate (a share of the paint's own value, no new
colours), sheen varied, grime in the joints, small proud hatches. Turrets, trusses, arms, struts, antennas and nozzles stay
plain. The phase 1 option sheets are `references/screenshots/T40 seams/T40_options_<hull>.png`.

## Open for the human tester `(H)`

- The texture packs (M5-T27): the plating, seams and wear of each faction, how the scaled wear reads on the Saturns'
  coarser texels (10 to 19 cm a texel; a close fly-by of a Saturn 8 shows it), the glowing windows and engine throats
  (the throats of the retros glow too).
