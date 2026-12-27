# Architecture: Performance, the textured mesh pipeline

Part of [Performance](../performance.md): the textured mesh pipeline and the hull liveries (§17.18, T30b, T30d), and civilian surfaces drawn per part (§18.30).

### §17.18 The textured mesh pipeline (T30a)

History (M4-T31): T30a to T30d built this beside the M3 renderer, so the text below compares with it and names its switches
(`ship_render`, the painted and splat looks of the `sheet` command); T31 removed them. The textured mesh is the only path.

```
tools/procgen/core/mesh.py            Mesh carries a UV per face corner (metres) and a chart id
tools/procgen/core/primitives.py      lathe and box write theirs as they tessellate
tools/procgen/core/uv_atlas.py        charts: the primitives' own, the rest unwrapped by normal regions; the shelf packer at one texel size
tools/procgen/core/raster.py          the atlas buffers: world position, normal, part, material, chart and sharp-edge distance per texel
tools/procgen/core/textures.py        the maps from the buffers: `bake_maps`, paint, wear
tools/procgen/core/markings.py        markings (bands, a stroke font, decals, soot); normal_map.py the grooves and occlusion
tools/procgen/core/image.py           8-bit PNG writer and reader with zlib alone (no Pillow for the maps)
tools/procgen/core/textured_mesh.py   write_textured_mesh: the glb, the four maps with their .import sidecars, the manifest's mesh section
tools/procgen/core/manifest.py        validate_mesh_section: the contract's keys
tools/procgen/styles/__init__.py      Style.panel_lattice (what shade_panels paints, per point) and the wear, groove and hatch parameters
tools/procgen/assets/starfury_aurora.py  markings_for: the pods' bands and squadron numbers, the flanks' letters, the soot
src/rendering/mesh_assets.gd          MeshAssets: a hull's textured mesh with a material per surface (HullPaintMaterial: a hull's plain paint)
src/rendering/paint_meshes.gd (removed) PaintMeshes: the old name, a subclass of MeshAssets until T31 removed it
src/rendering/look_scene.gd           LookScene: the `sheet` command that parks one ship for the look sheets
src/environment/space_environment.gd  settings.ambient_level: the environment's ambient light, live
scripts/look_sheet.sh, look_sheet.gd  the look sheet: every shot and the composed sheet, on the real renderer
```

- **What it is for.** Q29: the renderer moves from Gaussian splats to procedurally textured meshes, and this is the pipeline every hull
  goes through from here (T30b converts the other assets, T31 removes the splats). It is also the contract M5's civilian ships are built
  against: the milestone's plan subsection "The contract M5 builds against" lists the files; this section says how they are made.
- **Charts and the atlas.** A `Mesh` now carries a UV per face corner in metres and a chart id per face; `lathe` writes the arc around
  the axis (at each ring's own radius) against the arc along the profile, one chart with its seam at the first vertex, and `tapered_box`
  (so `box`) one planar chart per side. Both ride through `transformed`, `mirrored` (the corner order flips with the winding) and
  `concatenate` (chart ids are offset, so a mirrored part gets charts of its own). Every other face (the hand-built lofts of the fuselage,
  struts and claws) is unwrapped by `uv_atlas.auto_charts`: regions grown over shared edges while a face stays within 40 degrees of the
  region's seed, each projected onto its mean plane. The packer sorts the charts by height onto shelves at the asked texel size with a
  two-texel gutter and grows the texel by 4 % a round until everything fits; with `fill_rows` (the Starfury) a chart takes the first shelf with room.
  The Starfury's 2 048 px atlas lands at 2.0 cm a texel (2 007 charts).
- **The buffers.** `raster.rasterize` draws every triangle in texture space with 0.6 texel of conservative padding (a sliver still marks
  the texels it touches; a triangle smaller than a texel marks the one under its centroid) and interpolates the world position and the
  part's smooth vertex normal, keeping the part, material and chart ids and the distance to the nearest sharp edge (creases over 35
  degrees and open rims, found by vertex position). `dilate` copies the buffers two texels into the gutters so filtering and the mipmaps
  read paint. Every map is then a function of these buffers, so the paint never depends on how a chart was unwrapped. What is still
  empty takes the color and finish of the charts nearest to it (`raster.fill_gutters`, albedo and ORM, near and far meshes): a small
  mipmap reaches past the gutter, and the hull's mean there made thin dark bars light and sparkling from a distance.
- **The maps.** Colour: `Style.shade_panels`'s own lattice per part (`panel_lattice`, the same cells, lines and tint the splats and the
  painted mesh had, with the part's phase), an inset hatch in some cells, the markings in world space (a band round an axis, text from a
  4 by 6 stroke font stencilled on the side facing a direction, flat decals, soot round a nozzle's mouth) and seeded wear (chips of bare
  metal along the sharp edges, streaks trailing aft from the panel lines, low-frequency grime; a style's `crease_band_m` adds a darker,
  rougher band of that width along every sharp edge and every join between two parts, from its own `band_distance` buffer, the
  Omega's, Q106), written sRGB. Normal: a height field of
  panel grooves and hatch bevels differentiated in texture space and scaled by the metres each texel spans (from the position buffer), in
  the texel's tangent frame with Godot's +Y up; a flat panel centre is (0.5, 0.5, 1). ORM: occlusion from a disk-to-point sum over
  surface samples of the whole hull (12 cm apart, within 0.7 m, every fourth texel and spread between), roughness from the material (rougher
  on the lines, smoother where chipped), metal from the material (bare where chipped). Emissive: the materials' glow colours (the nozzle
  throats, the canopy glass) scaled to the surface's strongest glow, which the manifest carries as `emissive_strength`, black elsewhere,
  written sRGB because Godot's standard material reads the emission texture as colour.
- **The files.** `<asset>.glb` holds the opaque hull as primitive 0 and the glass as primitive 1 (a glb vertex per mesh vertex and UV,
  the parts' smooth normals, no tangents: the importer makes them with `ensure_tangents`), beside `<asset>_albedo.png`, `_normal.png`,
  `_orm.png`, `_emissive.png`, each with a `.import` sidecar the generator writes (VRAM compressed, mipmaps, the normal map flagged, the
  albedo and emissive packed for colour and the data maps for data, 3D detection off), so a fresh import never lands at the lossless
  default. The manifest's `mesh` section (validated by `validate_mesh_section`) names them. The painted mesh (`_mesh.glb`, `paint_mesh`)
  is still written beside them until T31.
- **Godot.** `MeshAssets.for_asset` gives the textured mesh when the manifest has `mesh` (one material per surface: the
  albedo, the normal map, the ORM map's three channels, the emission map at the surface's strength, glass alpha-blended and two-sided at
  one minus the transmittance), else T27's painted mesh, cached per file so every copy of a hull shares its materials and the renderer
  instances them (20 textured Starfuries are one draw call per surface per pass; the probe's "painted meshes" phase with `asset=`). The
  hulls are lit by the Forward+ renderer: the rig's lights and `settings.ambient_level` (0.3 of white) on the environment, live. `Ship`
  drew whatever `PaintMeshes.for_asset` returned when `ship_render` was `mesh`; since T31 its `Hull` node always draws
  `MeshAssets.for_asset`.
- **The look sheet.** `sheet <asset> <m> [lit|dark|off] [livery] [view]` (until T31 it also took a look: `splat`, `painted` or `textured`) parks one idle pooled ship ahead of the chase camera
  three-quarters on, hides the player's hull and turns the key star to light the ship from over the camera's shoulder or from behind it;
  `scripts/look_sheet.sh` photographs every look at 8, 30, 150 and 600 m, lit and dark, and the cockpit view, fullscreen with the 3D at
  1 080 lines, and composes `/tmp/m4_t30_<asset>_sheet.png` with each tile's GPU time.
- **Tests**: `test_image.py` (round trips, byte-identical, the filters), `test_uv_atlas.py` (the lathe's and the box's charts, mirrored
  charts, the unwrapper, packing without overlap, texel density within 20 %, the texel growing to fit), `test_textures.py` (the sharp
  edges, the buffers, a sub-texel triangle, the maps' size and depth, the flat normal, the emissive mask, the albedo within the jitter,
  the ORM channels, determinism per seed, the font, a band and a stencil), `test_textured_mesh.py` (the contract's files and section,
  identical bytes per seed, the Starfury's mesh against its painted mesh and OBJ, the maps, the sidecars, the build time printed),
  `test_mesh_assets` (the imported surfaces and materials, the import flags, the painted path for the raider), `test_textured_hull` (the
  player's and a lean ship's hull node, the far dot, `ambient_level` live, the `sheet` command).


#### T30b: the Starfury refined and wing liveries (Q34 to Q37)

```
tools/procgen/core/livery.py          the livery table (Alpha, Beta, Delta, Zeta, the FNV-1a fallback, plain), stripe patterns and number
                                      fields as data, the digit distance-field atlas, the manifest's mesh.livery section
tools/procgen/core/plating.py         Plating per part (rows of varied height, panels of varied length, staggered seams, rivet rows),
                                      weathering from Style.extra, the normal map at twice the atlas, the fine-mesh normal transfer
tools/procgen/core/textured_mesh.py   4-texel gutters, zones in COLOR_0, the paint mask in the albedo's alpha, map_px, fine_mesh
tools/procgen/assets/starfury_aurora.py  render_triangles (a coarse rebuild of the round parts), textured_parts
assets/shaders/hull_livery.gdshader   the textured hull plus the wing's stripes and the ship's number from instance uniforms
assets/shaders/hull_glass.gdshader    the canopy glass: dark, see-through, the cabin's red glow at settings.cabin_glow_level
src/rendering/livery.gd               Livery: a ship's livery from the table (the player is Alpha 01), applied to a hull node
src/rendering/mesh_assets.gd          the livery and glass ShaderMaterials, the table as uniform arrays, the glow setting live
src/ship/ship.gd, src/game/ship_pool.gd  Ship.set_livery; ShipPool.acquire paints a Starfury from its callsign (ALPHA 2: Alpha 02)
src/rendering/look_scene.gd           the `livery` command and provider; the `sheet` command's livery argument
```

- **Why a shader layer.** Every Starfury must stay one material so copies instance (Q35); a texture set per wing would also blow the
  40 MB VRAM bar at 4 096 px. The maps stay livery-free. The glb carries each vertex's zone (fuselage, fittings, upper and lower struts,
  pods, claws, gun mount) in `COLOR_0`'s red, the albedo's alpha marks where paint may go (the hull paint materials, less worn edges and
  markings), and `hull_livery.gdshader` paints a pattern: a short list of stripes, each a band where a linear coordinate of the object-space
  position (`|x|` for a mirror-symmetric one) falls in a range, on some zones, on faces turned one way (the face normal from the position's
  derivatives). The two digits come from a 960 by 128 distance-field atlas of the stroke font, drawn inside number fields (a plane on
  some zones; the centre's y on the point's side, so one field serves an upper and a lower part). The paint is darkened as the base map
  is darker than the hull paint, so panel lines, grime and streaks show through it. The pattern table and the fields are material
  uniforms (from the manifest); a ship sets six instance uniforms: two colours, the number's colour, the pattern's index, the number
  fields' bits and the number. 20 Starfuries of four wings draw in the same 3 extra calls as 20 of one wing.
- **The table.** Alpha: yellow-green and dark blue-grey bands across all four struts; Beta: a blue band round each pod's front and a
  blue nose; Delta: a dark green arrowhead over the back and the upper struts, edged in sand; Zeta: thin red pinstripes and a magenta
  chevron; any other wing a stable pick (FNV-1a of the lower-case name, which `Livery.fnv1a` repeats) of six palette pairs (none red,
  magenta or maroon) and a pattern family no named wing uses (a diagonal sash, solid strut tips, two-tone struts; Q41); no wing the
  plain field grey with no number (enemies, unnamed ships). The base hull carries no colour of its own: T30a's hazard stripes are gone
  (Q41), so any colour is the livery's. Every wing numbers the dorsal deck large and the upper
  left wing small (Q37). The number is the callsign's: the slot in its wing from 1, two digits. A Starfury is painted when the pool
  hands it out (from its callsign) and again when it takes a place in a wing (`WingDirector`: the leader 01, slot n as n + 1), so a
  scenario wing's unnamed members fly their wing's livery. Hulls without a livery table (raiders) get no livery values.
- **The seam for a paint scheme.** A livery is data a ship is handed (`Ship.set_livery`); the player's is `Livery.player` (Alpha 01)
  until a setting or a front-end pick hands it another.
- **Plating and weathering (Q34, Q37).** The uniform world grid is gone from the textured mesh: each part gets a `Plating` from its name
  (mirror images share it) with rows along its longest side; rows vary in height, panels in length, and each row's seams are staggered.
  The grid is still projected along the axis nearest the normal, but measured on the surface with the chart's mean slope, so a slope keeps
  its panel size and a curved chart stays smooth. Rivet rows run beside every seam. Weathering comes from `Style.extra`: streaks trailing
  aft from the seams, smudges stretched fore and aft, speckle, worn edges that show dark primer (`bare_metal` 0: no metal), matte paint.
  The Earthforce hull is a medium weathered blue-grey (sRGB about 90, 97, 111, Q41) so it renders a medium grey under the key star.
- **The shader's derivatives.** Only per-instance values (the pattern, the fields, the number) choose the paths in
  `hull_livery.gdshader`; the zone, the facing and the paint mask are multiplied in, and the digits are sampled with explicit
  gradients, so no derivative or mip choice is taken inside a per-pixel branch.
- **The maps.** The normal map is baked at twice the atlas (4 096 px for the Starfury: the grooves, hatches and rivets at 1 cm a texel),
  from positions interpolated inside each chart; the albedo (RGBA, the paint mask), ORM and emissive stay at 2 048. Gutters are four
  texels of the 2 048 maps. The Starfury's textures take 32.0 MB of VRAM (bar 40 MB): albedo 5.6, normal 22.4, ORM 2.8, emissive 2.8,
  digits 0.02.
- **render_triangles.** The option rebuilds the Starfury's round parts with fewer segments (a binary search on a segment scale) and
  bakes the fine hull's smooth normals into the coarse mesh's normal map (inverse-distance weights of the fine vertices within 12 cm,
  same side of a plate), in the texel's tangent frame. The strut plates and fittings have no segments, so the Starfury floors at about
  18 000 triangles; T30d decides whether the coarse build becomes the default.
- **The cabin (Q36, Q37).** The canopy glass is dark and neutral; its emissive is a dark red cabin glow whose energy is the manifest's at
  `settings.cabin_glow_level` 0.3 and scales with it, fading out by `settings.cabin_glow_view_m`. The cockpit interior's surfaces are grey,
  lit by `MeshMaterials.COCKPIT_GLOW`'s subtle red and the red cabin lamp (`cockpit_light_energy` 1.0).
- **Tests**: `test_livery.py`, `test_textures.py` (plating, rivets, a tilted plate, the groove's handedness decoded with +Y up,
  weathering), `test_uv_atlas.py` (the 4-texel gutter), `test_textured_mesh.py` (zones, the paint mask, the digit atlas, the livery
  section's validation, the real Starfury atlas without overlaps and with even texel density, render_triangles), `test_cockpit.py`
  (Q36); GUT `test_livery`, `test_livery_hull` (Alpha 02 from a callsign, the player Alpha 01, plain without a wing, four wings on one
  material, the command and provider, the glass glow live, the grey cockpit lit red), `test_mesh_assets`.
#### T30d: every other hull textured, the mesh path the default

```
tools/procgen/assets/raider_fighter.py  the raider's textured mesh: its own darker paint, soot, the two engine glows, render_triangles
tools/procgen/assets/nav_buoy.py      the buoy's textured mesh and the beacon's lens (an amber glass collar under the beacon)
tools/procgen/assets/b5_station.py (replaced by babylon5_station.py, M7-T04) the station's drum and frame textured: bands, cargo modules, the command sphere's window rings
tools/procgen/core/markings.py        window markings (rows on a face, rings round an axis) that glow (`_window_cover`); plating.py `wear_scale` for big hulls
tools/procgen/core/textured_mesh.py   chunk cuts (a chunk's faces on the parent's atlas), the normal map's scale
tools/procgen/core/chunks.py          ChunkCut and the chunks' mesh entry; core/pieces.py the pieces' textured meshes
tools/procgen/build.py, __main__.py   one checked build, importable, so build --jobs N runs assets in worker processes
src/rendering/mesh_assets.gd          chunk_mesh: a chunk's glb drawn with its parent's materials
src/rendering/render_piece.gd         a piece's textured mesh, and pieces built without splat levels
src/props/nav_buoy.gd, src/combat/debris_chunk.gd   the textured body on the mesh path, the splats on the splat path
src/rendering/far_dots.gd             the dot's paint from the manifest's mean_albedo
src/rendering/look_scene.gd           the sheet parks the props too: the buoy, a ship's chunks, the capitals, the station
```

- **The mesh path is the default.** `settings.ship_render` defaults to `mesh`; `splat` and `hybrid` stay for comparison until T31. Every
  hull the game draws has a textured mesh: the Starfury and its liveries (T30a, T30b), the raider, the nav buoy, both ships' break-up
  chunks, the capitals and the station's two pieces.
- **Chunks share their parent's maps.** A chunk's glb is the parent's faces of the chunk's parts, cut after the atlas is packed, so its
  UVs are a subset of the parent's and its surfaces carry the parent's surface names; `MeshAssets.chunk_mesh` gives them the parent's
  materials, so chunks and hulls instance together. Each chunk is moved by its offset (for the Starfury, the LOD1 frame's chunk centroid
  plus the shift between LOD1's centring and LOD0's) so it sits where its OBJ sits. `hardpoints.json` `chunks[]` gain `mesh`. A Starfury's
  chunks wear the dying ship's livery (`DebrisPool.stage_wreck` and `burst` take it); raiders' chunks take none.
- **Big hulls.** The fighters' fine detail (rivet pitch, noise scales, edge softness) is sized for a texel of about a centimetre; a capital
  or the station is texelled at tens of centimetres to two metres, where that detail turns to speckle. `Style.extra["wear_scale"]` scales
  it, `extra["rivets"]` 0 drops the rivets, and the styles scale the grooves, hatches and edge wear themselves. Pieces bake the normal map
  at the atlas's size and without occlusion. Window rows are markings (`Marking.windows`, `Marking.window_rings`): dark glass in the
  albedo, a lit share of them in the emissive map at their own strength, which the surface's `emissive_strength` covers.
- **Paint for PBR.** The raider's splat hull (sRGB #A89F96) was chosen bright so the splats read; lit by the renderer it reads near
  white, so its maps take a darker worn grey-brown of their own (`styles/raider.py` `TEXTURED_ALBEDO`), and the station's and capitals'
  tones were darkened into the Starfury's range. The two engine glows are the main nozzles' throats; the nose intakes, which share the
  throat material on the splats, get a dark one of their own.
- **The station.** `StationPieces` draws its pieces textured, without splat levels, so no splat node is made for them. The station scene's fighters still follow
  `settings.ship_render`.
- **Far dots.** A dot's colour is the asset's manifest `mesh.mean_albedo` (linear) lit as a hull's lit side, read once per asset; the
  splats' mean paint only for an asset without a textured mesh.
- **Levels of detail (Q45).** The fine Starfury stays the render mesh and `mesh.lods` stays empty: the coarse build (17 892 triangles,
  its floor) cut the triangles drawn at the 500 battle by 15 % and not the GPU time, and showed facets at 8 m; the importer's levels hold
  the battle at about 2 ms (the milestone's Cycle log, M4-T30d).
- **Building.** `build all` with every textured hull takes about 110 s one asset at a time; `scripts/gen_assets.sh` builds several at once
  (`--jobs`: `PROCGEN_JOBS`, else `nproc` capped at four; about 63 s with four on a 20-thread machine). The bytes are the same either
  way (tested). When a worker dies (an out-of-memory kill, say), the assets it left unfinished are built again in workers of their own,
  so only the one that kills its worker is reported failed, and the exit is nonzero.
- **Tests**: `test_textured_hulls.py` (window rows and rings, the normal map's scale, wear_scale, a chunk on its parent's atlas, the raider,
  the buoy, the station and the capitals, the Starfury's chunk meshes), GUT `test_textured_hulls` (the default, the buoy, a raider chunk,
  a capital and the station drawn textured with no splat node shown, the far dot's colour), `test_render_path` (the capital and station
  looks), `test_debris_pool` (a chunk on the mesh path).

### §18.30 Civilian surfaces drawn per part, and the texture detail setting (T40)

```
tools/procgen/core/seams.py     Feature (Cut, Spoke, Hoop, Path, Hatch, Plates), SeamLayout, Relief
tools/procgen/parts/layouts.py  saturn(), saturn_engine(k), skylark(), narn(), centauri(), brakiri(), brakiri_pod()
Part.seams -> HullPart.seams -> TexturedPart.seams -> Atlas.part_seams -> bake_maps (albedo, normal, ORM)
manifest mesh.surfaces[].detail.low = { albedo, normal, orm }      settings.texture_detail low | high
```

- **Features, not a grid.** A part carries a `SeamLayout`: features in the part's own frame, each a distance on the surface
  (a plane's cut, a seam along or round a barrel, a circle, a polyline, a hatch with optional louvres, plating). The layout
  keeps the frame it was drawn in and is transformed with the part, so placed, turned and mirrored copies need no second
  description. The baker asks it per texel for relief (into the normal map), seam cover (darker paint, rougher), and each
  plate's tone and roughness shift. A seam is 2.2 texels wide (`SEAM_TEXELS`), so it is as thin as each hull's atlas allows.
- **The finish (M10 Q69, T73).** A layout is drawn at full size; the bake wears it at the style's shares
  (`Style.seam_depth`, `seam_width`, `textures.worn_seams`): every groove that share as deep and as wide, ribs and paint-only
  plating as drawn, and the generic grid's grooves, hatches and lines alike. A new style takes the Hyperion's finish by default
  (`styles.SEAM_DEPTH_SHARE` 0.22, `SEAM_WIDTH_SHARE` 0.6, line darkness `SEAM_LINE_DARKNESS` 0.89); the hulls built before Q69
  pin full shares (`styles.LEGACY_SEAMS`, and `LEGACY_LINE_DARKNESS` 0.55 where a style relied on the old default) until T74.
- **Plating.** `Plates` cuts fields into rectangles by rounds of uneven splits (never under `min_m`), hashed from the seed:
  mixed sizes, no rows, no stagger. A plate's tone is a share of the paint's own value, so base colours stay T39's. Plating
  mirrors across the part's centre plane. `scatter` draws only a share of the plates, standing proud (hatches).
- **Levels.** A feature is major (1), full (2: the references' seam density, hatches, ribs, louvres) or plating (3). A civilian
  hull is baked twice from the same atlas: the full set (`<id>_albedo.png` ...) with every level, and the low set
  (`<id>_albedo_low.png`, `_normal_low`, `_orm_low`) with the major features alone. The emissive map and the mesh are shared.
  A model without layouts (the turrets) has one set.
- **The setting.** `settings.texture_detail` ("Texture detail" since M7-T24, `high` by default, in the Video group) picks the set
  for every ship, and for the station's hull (M7-T24, §20.6). The loading is general: `MeshAssets.map_file` reads a surface's `detail` entry, a hull written with one
  set ignores the setting, and the paint, livery and glass materials all take their maps through it. Only the civilians
  have both sets so far; the Starfury, the raider and later hulls join when their generator passes `detail_levels`.
  Materials with a second set are remembered and take the other set's maps when the setting changes, so it is live and
  every copy still shares one material. Only the set in use is loaded.
- **The generic grid.** `Atlas.grid` (on by default: fighters, props, rocks) replaces the styles' `panel_grid` switch; the
  civilian writers pass it off and compute no `plating_for`.
- **Cost.** No triangles and no change to video memory (one set is bound); three more PNGs a hull on disk and a second bake
  (a Saturn builds in about 60 s instead of 40 s).
