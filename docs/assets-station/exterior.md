# Station assets: sections, surfaces and exterior lights

The rules behind Babylon 5's exterior that hold for `babylon5_station_ref`; the station itself is architecture §20.1 and §20.6. How the
removed 8 km station was built and measured: [history](../history/assets-station-8km.md).

## Sections and near-only props

**Why.** Godot picks one level of detail per mesh instance from its distance to that instance's bounds, and culls whole
instances, so a fighter 50 m off a bay would draw a whole piece at full detail. Each piece is drawn as sections, each its own mesh with
its own origin, levels of detail and culling.

**Cuts** (`parts/station_tiers.py` the names, `DRUM_PLANES_8K` and `FRAME_PLANES_8K` in `assets/babylon5_station_ref.py` the planes): the
drum in 12 sections, the frame in 16, on joints the hull already has; no cut crosses a small part.

**How** (`core/sections.py`, called from `write_textured_mesh(..., sections=...)`). The cut runs after the atlas is packed, on the
piece's own triangles: a triangle across a plane is clipped (positions, normals and UVs interpolated along its edges from the
endpoints in a fixed order, so both sides get the same point), so the sections tile the piece exactly (area within 1e-5, tested),
each texel lands where it did, and the shading matches across a joint. Each section is `<asset>_<piece>_sec_<name>.glb`,
its origin on the axis half way along it, listed in the piece's `mesh.sections` (name, file, origin, slab `z0`/`z1`, box,
`triangles`, `skirt_triangles`). The whole-piece glb is still written (the STL compare and the tools read it); the game does not
load it. The drum's sections sit under the drum's node, so they turn as one body.

**Levels of detail and skirts.** The importer gives each section its own chain (most sections over 1 500 triangles have 1 to 5
levels), but it does not hold a section's border still: measured on the import, 0 to 70 % of a section's border vertices are gone
from its coarser levels (the waist's 370 border vertices fall to 194 at its third level). Two neighbours at different levels could
open a hairline crack at their joint, so each section carries a **skirt**: a 6 m wall in the cut plane hanging inward from its
border, with the border's normals and UVs, facing out of its section (the fore section's wall faces aft, the aft one's forward), so
whichever neighbour is finer shows hull through a crack.

**Near-only props** (`core/near_props.py`; the station's in `parts/station_ref_cobra.py`, `station_ref_docking.py` and
`station_ref_cargo_doors.py`). Small repeated parts drawn instanced (`MultiMeshInstance3D`) under their section, with a small atlas of
their own (or their section's, `PropKind.hull_surface`), shown within `near_m` and faded out over `margin_m`. A piece's `props` in the
manifest hold the ranges, the atlas's `surface`, the `kinds` and the `groups` with each copy's transform in its section's frame. Godot:
`PieceSections` (pure) and `RenderPiece`; `MeshAssets.section_mesh`, `piece_materials`, `prop_mesh`.

## The per-part section check (the STL fidelity rule)

`tools/refview/sections.py` cuts a reference and a build at a plane, fills each section by the nonzero winding rule (overlapping
parts as their union, a tunnel left open) and compares them pixel by pixel (0.5 m) in a window round the part: IoU >= 0.90. A plane
marked `outline` compares the sections filled row by row from their outer edges (for a build's rooms that the reference leaves solid); a
`relief` plane is solid where the first surface looking aft lies before it. Tested in `tools/procgen/tests/test_section_fidelity.py`.

## No two faces in one plane

The rule, for every generator: **two faces that face the same way never share a plane where they overlap.** A part that sits on
another stands proud of it (5 cm or more; the lamps 0.3 m), ends inside it, or is slimmer than the bar it crosses.
`tools/procgen/tests/coplanar_checks.py` finds such pairs in any triangle set (same normal, planes within 2 cm, more than
10 cm² shared; faces back to back are left alone, since only one is drawn), and
`test_coplanar_overlaps.py` tests the check itself; the reference station's bays and doors are held to it by
`test_station_ref_flicker.py`.

## What stands inside is out of the sun

A shadow map cannot tell a hall from the hull at this size, so what stands inside is taken out of the key star's light: the generator
marks props `interior` and the game draws them on `LightRig.INTERIOR_LAYER`, which the star's light leaves out. Lamps (the 7 slots),
glow and ambient light them. Ships inside go on that layer too (the maintainer, 2026-11-14) and back to the first layer as they leave
(`InteriorLight`, `InteriorZones`). `scripts/flicker_probe.sh <out dir>` films the turning drum off a door row and from the star's far
side, and `scripts/flicker_metric.py` measures how much the picture changes straight back from one frame to the next.

## Exterior lights (M7-T18)

The maintainer's references: `references/station lighting references/` (the show's bow and Cobra-arms captures, a fan render for its
look only) and `references/T24 station references/B5 - Station from below.jpg` (inspiration only, nothing traced). Approved round by
round on sheets in `references/screenshots/T18 station lighting/` (2026-11-14). Everything comes from the light hardpoints:
`parts/station_carried.py` holds the approved set in the frame of the 8 km station it was made for (the places and sizes below), and
`parts/station_ref_points.py` moves it onto the reference model's skin, where `parts/station_ref_lights.py` restyles some and adds the
model's own. The game draws them with `StationLights` (`src/world/station_lights.gd`, the pure
part `StationLightPlan`).

**Points** (a `marker`: radius on the hull, colour as linear light before the marker's gain; `station_light_marker.gdshader`: a soft
additive point facing the camera, its real size up close and a 3 px floor at 1080p beyond, fading only a little, so the pattern reads at
10 km; the hull hides it by depth; one instanced draw a group):
- **Beacons:** red, radius 4.5 m, on the bow spike's two tips, the 12 vane tips and the reactor's aft tip; all together (never
  staggered), they fade over a 4 s cycle of the system's sim time (never the wall clock): 1 s dark, 1 s fading up linearly, 1 s full,
  1 s fading down (the marker's gain follows; the maintainer, 2026-11-15, after flying 0.4 s in 1.5 s and then 0.8 s in 3 s).
- **Navigation ring:** 28 pink-red points (#FF6A8A, radius 3.6 m) round the forward body's flare at z 1400 (r 305), every 10 degrees
  between the arms (the arms capture's ring round the band's edge).
- **The Cobra arms' navigation lights:** 32 red-pink points (hue about 350, saturated so the bloom keeps them red-pink; radius 4.2 m),
  four on each flank of each arm's aft part: at z 1150 and 1290, on the crease and on the lower edge (the capture shows four on each
  arm's visible flank).
- **Bay lamps:** the docking bay's six entrance lamps round the mouth and four red lamps at the cargo bay's mouth corners (radius
  2.4 m). The bays' real lamps stay `BayLights`'. No red glow in the docking bay's mouth, no running lights, no dashed rings, no lit
  markings, no fixture points (the maintainer).

**Floods** (66 carried over; each a fixture, a beam, a cone with a soft edge, a throw, a colour and an energy): summed per pixel in the hull shader
(`station_hull.gdshader`, §20.6 of the architecture), lighting the paint by the surface's turn to the fixture, added as emission so
they show on the night side. A flood casts no shadow, so each is aimed to end on the hull it lights.
- **The Cobra arms** (drum, pinkish #FF9A88): from the forward body's flare either side of each arm (thrown 380 m, no further than the
  arms); onto each arm's aft part and the hull round its root from the core between the arms (off the waist's aft step forward onto
  the flank, underside and crease; off the core's front aft onto the taper and the step); the same set mirrored about the arms' middle
  (z 1020) onto their fore parts, from the sphere's surface beside the heads, its core pair turned outward onto the necks and narrowed
  so no beam crosses the sphere's rear face, which the arms capture shows dark; and onto each head's nose and flanks from the sphere
  just ahead of it.
- **The spine** (frame): from the beam's edges at z 1300, 2700 and 4100, aft and up across its flanks and the modules.
- **The ring in front of the vanes** (drum): from the green zone onto the aft band's fore slope, between the vanes.
- **The biggest band's forward face and the hull ahead of it** (drum): from the forward body aft onto the face, and from the face
  forward.

**Sections.** A hull section that some flood reaches gets its own copy of its material holding only those floods (by cone and throw
for floods on its piece; by the band of radius and depth the drum's turn sweeps for floods on the other piece, which follow the drum
every frame): 64 a section at most. The shared materials carry none, so the
halls' and bays' inner faces stay as approved.
