# Architecture: Performance, rocks and the splat comparison

Part of [Performance](../performance.md): rocks and mines as static rows, and the splat-against-mesh comparison (§17.16, §17.17).

### §17.16 Rocks and mines as static rows (T29)

```
src/world/static_rows.gd            StaticRows: the rows with no node (rocks by RID, mines), registered once, moved by their world's rebase
src/combat/hit_broad_phase.gd       + keep / kept_pairs: hulls that stay put kept in a grid of their own between calls
native/src/hit_sweep.rs             + ScsHitSweep.keep / kept_pairs, the same grid natively
native/src/contact_field.rs         + set_friendly_row; statics(..., faction, ...) hides other sides' mines (Q27)
```

- **What it ends.** T07 gave each rock a bare marker node with a `Damageable`, so the contact scan's members, the hit resolver's
  gather and the ram resolver's gather walked 1 000 rock hulls every tick (the ram resolver built a Dictionary for each), and the
  rocks were contacts that filled turrets' and fighters' lists. Measured on T29's base: about 8.5 ms a tick at `typical` 58 and
  10 ms at `battle` 100. Now no rock and no mine has a node, and no per-tick path walks them.
- **The store.** `StaticRows` (static, like `ContactScan`'s caches) keeps id, position, radius, faction, `BodyKind` and owning
  world per row, in registration order. `register` and `unregister` (or `unregister_many`, one pass) are the only ways in and
  out; `ContactScan.register_static` and its siblings now call them, so T09's API is unchanged. `version` changes with any row;
  `solid_version` only when a solid row (kind `STATIC`) does, so a mine coming and going never rebuilds the rocks' grids. A row
  belongs to the `WorldFrame` it was registered with: `WorldFrame.rebase` calls `ContactScan.shift_statics(shift, self)` (T09's
  line), which moves only that world's rows, once. Ids are unique and never instance ids: a rock's is its body's RID id, a mine's
  comes from `StaticRows.new_id` (`rid_allocate_id`, so no RID shares it either). `registrations` and `solid_builds` are the work
  counts the tests read.
- **Rocks.** `AsteroidField.build(rocks, space, world)` registers each rock (kind `STATIC`, neutral, its radius) as it makes the
  RID body, and `free_bodies` removes the rows with the bodies. The field keeps only its multimesh node; `on_rebased` still moves
  the RID bodies (a node rebase does not reach them), the rows move with the world.
- **Fields.** `AsteroidBelt.build` also registers the box round its rocks (`StaticRows.register_field`: one rock's id, the box from
  that rock, the count, the rocks' usual size). `SimCore` hands the fields to the capital brain with the rows (`set_rock_fields`), again only when
  `version` changes, and a field goes with its rock (§22.22).
- **Live rocks (M6-T21).** Only the rocks a rigid hull could reach soon are live Jolt bodies (`RockBodies`, shared by the
  stand-ins' field and `AsteroidBelt`): each tick, late (just before `sync_out`), the native `ScsRockStream` sweeps the core's
  rigid rows, seen in the owner's frame and moving against the rocks at the World's rest velocity, over a grid of the rocks
  that no rebase or drift changes. A rock within `0.25 s` of motion plus 20 m of a hull comes to life; one is demoted once no
  hull has been within that reach plus 10 % for 30 ticks (a hull destroyed against a rock leaves the rows before it leaves
  Jolt). A dormant rock keeps its body with layer and mask 0, never moved, so `on_rebased` and every drift place only the live
  ones; a rock that comes back is placed under its owner exactly as one that lived along. The bodies stay in Jolt rather than
  leaving its space so no body is made again: Jolt orders contacts by body id, so the battle's bits hold. The hit sweep, the
  rams and the scan read the rows, never the bodies, so nothing about a hit or a ram on a rock changes.
- **Mines.** `MineStandin` registers every mine in play (kind `MINE`, its layer's faction, the trigger's 50 m as its radius, the
  director's world) when the belts are laid; a mine that goes off is unregistered at once, and laid again 10 s later it is
  registered again with the same id at its place. Leaving the tree (`remove_mines`, the director's `clear`) unregisters the
  rest. Mines are not solid rows: rams pass them, and the row (as big as the trigger) is not what a bolt hits. A touch, a shot
  at the 3 m body (the hit resolver keeps the belts' mines in its rock grid, after the rocks, M7-T64) or a blast sets one off.
- **The scan.** Both paths append the static rows whole after the node rows (`append_array` of `StaticRows`' columns and of
  constant columns cached per `version`), so the GDScript reference does not walk them either; the registry gets
  `set_statics` only when `version` changes. Rows of kind `STATIC` and `MINE` stay out of every contact list (T09); turrets'
  retargeting and the fighters' nearest-k no longer see rocks at all.
- **Mines by faction (Q27).** `statics_for(own, at, faction, k)` keeps a rock for everyone and a mine only when its faction is
  friendly to the asking one (its own included, `Factions.relation` FRIENDLY): a side steers round its own and its friends'
  mines and never knows where an enemy's are until they go off (and then they are gone from the rows). The GDScript path builds
  a per-faction flag row once per scan; the native field gets the same flags per faction (`set_friendly_row`, built from the
  same relations, like T05's hostile rows) and filters inside `statics`, so the two give the same statics bit for bit
  (`test_contact_field`, four sides with one friendly pair).
- **Bolts on rocks.** `HitBroadPhase.keep(mids, reach)` holds hulls that do not move; `kept_pairs(bolt_mids, bolt_reach)` gives
  exactly what `pairs` would with those hulls, in the same `bolt * hulls + hull` order, from the same five-level grid built once
  (on each path when first asked after a `keep`). The hit resolver keeps `StaticRows.solid()` there and calls `keep` again only
  when that changes (a rock added, removed or rebased). Per bolt it takes the earliest of its node-hull hit and its rock hit
  (a node hull on a tie). A rock is a sphere of its radius swept by the bolt's hit radius (`SweepMath.segment_sphere`, which is
  what the old marker's capsule of zero length did); any bolt of another faction stops on it (the marker's `hit_by_anyone`),
  is spent, throws sparks and emits `hit_resolved` with the rock's row id as the target; nothing breaks. The impact flash that
  hung on the marker is gone (there is no node to hang it on). `hulls_last_tick` and `static_pairs_visited` are the work counts.
- **Ships into rocks.** The ram resolver keeps its own kept grid of the solid rows. Each tick every rigid hull asks it for the
  rocks within half its move plus its bounding radius plus `RamResolver.MARGIN_M` (the removed GDScript `RamBroadPhase`'s margin until M4-T42); each candidate goes through the same swept
  test as a prop (any touch rams), with a hull per rock made on first contact and kept (a sphere of the rock's radius,
  invulnerable, `SOLID_MASS_KG`), so the outcome is the old marker's: the ship takes the whole closing speed, the rock nothing.
  Jolt's own bounce off the RID body is unchanged (its contacts never named a rock: the RID body has no object id).
- **Why nothing changes for fighters.** Furball, spread and transit have no rocks and no mines, so the rows are empty, the kept
  grids answer nothing and every contact list is what it was; the seeded outcomes matched the base with `perf_native` on and off (before M4-T37).
### §17.17 Splats against meshes: the render comparison (T27)

History (M4-T31): this subsection records the comparison that led to Q29. T31 removed the point-cloud side and the painted mesh
(`core/paint_mesh.py`, `PaintMeshes`, `PaintMeshLights`, the paint shaders, `settings.ship_render` and `ship_mesh_beyond_m`);
`scripts/render_compare.sh` stays as the scene measurer, without its render argument, and `RenderPiece` draws only the textured mesh.

```
tools/procgen/core/glb.py              a binary glTF writer (and a reader for tests): positions, normals, one UV set, a material a primitive
tools/procgen/core/paint_mesh.py (removed) the painted mesh: a hull's parts as one glb, the paint codes in the UVs, the manifest's paint_mesh (T31)
tools/procgen/core/pieces.py           a big piece both ways: splat levels centred on their own centroids, and its painted mesh
tools/procgen/assets/b5_station.py (replaced by babylon5_station.py, M7-T04) the Babylon 5 station stand-in (shape only): a turning drum and a stationary frame, 8 km
tools/procgen/assets/capital_hulls.py  the capital stand-ins' boxes as splats and painted meshes
assets/shaders/paint_mesh*.gdshader*   the paint shader: Style.shade_panels and GDGS's relight factor on the GPU
src/rendering/paint_meshes.gd (removed) PaintMeshes: loads a painted mesh and puts one shared paint material on each surface (T31)
src/rendering/paint_mesh_lights.gd (removed) PaintMeshLights (under Main): the light rig's 8 lights into every paint material, each frame (T31)
src/rendering/render_piece.gd          RenderPiece: a piece's splat levels (by projected spacing) or its painted mesh
src/perf/standins/station_standin.gd   StationStandin: the station's two pieces, the drum turning
src/perf/station_scene.gd              StationScene (under Main): the station, 10 capitals, 80 fighters, the planet; `station_scene near|far|off`
scripts/render_compare.sh              one scene one way, fullscreen, the 3D at 1 080 lines, measured like the fullscreen check
scripts/probe_draw_calls.gd            what one hull costs in Godot's draw calls, by kind
```

- **What it is for.** Q24: whether the big battles are cheaper drawn as Gaussian splats or as polygon meshes at the same shapes and
  detail, measured on the maintainer's GPU, so the maintainer can decide whether splats stay. The simulation does not depend on it.
- **The painted mesh.** The splats are sampled from the parts' meshes and painted by `Style.shade_panels`; the generators now also
  write those meshes (the hull parts the fallback OBJ holds, so the same triangles and bounds) as `<asset>_mesh.glb`, with each
  vertex's part phase and material as whole numbers in its UV (`u = px + 97 py`, `v = pz + 97 material`, the phase in 97ths of a
  panel as `_phase` already quantises it). Vertices are split per material; opaque faces are one primitive and see-through faces
  (canopy glass) a second, so a ship is one opaque surface. The manifest's `paint_mesh` holds the material table (linear albedo,
  paneled, transmittance) and the panel grid. Godot's scene importer builds the mesh's levels of detail; the mesh is drawn with
  the engine's LOD and no instancing of our own (see the cycle log for what the renderer does with many copies).
- **Paint and light like the splats.** `paint_mesh.gdshader` is unshaded and does the splats' sums itself: the panel lines and
  per-panel tint of `shade_panels` on the lattice projected along the normal's dominant axis (a different hash for the tint, the
  same ±jitter; lines faded to their mean once a panel is a few pixels across), then GDGS's relight factor over the same 8 lights
  (`PaintMeshLights` packs the rig's lights in GDGS's layout) with `relight_unlit_level`, `relight_ambient` and
  `relight_light_gain`, applied before the sRGB to linear step as GDGS applies it. Own lights (the cabin glow, the top lamp) are
  not on the mesh.
- **The switch.** `settings.ship_render`: `splat` (as before), `mesh` (every ship draws its painted mesh: a lean AI ship through its
  one hull node, which already drew the fallback mesh, so the node diet holds; the player's ship through its fallback node, the
  depth proxy hidden), or `hybrid` (splats near, the mesh past `settings.ship_mesh_beyond_m`, 400 m, back a tenth inside, decided
  by the `LodSwitcher` beside the far dot). Far dots stay on every path. The cockpit view keeps the OBJ it was built around. It
  applies live.
- **The pieces.** A capital stand-in draws its box (the bench's), or with `set_look` the `capital_hulls` box as splats (1/300 of
  the length apart, so about 60 000 a class, two coarser levels) or as its painted mesh (12 triangles). The station stand-in
  (`b5_station`, from `docs/design-references.md`'s proportions: drum 1/9 of the 8 km length across and 42 % of it long, reactor,
  truss spine, funnel with three pairs of vanes, the top bar with its cargo modules clear of the drum, the command sphere with its
  ring, arms and masts, the forked bow) is two pieces, each four splat levels (4, 8, 16, 32 m; 1.38 million splats at LOD0) and a
  painted mesh (10 000 triangles). A `RenderPiece` shows the coarsest level whose spacing projects to 2 px or less at its nearest
  point. The drum turns at 0.148 rad/s (1 g at its radius) each frame.
- **Levels for the lines drawn.** `LodSwitcherMath.render_height` is the window's height times its 3D scale; the `LodSwitcher` and
  `RenderPiece` pick levels from it, so a 4K window drawing the 3D at 1 080 lines (the fullscreen check) picks for 1 080 lines.
- **What was found** (the milestone's Cycle log, "T27 render comparison"): the painted meshes cost 2 to 3 times less GPU time than the
  splats wherever hulls are on screen, with the same draw calls and render CPU time; neither path binds the big battles today. A splat
  node adds no draw call (GDGS draws in its compositor effect); the depth proxy adds one per ship (its material is per node, so the
  renderer cannot instance it) at full triangles. Godot's Forward+ renderer instances identical painted meshes on its own.
- **Tests**: `test_paint_mesh.py` (the glb round trip, the codes, a vertex split per material, glass apart, the fighters' meshes hold
  their OBJ's triangles and their splats' box, deterministic), `test_render_pieces.py` (the station's two pieces, levels and
  centroids, 8 km and a ninth across, the drum on its axis and clear of everything stationary, the capital boxes), `test_paint_meshes`
  (the imported mesh, its materials from the manifest, the codes survive the import, the lights packed as GDGS packs them, a piece's
  level) and `test_render_path` (the switch live on an AI ship and the player's, hybrid with its hysteresis, dots on the mesh path,
  a capital's three looks, the station both ways with its drum turning).
