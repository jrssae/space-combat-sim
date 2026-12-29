# Architecture: Factions and capital ships, far meshes for capitals

Part of [Factions and capital ships](../capital-ships.md): what a distant capital is drawn with (§22.15).

### §22.15 Far meshes for capitals (T89)

Godot's import levels of detail cannot thin a hull made of many small boxes (each box keeps its twelve triangles): an Omega drew
its whole 17.9 k triangles at 1, 3 and 15 km alike. Every capital piece now carries a far mesh of about 3 k triangles for an
Omega-size hull, drawn past a swap distance instead.

```
tools/procgen/core/far_mesh.py      the far mesh of a built piece: shape, paint, outline check, manifest entry (run by core/capital.build)
tools/procgen/core/far_floor.py     how close a far mesh must stay (Q145): the outline floor of its swap, the large-shapes check
tools/procgen/core/far_smooth.py    a level still large on screen (`FarCare.smooth`): shaped, shaded and painted from the hull's own surface
tools/procgen/core/far_hollow.py    a thin hull with open ends (`FarCare.hollow`): its inside taken as solid
tools/procgen/core/far_shells.py    a hull of closed parts in an open lattice (`FarCare.own_shells`): its own shells, welded
tools/procgen/core/far_tips.py      the points kept on a hull with long blades (`FarCare.hold_tips`)
tools/procgen/core/far_stripe.py    a small craft's livery stripe on its far mesh
tools/procgen/core/far_outline.py   the outline views and their overlap (IoU), used by the thinning and the floor
src/rendering/far_mesh_range.gd     FarMeshRange, pure: the swap distances and fade, the console's modes
src/rendering/far_swaps.gd          FarSwaps: every live far mesh, its swap moved out by the lens, the console's mode
src/rendering/render_piece.gd       RenderPiece draws the far mesh and makes everything else on the piece its visibility dependent
scripts/far_mesh_probe.sh           the GPU probe: hulls near and far with and without their far meshes, a far fleet
```

- **Built from the finished piece.** `core/capital.build` runs the full build, then (its working data gone, so memory stays
  under the full build's peak) `far_mesh.add_far_meshes` reads each piece's glb (and its bay halls, `interior_file`) and maps back:
  the triangles sampled at half a cell, a grid of the hull's length over 384, the outside flooded in from the grid's border
  (closed rooms and buried boxes are solid), a distance field signed by the flood and next to the skin by the nearest visible
  sample's facing, plates and masts thinner than a cell taken in at about a cell's thickness, gaps of two cells closed (each hole
  is triangles the thinning cannot remove), the skin extracted (`isosurface.extract`) and thinned (`decimate`). A hull's far
  triangles are `FAR_SHARE` (3 %) of its class's budget (capital 3 000), split over its pieces by their triangles; if the top, side
  or front outline (pixel coverage on a 4K view at the swap) falls under 0.95, it is thinned less, up to twice that. The tests
  hold a lower floor that follows the swap, and a large-shapes check (Q145, `docs/assets-capital/shared.md`, "Far meshes").
- **Paint.** One atlas (1 024 px at most, about 2.5 m a texel), each texel the mean of the full maps (the lighter set) near it on
  surfaces seen from outside facing the same way (six bins), colour in linear light; ORM and glow the same; a flat normal map (the
  skin is faceted). The surface entry is the hull's, without the detail tile and texture sets, so the far mesh is drawn by
  `MeshAssets.load_textured` with the hull's own material kinds (sheen, band tints).
- **Levels (M10-T134).** A hull has a list of far levels (`core/far_levels.py`: `FarLevel`, `CapitalSpec.far_levels`), nearest first,
  each with its own distance, triangles and grid, each made from the finished piece. The last is what "the far mesh" means everywhere:
  wireframes, outline solids, the shadow copy and the tier's early swap use it alone. Every hull has that one; the Omega has a
  nearer one too (files `_mid`, 24 k triangles asked on a grid of 768 cells, from 4.1 lengths: 7.0 km), as it costs the most to draw whole.
  `far_levels.problems` holds the order: farther, lighter, and no fade begun before the level before is whole.
- **Own shells.** A hull of plain closed parts in an open lattice asks for `FarCare(own_shells=True)`: no skin is cut, the piece's own shells are welded, those
  smaller than 2.5 grid cells dropped, and the rest thinned. The Explorer's truss needs it: a skin fattens its braces (outline 0.78 to 0.90 at up to
  55 k triangles), its own shells keep 0.95 at 9 k. It has two levels, from 2.2 and 4.2 lengths.
- **What is bright on the bow (Q336).** The Omega's near level keeps what lights the bow from afar, at no draw call and ten triangles. No
  window is lit there: it is the 3 m bevel down each shield's front edge, which flashes when the star stands right, and the pale name
  board. `FarLevel.kept` lays such faces over the skin as they are (a grid cell of 2.2 m rounds them off), and `FarLevel.marks` paints the
  marks into the level's maps (`core/far_marks.py`: a picture as it is, a name as its bare board; no single letters, none of
  one faction's marks). A glow map would shine on the dark side too. The far mesh has neither, so they fade out with the near level (12.2 to 14.9 km).
  `FarLevel.openings` names mouths too narrow for a level's skin, which closes them, and paints them dark (the Omega's thruster slots).
- **Manifest.** The piece's `mesh.lods`, nearest first, each entry (the textured mesh's contract): `file`, `triangles`, `from_m` (7.9 hull lengths: an
  Omega at 13.5 km), `margin_m` (a tenth of it), the atlas and surfaces, `outline_iou`.
- **The swap.** `RenderPiece` adds a node a level (`far_nodes`; the last is `far_node`, `FarMesh`) with `visibility_range_begin` at `from_m` and `VISIBILITY_RANGE_FADE_SELF` over the
  margin; the full mesh and every other child of the piece (bay halls, and the marks and doors `CapitalShip` adds, then
  `hide_when_far`) take the nearest level as their `visibility_parent`, and each level the next one, so no level needs an end range. Godot draws a dependent while its parent is hidden for being near or is
  fading, so the full hull stays opaque under the far mesh fading in, and stops only once the far mesh is opaque: never a frame
  with neither, no pop, and no flapping on the boundary, since the fade is a function of distance alone (the hysteresis is the band).
  Only the fading far mesh goes through the transparent pass. A rotor's picture builds its own far mesh, turning with its pivot.
  A hulk's lights (`CapitalHulkLights`) and the switch of the outside lights (`CapitalLights`) dim the far mesh's glow with the rest; the break-up's chunks are cut from the full pieces.
- **By size on screen (M10-T136).** Godot's ranges are meters and know no zoom, so `FarSwaps` multiplies begin and margin by how much
  longer the lens is than 70 degrees. Only the lens counts, not the window's height; at 70 degrees and wider nothing is scaled. The scale
  goes in steps of 2^(1/16) (4.4 %), rounded up, and is let go only 1.5 steps under the one held, so a trembling lens moves nothing and a
  zoom crosses the fade in several steps. At 6 degrees it is 13.5: an Omega's far mesh would come in past the 50 km far plane. A child of
  `FramePasses`, it runs after the cameras and before `FarHulls`, so a cut has its own ranges from its first frame, and it writes to the
  nodes only on a new step. The freighters' far meshes (`HullFarMesh`) are in the same list. Plumes, lifts and gun barrels still end at
  fixed distances.
- **Console.** `capital far [auto|full|far|<level>]` (every live far mesh and every one built after: by distance, never, always the
  last, always level 1, 2 and on), provider
  key `capital.far_mesh`.
- **Measured** (RX 6950 XT, 1920x1080, the HEAD hulls of 2026-11-27; `scripts/far_mesh_probe.sh`): see `docs/assets-capital.md`,
  "Far meshes". At 15 km an Omega draws 3.1 k triangles instead of 17.9 k, a Nova 6.2 k instead of 24.1 k;
  16 capitals 15 to 30 km off 65 k instead of 223 k, in 13 draw calls instead of 23. Under 1 MB of maps a hull.
- **Tests.** Python `test_far_mesh` (a toy hull: budget, outline, thin parts kept and buried ones gone, a closed skin, paint by
  facing, glow, the manifest entry, determinism; the test cruiser's build); GUT `test_far_mesh_range` (swap distances by mode, the
  fade with no gap, the node's range), `test_far_mesh_asset` (every piece's far mesh and its dependents, children added later,
  the console's modes, a hulk's glow, the chunks), `test_far_swaps` (the lens's step on every live node).
- **Known gaps.** The Nova keeps its side outline at 0.949 even at twice the budget (6.2 k): the thinning eats its thin side struts
  first. The full hull's window lights show as sharp dots at range (tiny triangles caught at pixel centres); the far atlas spreads
  them into a faint glow of the same light. Only the Omega has a second level: another hull's would save under 0.005 ms.
- **Babylon 5 (M10-T144, Q219).** One level a piece from 20 km to the far dot, on the shared list of levels (`babylon5_station_ref._add_far`):
  about 40 000 triangles a piece, on a grid of 768 cells (27 m, a pixel on 1 080 lines there). The station is still
  500 to 900 pixels long at 20 km, so the level is smooth (`FarCare.smooth`, `core/far_smooth.py`): its points lie on the hull, each corner
  faces as the hull's own surface round it does and each texel is a weighted mean of the hull's paint there. The drum is one thin sheet with open ends: its skin had
  an inner wall 10 m behind the outer one and hundreds of holes through both, black streaks at the swap. `FarCare.hollow` (`core/far_hollow.py`) takes as solid what
  no line of sight from beside the hull reaches, and `far_backing.with_backs` backs the sheet at the open end. The frame has the same cure for the cone and rings round the
  drum's stern, which were slit from end to end; the backing goes to them alone (`babylon5_station_ref._shells_backed`), since the solar blades would grow thick with it.
  Without the inner walls the frame takes 39 400 triangles, not 59 100. What an eye outside still sees from behind is drawn on both sides (`FarCare.backs`). It keeps the hull's shader
  (`world_detail`), and `StationLights` gives it the floods, the 64 biggest pools of the piece (`StationLightPlan.strongest`). The grid's turrets hang off it
  (`StationGrid.hide_past_swap`). The capital-size mesh that used to be swapped in at 162 km, where it never showed, is now the `mesh.wire` of each piece
  (`core/wire_mesh.py`), so the HUD's lines and an unknown contact's outline are what they were.
- **Babylon 5's shadows and memory.** Each section casts through a twin that only casts (`ShadowLod`): its own import level with an error under the manifest's
  `shadow_lod_m` (100 m, the docking mouth's 8 m), made once at load. It is not the mesh's `shadow_mesh`, which Godot also draws the depth prepass from. After a close
  pass the maps go back to their cold size within 14 s, but `RENDER_VIDEO_MEM_USED` stays about 450 MB up once 8K levels have streamed in: the counters show upload
  staging in system memory (the card's GTT rises, its VRAM falls back), which Godot never frees. A smaller `staging_buffer/max_size_mb` or a streaming budget of 512
  or 256 MB changes nothing; a budget of 128 MB or the low texture set avoids it, and blurs what is near.
- **Babylon 5's limits.** The range is measured to the middle of a 20 km station, so its near end can be 10 km off at the swap. Past 45 km the far prop
  holds the station at 45 km and shrinks it, so a lens of over 2.2 times the usual zoom (under about 35 degrees) sees the full sections from there on.
- **The raider strike carrier (T125).** Its one hull mesh (`far_mesh.add_far_mesh`, a cruiser's share, 2.8 k of 10.4 k) is listed in its manifest's
  `mesh.lods`, swapped in by the framework since it became a `CapitalShip` (M10-T122).
