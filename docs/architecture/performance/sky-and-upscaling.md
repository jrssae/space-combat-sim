# Architecture: Performance, the sky, per-ship passes and upscaling

Part of [Performance](../performance.md): the sky without splats, splat removal, the per-ship pass, anti-aliasing and upscaling (§17.19 to §17.23).

### §17.19 The sky without splats (T30c)

History (M4-T31): T31 removed the sky's point-cloud file, `environment_fallback.tres` and the `fallback` command; the star file and
the panorama are written byte for byte as before.

```
tools/procgen/core/panorama.py        equirectangular helpers: pixel directions, Gaussians composited on the sphere, sRGB, the PNG and its .import
tools/procgen/assets/sky_default.py   the star file (sky_default_stars.f32) and the nebula panorama; the PLY stays until T31
src/environment/star_point_math.gd    StarPointMath: a star's footprint and dimming, the running lights' rule with the radius an angle
src/environment/star_field.gd         StarField: one MultiMeshInstance3D, one instance per star, under SpaceEnvironment
src/environment/sky_manifest.gd       SkyManifest: the star file's name, count, layout, disc radius and floor, and the panorama's name
src/environment/sky_follower.gd       SkyFollower: keeps the star field on the camera (no centroid offset any more)
src/environment/space_environment.gd  the panorama on the environment's sky; the `sky` command and provider
assets/shaders/star_point.gdshader    a star as a camera-facing point with a 1 px floor
```

- **What it is for.** Q29: the sky was the last splat node in the scene (12 000 star splats and 4 000 nebula splats). The stars are now
  points, crisp at any resolution, and the nebula is a picture on the environment's sky, so the sky costs one draw call plus the sky pass.
- **The star file.** `sky_default_stars.f32` holds one record of seven little-endian float32 per star: the unit direction in the Godot
  frame, the colour tint (largest channel 1) and the brightness. The manifest's `star_field` names the file, the count, the layout, the
  disc's angular radius (`radius_mrad`, 0.5) and the floor (`floor_px`, 1). The stars are the splat sky's own, drawn from the same seed.
  GDGS decodes a splat's colour from sRGB before it composites (`gaussian_composite.glsl`), so the tint and the brightness come from
  the decoded colour `c = srgb_to_linear(rgb)`: the tint is `c / max(c)` and the brightness is chosen so a point delivers the light its
  splat did at the reference height (1 080 lines at 70 degrees, GDGS's 0.3 px² dilation included):
  `L * pi/3 * rho^2 = max(c) * 2 pi (sigma^2 + 0.3 / f^2)`. Measured on the GPU (a bare scene, linear tone map, 2 621 stars in view)
  the points deliver 0.85 of the splats' light; the rest is GDGS's halo beyond the model.
- **Drawing a star.** Each instance's basis Z is its star's direction and its origin is the node's, so the shader reads only rotations
  (`mat3(MODELVIEW_MATRIX) * Z`): the camera turns inside a fixed sky and no camera offset can shift a star. (`NODE_POSITION_WORLD` and
  `MODEL_MATRIX` include the instance transform in a multimesh, so a position-based direction comes out zero.) The point is placed just
  in front of the far plane (reversed depth 1e-9), unshaded and additive, depth-tested so a hull hides it, writing no depth so the lens
  flare (open where the depth is still 0) and the motion blur still read the pixel as sky. Its footprint is the disc's, never under the
  floor; under the floor it is dimmed by (disc / floor)^2, so its light is the same at every render height (`StarPointMath`, the running
  lights' rule of Q26). It is drawn as a soft round point, a Gaussian 0.7 of its footprint wide cut at three widths (2.1 px for a
  floor-sized star), so its summed light holds within 2 % and its brightest pixel varies under 2x as it crosses pixel centres and
  corners (a 2 by 2 px square's varied 4x, and shimmered). The nebula dims the stars behind it (Q42): the vertex shader samples the
  panorama's alpha in the star's direction (`StarPointMath.panorama_uv`, mip 3) and multiplies the star's light by one minus it. The node carries a `custom_aabb` round the camera so it is never culled, and its material draws first among the
  transparent surfaces.
- **The panorama.** The nebula's Gaussians are composited far to near at half size (2 048 by 1 024, each projected to its angular
  covariance on the tangent plane) and enlarged to 4 096 by 2 048, in Godot's `PanoramaSkyMaterial` convention (the centre looks
  toward +Z, +u turns toward -X; checked on a GPU by rolling the image half a turn). Its RGB is the gas as GDGS showed it: the raw
  colours composited, then decoded from sRGB per texel (`decode(C / a) * a`), with no gain and no tone curve. Its alpha is the gas's
  opacity over the stars: 0.8 (`NEBULA_STAR_OPACITY`) times the gas's brightness over its 99.9th percentile, so the densest-looking gas
  passes a fifth of a star's light and only the brighter stars shine through. Both are dithered by one level (seeded, empty sky left
  black) so the dark gradients do not band. The stars are not painted into it. It is written by `core/image.py` (no Pillow) with a
  `.import` sidecar: VRAM compressed as BPTC with mipmaps, 11.2 MB.
- **Godot.** `SpaceEnvironment` reads the manifest, loads the star file into `StarField` and puts the panorama on the default environment
  (`background_mode` sky, a `PanoramaSkyMaterial`, radiance 32 px). Reflections from the sky are off, so the hulls keep the look they were
  approved with on the black sky; the ambient is still `settings.ambient_level`. Without the generated asset it warns and the sky stays
  black with no stars. `use_fallback_sky` keeps its group and flag for `SplatStatus`, but the sky is the same either way; T31 removes it
  with `environment_fallback.tres`. `sky <stars|nebula> [on|off]` hides a part for measures (a hidden nebula dims no stars; with no panorama, `sky nebula` answers
  "missing"); the `sky` provider says what is loaded.
- **Tests**: `test_panorama.py` (directions, compositing, the seam, resize, the dither, the PNG and sidecar), `test_sky_default.py` (the
  star file's layout and records, the same stars as the splats, each star's decoded colour and light against an independent decode,
  blue and orange stars kept, a lone gas splat shown as GDGS shows it, the panorama's size, its alpha rising with the gas, its light
  centred within 10 degrees of the splat sky's centroid, no star pixels in it, no Pillow), `test_star_point_math` (the floor, the dimming,
  equal light at 1 080 and 2 160 lines, the soft point's light and flicker across pixel offsets, the panorama mapping, parity with
  `RunningLightDimming` and the shader's constants), `test_sky_manifest`, `test_environment` (one instance per star, the material, the
  nebula's occlusion wired and switched, no splat node, the panorama, no generated asset, the follower, the command), `test_post_effects`
  (the flare's open-sky rule against the star shader's depth modes). That a hull hides a star, and that the flare and blur see open sky
  through the stars, is (H): no pixel test runs headless.

### §17.20 Removing Gaussian splats (T31)

History (M4-T31, Q29, Q30): the last splat code went. Every hull, chunk, buoy, capital and the station is the textured mesh of
§7 and §9, and the sky is §17.19's.

```
removed  addons/gdgs_scs/ (the fork, its LICENSE and PATCHES.md; the plugin line and the [gdgs] section of project.godot)
removed  src/rendering/{splat_budget_math,splat_lighting_loader,splat_pose_sync,paint_mesh_lights,paint_meshes}.gd
removed  src/ship/{splat_lod,hull_depth_proxy}.gd, assets/shaders/{hull_depth_proxy,paint_mesh,paint_mesh_glass}.gdshader*
removed  assets/environment/environment_fallback.tres (removed), scripts/sync_gdgs_fork.sh (removed), the F4 action debug_toggle_fallback_mesh
removed  tools/procgen/core/{ply,lighting,frames,paint_mesh}.py; the splat halves of sampling.py, chunks.py and pieces.py
renamed  splat_status.gd -> render_status.gd (RenderStatus); splat_light_rig.gd -> light_rig.gd (LightRig)
added    tools/procgen/core/rotations.py (the sky's quaternions); MeshAssets.read_manifest
```

- **One hull node.** `ship.tscn` has one `Hull` `MeshInstance3D`: the asset's shared textured mesh, or, while the cockpit interior is
  shown, the hull's OBJ with its canopy glass and window frames cleared (the cockpit view the maintainer approved). `NavBuoy` has one
  `Body`, a `DebrisChunk` one mesh node. A lean AI ship has 11 nodes of its own besides its guns (was 16).
- **`LodSwitcher`** keeps only the far dot; `LodSwitcherMath` keeps `far_dot`. `RenderPiece` draws its piece's textured mesh.
- **Console.** `lod`, `fallback` and `relight` and the `lod` provider are gone. `render` is `RenderStatus`: `renderer`
  (`forward_plus`, or `headless`), `fps`, `frame_ms`, `draw_calls`, `triangles`, `vram_mb`, `far_dots`, `gpu`, `gpu_ms`. The `sheet`
  command lost its look argument.
- **Settings removed:** `splat_lod_bias`, `splat_relight`, `relight_ambient`, `relight_unlit_level`, `relight_light_gain`,
  `splat_hero`, `splat_budget`, `own_lights`, `top_lamp_energy` (the top lamp's glow is the lens's emissive texels now),
  `hull_splat_sync`, `hull_depth_proxy`, `ship_render`, `ship_mesh_beyond_m`. A saved settings file that still names one is read
  as before; the key is ignored.
- **Generators.** The manifest lost `lods`, `hero`, `paint_mesh`, `sampling` and `counts`; `files.fallback_mesh` is `files.obj`;
  `kind` defaults to `asset`; the top-level box bounds the hull mesh. Surface samples stay: they centre each hull, keep the markers
  clear of it, place the chunks (now on the full-detail samples, millimetres from where M3's coarser level put them) and feed the
  occlusion and normal bakes. The sample streams are named `surface` (by sampling noise the hull centroids move 1.5 to 4 mm and
  the chunk centres up to 27 mm, each a pure translation).
  `--spacing` left the CLI (`--option spacing=...` still works). The sky's star file and panorama are byte-identical to T30c's.
- **What stays history:** the milestone files, the Cycle log, the handoff docs, `docs/research-notes.md` under its "Gaussian splats
  (historical)" heading, and the History lines of §17.10, §17.17 to §17.20 here.

### §17.21 The frame's per-ship work in one pass per subsystem (T36)

As built (M4-T36, Q56, refactor findings 2, 3, 7, 9, 12 and 13). The frame's own work (`_process` and the canvas, the engine's
`TIME_PROCESS`) grew with the ship count while the tick's budget never looked at it: at `battle` 500 its worst second was 25.7 ms
(in-callback timers: the HUD 11 ms, the LOD switchers 0.84, the far dots 0.80, the plumes 0.70, the engine sounds 0.64, the muzzle
flashes 0.45, the hit flashes 0.15). Each subsystem is now one pass over its ships a frame:

- **`FramePasses`** (`src/rendering/frame_passes.gd`): one node for the game, the autoload `FramePassesNode`, run before the
  default priority, so tests and scenes without `Main` animate from their first frame and the light rig still picks from this
  frame's levels. It walks four lists: the plumes of ships in play and shown (`ThrusterVisuals.frame_update`; an instanced ship leaves the list while
  hidden, and once every level is within `SETTLE_LEVEL` of its target the levels are set to the targets and the plumes are left
  alone until the flight output changes), the muzzle flashes that are showing (`trigger` adds one, it leaves when idle), the hit
  flashes that are showing, and every `LodSwitcher` with the camera and the view's scale read once (`decide`). A node takes part
  only while `can_process()`, as its own `_process` did. No node of a lean ship processes each frame (`test_frame_passes`).
  Console provider `frame` (`plumes_us`, `flashes_us`, `impacts_us`, `lod_us` and the lists' sizes).
- **Hit flashes** (`ImpactFlash`): one `MeshInstance3D` per hit, the flash quad (the 6 to 10 mesh sparks are gone; the `FxPool` hit
  burst is the spark effect). When over it leaves the ship for a pool kept under `FramePasses` (up to 256), from which
  `ImpactFlash.create` hands it out again, so a hit builds no node once the pool has filled.
- **Far dots** (`FarDots`): a ship's paint and hull radius are read when it turns into a dot and the identity rotations once per
  slot; a frame writes each dot's place, paint and size; `add` and `remove` queue one refresh at the frame's end, so ships turning
  together cost one and a ship that turns is drawn as a dot the same frame.
- **Engine sounds** stay as they were (two players on every watched ship, `_update_engines` walking them all, 0.64 ms a frame at
  500): refactor finding 7 is M5-T19's engine voices (`EngineVoices`, a cap with the player's ship first and the nearest next),
  taken at M5's rebase onto M4; T37 checks the per-ship audio node count after it.
- **The HUD radar**: `Main` gathers the radar's contacts straight from the targetables (`RadarContacts`, the same set as
  `TargetingController.candidates()`, without a `TargetInfo` each or the range sort), `RadarModel.plot` places them on the sphere
  into packed arrays (`RadarPlot`) ordered by a native int64 sort key (bit for bit the old GDScript `RadarModel.dots`, removed in M6-T18, but for two
  ranges equal to a millimetre), and `HudRadarPainter` draws every stalk in one `draw_multiline_colors` and every plain dot in one canvas multimesh (the
  cockpit octagon's dark backings in another); rim and selected dots are drawn one by one. `HudFrame.radar_dots` is built from
  the plot when read. The player's candidate list is built only when something cycles it (M4-T34's refresh on read).
- **The debug overlay** text is rebuilt every `Main.OVERLAY_INTERVAL_S` (0.1 s) while it shows.
- **`RenderScale` is gone**: the splat sorter's tile cap rendered a 6K window's 3D at 0.86; the 3D is now at the window's full
  resolution (a manual scale stays T26's).
- **Motion blur** (checked, unchanged): hulls write depth (`depth_draw_opaque`) and blur by the velocity buffer; the sky, the star
  points and the additive markers write none (`depth_draw_never`) and blur by the camera's turn. Nothing depended on the removed
  hull depth proxy; `motion_blur.glsl`'s header comment no longer names it (fix round 1, so T37's doc-drift item is done).

The worst second's process work at `battle` 500 fell from 25.7 to about 10.5 ms, at 300 from 20.2 to 11.3 ms (the M4 Cycle log, M4-T36).

### §17.22 Anti-aliasing and motion vectors (T38)

T38 adds the anti-aliasing setting and the motion vectors TAA needs (§7.6). For the performance side: SMAA is the default as a
look call the costs allow; with the 3D at the 6K window's own size it costs 0.37 ms of GPU over `off` at `battle` 300 (3.20 against
2.83 ms, frozen-scene turns) and about 160 MB, while TAA costs 2.7 ms and MSAA 4x 0.9 ms and 1.1 GB (the full tables, scaled and
native, are in the M4 Cycle log). Under TAA the bolt slot check walks every bolt slot once a frame in
GDScript (measured 0.8 ms a frame at `battle` 500's 2 300 bolts, against 0.09 ms for the bolt pass without it); T37 or a later
native task can move it into the core's `bolt_transforms`, which knows when a slot changes hands. Under TAA the frame also costs
about 1 ms more CPU elsewhere (Godot's own motion-vector bookkeeping). FSR 2.2 (T40) reuses the same motion vectors.

**Sparkles on distant hulls.** An edge, bevel or strut thinner than a pixel is caught by one pixel in one frame and by none in the next, so
its highlight blinks along the seams; no anti-aliasing mode calms it (MSAA makes it worse: more thin faces are caught, each at full
light). `SparkleGuardEffect` (`settings.sparkle_guard`, on by default, Video page; console `sparkleguard`; `AntiAliasing` switches it) holds
each hull pixel to the second brightest of its eight neighbors, in the picture before tone mapping and bloom, and spreads
the light it takes off over the pixels around it: a lone bright pixel goes, a line, an edge or a face stays, and the hull is as bright as before.
It fades in where a pixel covers 3 to 8 cm of hull, so near hulls keep every detail. It runs between
the sky and the transparent things, so lamps, bolts, flames, stars and far dots, which are drawn later, keep their light; under MSAA the
picture exists only after them, so there it runs last and spares only what writes no depth. Under TAA and FSR 2.2 the bolts are
opaque and count as hull: one a single pixel large loses light. The cost is two compute passes and one more picture (8 bytes a pixel: 16 MB
at 1080 lines). `scripts/sparkle_probe.sh` films a hull with and without it (`SPARKLE_ARGS="guard=off"`) and counts the sparkles.

**White flashes on distant hulls.** Far off, a plate is seen at one angle, so a deck lit up white at once as the ship turned through the sun's
mirror angle. The hull shaders (`hull_edge_on.gdshaderinc`, `hull_afar`) fade the clear coat out and roughen the skin to at least 0.75 while the
ship's length (`hull_size_m`, from `MeshAssets`) goes from 2 to 1 times the picture's height, never nearer than where the picture spans 130 to 260 m.
A shader takes its derivatives and reads its maps before any `discard`: next to a pixel thrown away both are garbage on some cards.

### §17.23 Upscaling (T40)

T40 adds the upscaler and preset settings (§7.7). For the performance side: on this GPU upscaling buys little because the GPU is
not what binds. The frame is CPU-bound at `battle` 300 and 500 at the 6K window's native size (GPU 4.7 ms against a 9.8 and 24 ms
frame), and only `typical` (a 4 ms frame) is close to GPU-bound. FSR 2.2 costs more than native at every preset (its pass at 6K is
about 4 ms of GPU and its motion vectors add 2 to 3 ms to the frame), so it is offered for its anti-aliasing and for heavier future
scenes, not as a saving. FSR 1.0 and bilinear save 1.4 to 3.8 ms of GPU at 6K. The default stays native; a weaker GPU or a heavier
scene would change that, and the setting is ready for it.
