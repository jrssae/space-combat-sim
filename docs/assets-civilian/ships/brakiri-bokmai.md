# Bokmai: the rebuild (M10-T97, Q128, Q130, Q131)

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
  dome sits in the cup. The plume is the cup's oval at its last whole ring (`CUP_MOUTH`, `mouths[]`); the thrust stays behind the dome.
- Faces another piece buries whole (the centre 2 cm deep, every corner 5 mm) are left out of the drawn mesh (`brakiri.drawn`);
  the pieces the sections and burial volumes are taken from stay whole.
- Faces laid on each other where the reference's parts share a surface (crown on spine, keel on the webs, the lips on the
  nacelle) are set 3 cm apart (`core/coplanar.separate_meshes`); a centre piece's move is mirrored to both sides.

**Nozzles at the skin (T108).** The retro moved from the nacelle's front (its rim started 0.76 m inside the hull, and the arm
stood in its plume 31 m ahead) to the nacelle's outboard shoulder at (±14.8, 2.09): a 0.6 m bell whose mouth stands 5 cm proud of
the skin, the one spot whose way forward is clear of the arm and pods. The fin-tip RCS ports stand 5 cm off the tips. Every port,
retro and main sits on the skin and fires clear of it for 30 m (`test_brakiri_bokmai_recipe.py`).

## Current hardpoints (T97/T108)

Coordinates are authored-frame points before `hardpoints.json` subtracts the generated centroid offset. Current sources are
`tools/procgen/assets/brakiri_bokmai.py` and `tools/procgen/parts/brakiri.py`.

| Hardpoint | Current location and notes |
|---|---|
| Thrust line | nacelle axes, y 2.09 m |
| Main pods | `l/r`: (±13.16, 2.09, 80.05) m, exhaust aft, radius 1.0 m |
| Retro pods | (±14.8, 2.09, 65.7739) m, exhaust forward, radius 0.6 m; mouth 5 cm ahead of the measured shoulder skin |
| Fin-tip RCS | upper: (±12.9168, 15.5, 71.8604) m, exhaust up; lower: (±12.9170, -15.48, 73.3148) m, exhaust down; each stands 5 cm clear of its tip |
| Bow flank RCS | (±1.7183, 4.0, 7.0) m, exhaust sideways, 5 cm off the skin |
| Nacelle flank RCS | (±15.8332, 2.09, 74.0) m, exhaust sideways, 5 cm off the skin |
| Prow RCS | (0, 9.0, 0.015) m, exhaust forward |
| Cockpit camera, `screens`, cabin glow | authored eye (0, 9.95, 3.0) m, on the bridge (below); exported in the centroid-shifted body frame |
| Port/starboard lights | port (-14.1181, -0.1246, 40.2573) m; starboard (14.1181, -0.1246, 40.2573) m |
| Top light | (0, 13.4417, 16.0) m; top lamp (0, 18.927, 40.0) m, range 24 m |
| Turrets | `flank_l/r`: (±2.035, 8.45, 6.58) m; outboard up, 200° arc, 3 m barrel |
| Cargo pod mounts | `pod_fwd` (0, 1.70, 24.63), `pod_mid` (0, 1.70, 39.07), `pod_aft` (0, 1.70, 53.57) m; slide aft until 1 m clear of the spindle |
| Docking | none |
| Chunks | `bow`, `arm_l/r`, `engine_l/r`; joints on the keel roots and nacelle struts |

`hardpoints.json` stores all positions after the centroid shift. The tables here retain authored coordinates to match the measured
reference frame.

**The bridge.** No show picture exists; the maintainer's style: light green with darker green accents, wide windows, a boardroom.
- **Windows** (`tools/procgen/parts/brakiri_bokmai_windows.py`): the reference has none, so one band of dark glass lies on the bow's upper leading edge,
  round the nose to 94 degrees either side: y 9.35 to 10.98 m, five panes, four slim posts, a dark frame. Its own piece (`bridge_windows`, 1 328
  triangles, 4.5 cm proud, the frame 7.5 cm), so the measured bow is untouched. It covers a few of the painted window lights there.
- **Room** (`parts/brakiri_bokmai_cockpit.py`, `bk_cockpit_*`): posts and frame behind those outside, a desk along the window, the uniform three
  screens and lamp row in a slim dash, a level brow, light panels in the ceiling, chart walls, a long table with seven chairs and a wall display.
- **View:** `bow`, `crown` and `inset` carry `canopy` in their paints' names (`cabin_kit.cleared`): the game leaves them out of the cockpit view.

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
filled; 35 433 triangles with three pods aboard against the cruiser's 60 000 (the hull 24 635, its bridge windows 1 328 and 62 backs of thin edges, was 9 284, 44 218 before the
reduction pass; each pod 3 136, was 4 352); 53.7 MB of textures
with the detail tile against 56 (the low set 15.4 against 16): 0.035 m a texel on the hull's 3 840 px atlas, the pod 0.066 m on
its 1 024 px one, the turret 0.014 m on 512 px. One hull, no flicker, no bleed (`hull_gates`).

**Waivers wanted** (not yet the maintainer's): the 12 unfilled pieces are the rails and couplers, which run across all three
pods in the reference but are cut to each pod here so a pod comes off whole; the first lip stations bridge the cup's inner
corner by about 0.15 m; the retro moved off the nacelle's front to its shoulder.
