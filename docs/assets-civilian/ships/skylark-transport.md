# `skylark_transport` (T13)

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


# Skylark: the rebuild (M10-T97)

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
  from halving, and the fittings stand up to 3 cm off the centre plane. The dorsal fin is built solid: its reference is a skin 5 cm thick round a
  hollow nothing looks into. One small bar on the port pylon has its starboard copy
  fused into the outer claw, so it is measured from port and built as a pair.

**The mesh** (`parts/skylark.py`) builds every stack, thins it (T94: 3 cm; the side tanks 2.5 cm and dumbbells 2 cm, the body 3.5 cm, the capsule 4 cm, the
dorsal fin 6 cm, the nacelles and intakes 8 cm but 4.5 cm under the pods; as far as each part's cuts and volume allow), closes up
every edge under 2 cm the thinning leaves (`welded`) and redraws each flat side; faces shut inside another shell (inside the hollow body, under the collar and tanks) are left out of the
drawn mesh (Q125), but one any eye outside still catches, up the open tail cone or into the body's open stern, is drawn with
its neighbors (`core/open_skin.in_sight`): from below, no panel is seen through. The bands are cut into the capsule and tanks at their painted edges, and the olive patches' edges into the body's upper skin
(painted face by face, the long faces broke them into a sawtooth). Two nose struts lie face to face on their
vanes and are set 3 cm apart (`coplanar.separate_pieces`). 23 465 triangles of the small craft's 30 000 (29 605 before the
reduction pass). Texel 4.5 cm on the 2 048
px atlas, fill 0.66: each shell is charted the cheapest of four ways (by its flat sides, by 26 or 6 directions, or unrolled about
its axis). Mass (1 771 t, T13's) is shared out by measured skin. Hit volumes: a capsule round the capsule's barrel with boxes for
its neck and spine, the body in five bands across its diamond, a capsule along each nacelle with a box at each end, boxes round
the rest; 139 against 44. The turret seat is 3 cm above the lowest hull under the base's rim: (0, 2.724, 37.5).

**Kept:** T13's paint (the sand plating, olive patches on the ridge's flanks and the side faces, the capsule's and tanks' red-orange
bands, dark bells and ribs, the warm throats), the seam layout's piece names (`layouts.skylark`), the ShipSpec, the catalogue
entry (60.0 x 40.2 x 10.3 m), the four chunks, the hardpoints (the axis measured off the recesses: (±13.026, -0.259)), Babylon
5's bay fit, free flight and the cockpit view. The pattern's size is the current one.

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

### The bridge

`cockpit_interior.obj`: the bridge the Earth civilians of 60 m and more share (`tools/procgen/parts/ea_bridge.py`), with this hull's windows in
`parts/skylark_bridge.py`.
- **The windows:** the wedge's whole front ahead of z 12.6 is glass now, both sides alike; before, only one slanting triangle of its roof was.
  The wedge's shape is unchanged. The cockpit view leaves the wedge's own faces out (`eac_canopy_*`).
- **The view:** over the capsule's nose, through a big five-cornered pane ahead and a second to starboard, split by the slotted mauve-brown mullion.
- **Inside:** hazard bands on the frame's top and the dash's edge; a gray console with rows of pastel keys, vent blocks and black pipes round the
  three screens; the grid screen in the upper starboard corner; panels along the leaning walls; two crew stations either side of a door aft.
- `tools/procgen/tests/test_ea_cockpits.py` holds the bridge against the hull.

## Shared-guide records

### Mesh and texture budget

| Hull | Length | Triangles | Texel | Atlas fill | Turret triangles |
|---|---:|---:|---:|---:|---:|
| `skylark_transport` | 60 m | 23 465 | 4.5 cm | 0.66 | 1 012 (at two thirds; M10-T97's rebuild) |

Per-hull test caps: 30,000 triangles; 6 cm maximum texel.

### Hardpoint map from the shared guide

| Hull | Pods (`l`, `r`): main / retro | RCS | Cockpit camera | Port / starboard light | Chunks |
|---|---|---|---|---|---|
| Skylark | main: the bells' exits on the nacelles' axis, (±13.026, -0.259, 55.477), radius 1.49; retro: the intakes' mouths, (±13.026, -0.259, 35.641), radius 1.194 (M10-T97: measured off the reference's recesses; T13's ±13.03, -0.26) | the tips of the nacelles' two pods each, the four nose vanes' tips, the outer pylons' tips, the dorsal fin's crest and the keel aft (12) | on the bridge behind its glazing, a little to port, (-0.2, +3.86, 12.75) | the nacelles' outboard flanks, (±15.84, -0.26, 46.5) | `capsule` (nose, vanes, capsule, bridge, belly fins, spine and its vanes, collar, side tanks and their fittings), `body` (body, dorsal fin, centre engine, aft blocks), `nacelle_l`, `nacelle_r` (intake, pods, ribs, claws, pylons) |

The centre cone has a plume (`mouths[]`) but is cosmetic: it is not an engine pod.

### Fidelity compare command

```
.venv/bin/python3 -I tools/refview/compare.py references/EA_Skylark_transport.stl skylark_transport --length 60 --right=-x --up=+z --aft=+y
```

### Fidelity scores from the shared guide

| Ship | Part | Top IoU | Side IoU | Front IoU | Length | Width | Height | Date |
|---|---|---|---|---|---|---|---|---|
| `skylark_transport` | whole ship (no shift; rebuilt in M10-T97, T13's build scored 0.979 / 0.980 / 0.956) | 0.992 | 0.992 | 0.986 | 1.000 | 1.000 | 0.999 | 2026-12-04 |

### Turret positions

| Hull | Turrets |
|---|---|
| Skylark (1) | `dorsal` (0, +2.724, 37.5), seated on the body's ridge; no ventral (Q19) |

### Surface layout (M5-T40)

- **Read.** The capsule is the busiest part: a ring either side of each orange band, panel courses and about twelve
  strakes between the bands with sunk rectangular ports, petals on both domes, a ribbed neck and spine. Tanks repeat it
  smaller. Nacelles are ringed every metre. The body slab has angular plates that follow its leading edge, a few
  rectangular and rounded hatches and rows of louvres along the flank and beside the ridge. Fins and claws are nearly
  plain. Seams are dense for the size (plates of 1 to 2 m on a 60 m ship).
- **Layout.** Capsule: A the four band rings and the middle joint; B four courses, twelve strakes, dome petals, spine
  ribs, four ports a side; C the courses broken into panels of mixed size in shades of the sand paint. Tanks and nacelles
  the same in small. Body: A two frames and the line inside the leading edge; B a strake, two more frames, five hatches
  and three louvre panels a side (top and belly); C angular plating with tone and small hatches.
