# Architecture: Factions and capital ships, far meshes for capitals

Part of [Factions and capital ships](../capital-ships.md): what a distant capital is drawn with (§22.15).

### §22.15 Far meshes for capitals (T89)

Godot's import levels of detail cannot thin a hull made of many small boxes (each box keeps its twelve triangles): an Omega drew
its whole 17.9 k triangles at 1, 3 and 15 km alike. Every capital piece now carries a far mesh of about 3 k triangles for an
Omega-size hull, drawn past a swap distance instead.

```
tools/procgen/core/far_mesh.py      the far mesh of a built piece: shape, paint, outline check, manifest entry (run by core/capital.build)
tools/procgen/core/far_floor.py     how close a far mesh must stay (Q145): the outline floor of its swap, the large-shapes check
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
- **What is bright on the bow (Q336).** The Omega's near level keeps what lights the bow from afar, at no draw call and ten triangles. No
  window is lit there: it is the 3 m bevel down each shield's front edge, which flashes when the star stands right, and the pale name
  board. `FarLevel.kept` lays such faces over the skin as they are (a grid cell of 2.2 m rounds them off), and `FarLevel.marks` paints the
  marks into the level's maps (`core/far_marks.py`: a picture as it is, a name as its bare board; no single letters, none of
  one faction's marks). A glow map would shine on the dark side too. The far mesh has neither, so they fade out with the near level (12.2 to 14.9 km).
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
- **Babylon 5 and the raider strike carrier (T125).** Both have far meshes for the HUD's wireframe (§18.20). The 8 km station's two
  pieces (its generator removed in M10-T141; `babylon5_station_ref` writes its own) took 9 000 triangles on a grid of 768 cells: its frame's thin solar arrays, edge
  on in the front view, hold the 0.95 outline only there (frame 9.5 k, drum 4.4 k, against 31 k and 28 k). Their files end in
  `_distant`, since `far` names the station's own farthest section tier. `RenderPiece` swaps them in at 63 km, beyond the
  camera's far plane, so the station draws as before. The strike carrier's one hull mesh (`far_mesh.add_far_mesh`, a cruiser's
  share, 2.8 k of 10.4 k) is listed in its manifest's `mesh.lods`, swapped in by the framework since it became a `CapitalShip` (M10-T122).
