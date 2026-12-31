# Brezebel: the rebuild (M10-T97)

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
  the bow), still 0.97 against the reference; the retro's small nozzle stands on the bow's drawn rim and the bow's hit boxes break on its stations.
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
y 12.3 runs through the hook tip's corners and reads a slab seam as open); 505 of 565 pieces filled; 20 382 drawn triangles
(T15's build: 16 810); 0.063 m a texel on the 2 048 px atlas (the test's ceiling rises from 0.06 to 0.065: far more skin on the same atlas). One hull,
no flicker, no bleed (`hull_gates`).

**Waivers** (review of 2026-12-04): the symmetrised build (above); `tip` at z 59.7, 0.03 (past the arm's tip face the game's
main nozzle stands in for the reference's cone, T15's design); 60 small pieces under 0.90, none under 0.75 (the rim ports' round
mouths, the C-coils and coil springs, the drum's ribs, fin lamps and grille vanes); the texel ceiling.

### The bow's fittings from their own corners

Three groups of fittings came out badly as thinned slabs: whole faces were missing, since a face with its middle and two corners in the
hull counted as buried. They are now built from their own corners (`tools/procgen/parts/brezebel_front.py`), and one of their faces is
left out only when all of it lies inside. Their entries stay in the table, which still counts and places them.
- **The dorsal fitting:** one raked front with a beveled top edge and five recesses 0.165 m deep, a pane on each recess's floor; the two
  slanted posts a side and the foot bar; the shoulder's shelf with its rail; the strip on the roof with its ten louvers.
- **The bow's ports:** 15 oval discs, 1.25 m by 0.56 m, 5 cm proud, that follow the bow's drawn skin.
- **The fairings' grilles:** 27 slanted vanes behind each of the four front lips, evenly spaced as on the model.

The drawn mesh went from 18 630 to 20 382 triangles.

### The bridge

`cockpit_interior.obj`, drawn by `tools/procgen/parts/centauri_brezebel_cockpit.py` with the kit it shares with the shuttle
(`parts/centauri_cabin.py`) and the Sentri's `st_cockpit_*` materials.
- **The view out** is through the ship's five windows: the bridge's front wall lies in the plane of the recesses' floors, and each tall
  six-sided window stands inside its recess (0.54 m by 1.12 m, 0.93 m apart). The openings are the model's; the panes' backs are not drawn.
- **The eye** is at (0, 2.68, 2.88) in the authored frame, 0.79 m behind the middle window.
- **Inside:** the uniform three screens and lamp row on the dash, a long console under the windows and back along both sides (key rows, a
  vent block, a padded rest), gold-ringed shafts between the windows, a course plot in each upper corner, violet lattices, crew seats, the
  great fan between two doors on the bulkhead.
- **Cockpit view:** the bow, its fittings and the panes carry `canopy` in their paints' names, as on the shuttle.
