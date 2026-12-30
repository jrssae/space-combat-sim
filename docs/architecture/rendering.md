# Architecture: Rendering and camera

## 7. Rendering pipeline

### §7.1 What is drawn how

| Element | Representation | Why |
|---|---|---|
| Ship hulls (the Starfury, the raider), the capitals, the station | **Textured meshes** (`Hull`, one shared mesh per asset from `MeshAssets`, §9; M4-T30a to T30d), lit by the scene (§7.3) | One draw per surface per asset, so every copy of a hull instances; the maps carry the paint, the panel lines, the markings, wear and the emissive windows and nozzles; a Starfury's wing livery is per-ship instance uniforms over the shared material (§17.18). |
| Nav buoy bodies, debris chunks | Textured meshes (the buoy's own; a chunk is cut from its hull on the hull's maps, so chunks instance with the hulls) | The same pipeline as the hulls. |
| Stars | Points: `StarField`, one `MultiMeshInstance3D` of camera-facing quads with a 1 px floor (§17.19) | Crisp at any resolution; a star delivers the same light at every render height. |
| Nebula | A generated equirectangular panorama on the environment's sky; its alpha dims the stars behind it (§17.19) | The gas is smooth: one texture, no per-frame work. |
| Cockpit interior (V struts, bar, sills, lamps, the console around its screens, a closed shell; M3-T29) | Mesh (`cockpit_interior.obj`), with 2D-only `SubViewport`s on screen meshes the hardpoints place (`CockpitScreens`, §15.9) | Hard edges at the near plane; visible only in first person. From inside, the `Hull` node draws the hull without its canopy glass and window frames (`<asset>_cockpit.glb`, `ShipLooks.cockpit_view`), in the materials, livery and lights it has outside. |
| Thruster plumes, buoy beacons | Meshes, unshaded emissive, additive, animated per frame. A plume is a cone from the nozzle position along its `exhaust` axis (length, radius, alpha follow the level) plus a small core disc at the exit; no billboards. An unlit plume hides its cone and disc, never the pivot that carries them, and opts out of physics interpolation: a hidden branch keeps the place it had when it was last drawn, and would be drawn there for a frame as it lights again | Per-frame intensity animation. Tied to the nozzle axis, so the plume reads as coming out of the nozzle from every camera. |
| Big ships' engines (`CapitalPlumes`) | One additive multimesh a ship, an instance an engine (`capital_plume.gdshader`): a disc across the nozzle's mouth on which the shader draws the lit bell behind it, and a soft tail of thrust. Its level is the flight step's own; nothing is drawn while the ship coasts, and no engine light is painted on the hull. Fades out from 9 to 10 km | The whole nozzle is bright under thrust and dark without it, near, on the far mesh and flown, for one draw call a ship. |
| Drives that glow with no plume (`DriveLight`) | The light stays painted, on a `drive` surface of the hull and its far mesh (`hull_drive.gdshader`); a per-instance level for each engine scales it, set only while it changes | Dim coasting, full under thrust, the approved paint unchanged, one more surface a hull and no light. [How](../assets-capital/engine-light.md) |
| Projectiles (bolts) | A teardrop (`BoltShape`, M7-T52): a dim envelope round a short bright core, the head at the bolt's place and the tail tapering and fading behind it along the flight, drawn no longer than the bolt has flown so it grows out of the muzzle (T52 fix round); unshaded, additive, one multimesh draw per look. Each weapon has its own bolt material in its `bolt_color`, the impact flash's: the Starfury's blue, the raider's red, the interceptors' pale blue, the heavy cannons' green, the station's light batteries and turrets orange (`light_battery_bolt.tres`, `turret_light_bolt.tres`), the Brakiri turret green (`turret_light_brakiri_bolt.tres`) | A capsule 15 to 19 times longer than wide, its over-bright colour clipping to near-white, read as a line. |
| Muzzle flash | Meshes, unshaded emissive | Tiny, short-lived. |
| Far AI ships | Their mesh (the importer's levels of detail) until a few pixels across, then one point each in the world's `FarDots` multimesh under `settings.far_ship_dot_px` (§14.4, §17.10, M7-T26) | Every far ship together is one draw call. |
| Target bracket | 2D `Control` in the debug overlay | Screen-space UI. |
| Collision | `CollisionShape3D` primitives from hardpoints JSON | A handful of boxes and capsules, never the render mesh. |

### §7.2 Drawing order

1. Godot's Forward+ renderer draws the opaque meshes (hulls, chunks, buoys, the cockpit interior) with their depth.
2. Transparent meshes (canopy glass, thruster plumes, beacons, projectiles, flashes, running light markers, the star points) are drawn
   on top, depth-tested against the opaque pass, so an effect behind a hull is hidden by the hull's own depth and the glass shows the
   cabin glow through it.
3. Post: motion blur and lens flare (§7.5), then glow/bloom, tonemap. Keep glow modest so the star points do not bloom into blobs.

Every hull node is a `MeshInstance3D` child of its body, so it is drawn at the body's physics-interpolated pose like any other node.

The star field sits around the camera (`SkyFollower`, `top_level = true`), so it never parallaxes and never collides with the depth
of nearby meshes. Camera `near = 0.05 m` (cockpit), `far = 50 000 m`; Forward+ uses reverse-Z, so this range is fine.

### §7.3 Lighting

Hulls, buoys and debris are lit by the scene (M3-T21, Q23; PBR from M4-T30a), so each has a lit and a dark side that changes as it rolls.
The sky is not lit: stars and nebula are emitters.

**The surfaces.** Each hull surface is a PBR material from its four maps (§9): albedo (sRGB), tangent-space normals, occlusion,
roughness and metal packed as ORM, and emission (sRGB, at the surface's `emissive_strength`). A Starfury's hull is
`hull_livery.gdshader`, the same maps with the wing's livery layered in the shader; its glass is `hull_glass.gdshader`.

**Ambient.** `settings.ambient_level` (0.1) is the environment's ambient light, white, on every side, so the dark side of a hull stays
legible against the black sky; it applies live. Sky reflections are off, so the hulls keep the look they were approved with.

**Nothing on a hull lights anything else.** Windows, the buoy's lens, the small craft's nozzle throats and the Starfury's cabin glow are emissive
texels: they glow at no cost per ship and light nothing. Anything that must light its surroundings is an emitter (below).

**The 8 lights.** The scene holds exactly 8 lights, created once and never freed: `LightRig` owns the `KeyStar` (slot 0) and 7
`OmniLight3D` slots, a light budget the clustered renderer still wants at 500 ships. Things that give off light are `LightEmitter`
records, entered with `add_emitter`; each frame `LightPicker` (pure) keeps the 7 highest by

```
score = priority class * energy * range / distance to the camera^2    (closer than 1 m counts as 1 m; an incumbent counts 20 % more)
```

with classes player's own 16 > explosion 8 > muzzle flash 4 > nozzle 2 > cabin 1, and the rig copies position, colour, energy,
range and attenuation into the slots; an unused slot sits at energy 0. An emitter keeps its slot while it is picked, so a short
muzzle flash is never missed and a far explosion cannot push out the player's nozzles. The cabin lamp is an emitter in the rig only
while the cockpit interior is shown.

A light on something that moves is placed where that is **drawn**, once a frame. Give the emitter an `anchor` and an `offset`, never a position
from the physics tick: at 144 frames a second a light set by the tick falls behind the turning drum and catches up again, which made the
launch towers flicker. The rig runs after what moves the anchors (`LATE_PRIORITY`), and `LightEmitter.follow` works out the pose of an
anchor its owner turns every frame (`Station.drum_pivot`, a plume) from its parent's drawn pose, because the engine's interpolated pose of such a node is a frame old. Check a
light on a moving thing at more frames a second than ticks: at 60 this cannot be seen.

**Shadows and the interior layer (M7).** The key star casts shadows, of the big sectioned pieces alone (a station): they are on
`LightRig.SHADOW_CASTER_LAYER` beside their own layer, the star's `shadow_caster_mask` is that layer, four cascades reach 20 km.
Small craft cast none (500 of them in four cascades is the cost the light budget avoids) and are shaded by the rest. What stands
inside a station's halls and bays is on `LightRig.INTERIOR_LAYER`, which the star's light leaves out, since a shadow map over
8 km cannot keep the sun out of a 40 m hall: lamps, glow and ambient light it. The omni slots light every
layer. Only the key star casts shadows, and only the station and the capitals cast them. Cost on the RX 6950 XT, the station at 1 km: 0.49 to 0.59 ms GPU a frame, 55 to 184 draw calls.
Each section of the station casts through a lighter twin (`ShadowLod`; [far-meshes](capital-ships/far-meshes.md)). A ship inside a hall or a bay is on the interior layer while it is there (`InteriorLight`: on its
rack and rail by `LaunchDirector`, in the main docking bay's mouth and void and the cargo bay by `InteriorZones`' trigger volumes).
A ship in the main docking bay is on `LightRig.BAY_CRAFT_LAYER` too, which the star also leaves out: the bay's red craft lamps
(`BayLights.craft_lamps`, emitters lit only while a craft is near, fading toward the mouth) light that layer alone.

**Capital ships' own shadows (M10-T202).** `settings.capital_shadows` (Video page, default `near`, live; `off` for slow cards) lets capitals into the
key star's shadow map, and nothing changes on the light: `CapitalShadows` has their hulls cast and puts them on the casters' layer.
`near`: the capitals in the scene, as drawn (sections, rotating pieces, gun pairs, the far mesh; while it fades in, it and the full hull both cast). `all`: those
and the far capitals' batches in `FarHulls`, known by the hull mesh they draw (a far hulk of several materials draws a dark copy, which casts none). `far_mesh`: the cheap form, every capital by its far mesh alone; near, a
copy that is never drawn casts it, so expect shade that does not match the hull. `craft`: `all` and the small craft in the scene, for the
price. Bays, doors, marks, windows, glow and lights never cast. `get lights.capital_shadows` counts what casts now;
`lights.shadow_reach_m` and `lights.shadow_atlas_px` make the whole map smaller for a trial, Babylon 5's shadow included. At 20 km of
reach a texel of the nearest cascade is about 1.5 m.

**Contact shadows (M9.6-T18).** `settings.contact_shadows` (Video page, default off, live) turns on Godot 4.8's screen-space contact
shadows for the key star: the `RendererSwitches` autoload sets the project switch
`rendering/lights_and_shadows/contact_shadow/enabled` at start-up and on change, and `LightRig` sets the star's
`shadow_contact_shadows_allow` (names and defaults from the `4.8-stable` source; length and surface thickness stay at the
engine's defaults). `get lights.contact_shadows` reads both as applied. They march the depth buffer towards the star, so they also come from ships, which cast nothing into the
shadow map, and only from what is on screen. The interior layer gets none: the star does not light it, though the pass still
runs there. Measured on the RX 6950 XT (RADV, x11, 1920x1080, render scale 1, no vsync, mean GPU time of the 3D view over 3 000
frames, two runs each). Each timed run held its own `write --gpu` lock, which the task's plan asked for and which keeps other
Godot runs out; a run that opens a window needs only `read --gpu` (`docs/agent-workflow.md` "Locks"), as the screenshot runs
took:

| scene | off, GPU ms (2 runs) | on, GPU ms (2 runs) | cost |
|---|---|---|---|
| bay (launch from the Cobra bay, frame held) | 0.729, 0.730 | 0.968, 0.964 | +0.24 ms |
| capitals (an Omega and a Nova ahead, chase view) | 0.790, 0.791 | 0.967, 0.964 | +0.17 ms |

**Running lights (M3-T27, Q27).** Every ship has a port red marker on -X, a starboard green on +X and a top white, steady, at its `nav_lights`
hardpoints: `RunningLights`, one node per ship with three `MeshInstance3D`s, built once with the pool. A marker is one shared quad and one
material per colour (`assets/shaders/running_light_marker.gdshader`): additive, facing the camera, 0.1 m in radius and never under
`settings.running_light_min_px` on screen (1 px, M4-T28), all in the vertex shader, so it stays a point at several km with no work on the CPU. Past
the distance where the real disc is one pixel wide (about 70 m at 1080p) the footprint stays at the floor and the brightness falls by the inverse
square of distance, `(real_px / floor_px)^2`, so the light delivered is what the real disc would deliver and there is no jump at the crossover
(`RunningLightDimming` is the tested copy of that sum; there is no atmosphere to scatter a far light into a globe). It keeps its
centre's depth, so hulls in front of it hide it, and it hides with a parked or destroyed ship. `Ship.running_lights` holds the state; nothing per
frame reads it, and radar and AI contact lists never do.

**Lights off (Q345)** is how a ship hides: every outside light goes out, near and far, and comes back as it was.
- **Painted lights** (windows, floods, lamps, a skin's veins) are in the glow maps. `LightsOut` draws a surface that glows in an unlit twin of its
  material, made once and shared by every dark ship of the hull: dark hulls batch as lit ones do and nothing runs per frame.
- **What stays lit:** plumes, a hull's `drive` surface (`DriveLight`) unless it follows the ship's beam (`BeamChargeLight`), canopy glass, and
  the nozzles of a small craft whose engine light shares a glow map with its windows (`hull_nozzles_kept.gdshader` draws it again round them).
  A gravity drive with no `drive` surface goes dark with the hull.
- **Who:** `RunningLights.dress_hull` for a small craft (hull, far mesh, pods, folding wings); `CapitalLights` (§22.2) for a capital and its own craft.
  In the low-attention tier a dark ship has a look of its own (`FarHullBatch.Glow`).

The cabin glow stays on with the lights off. Outside it is the canopy glass's own dark red emission (`hull_glass.gdshader`, M4-T30b, Q36):
`settings.cabin_glow_level` 0.3 at the manifest's strength, seen within `settings.cabin_glow_view_m` 150 m and fading over the last 30 m. Inside, the
`cabin` emitter is red too, and dim; it stays in the rig only while the cockpit interior is shown.

The dark rule: `BrainFactory` sets `PilotBrain.flies_dark` from a behaviour's `"running_lights": "on" | "off"`, by default off for a ship on patrol
(`ai` with a `patrol` route) and on for every other. `AiPilotDriver` sets the ship's lights when it is given a brain, so a
pool ship starts as its new pilot wants, and turns them on in the tick of its first shot (Q27). Once a ship fires it has stopped hiding for the rest of that life, so it does not flicker as it breaks
off and comes back. In `combat_sandbox` the PATROL wave's five raiders start dark, by data. The player's toggle is a `UiCommand` edge (`Main`) or
`running_lights [on|off]`; `WingDirector` copies the player's state to its wing each tick, and a respawn puts them back on.

**Ship lights (M3-T22).** Every light is an emitter, so with any effect live the scene still holds exactly the rig's 8 `Light3D`
nodes. Main pod nozzles (`NozzleLights`, owned by `ThrusterVisuals`): one emitter each, 1.5 m out along the exhaust so it falls on the pod and strut, energy
from the smoothed plume level (0 at idle, 2.5 at full thrust), the plume's colour at display brightness, range 15 m; the player's
own are class 16. RCS and retro nozzles and bolts give none. A shot (`MuzzleFlash`): the flash owns one emitter for life, 1 m ahead of
the muzzle, in the competition for 60 ms per shot, so a shot allocates nothing. The explosion (an `ExplosionPool` slot since M10-T11): its old `OmniLight3D`
is now an emitter with the same curve (0 to 8 to 0 over 0.25 s, range 4 x radius), in the competition only while it shines. Emitters
follow their node's drawn pose each frame, so a rebase moves them with it. A ship that is parked, freed or out of the tree takes its
emitters out (`ThrusterVisuals` and `MuzzleFlash` watch the node's disable and exit), and the frame's pass puts them back when it
plays again (§17.21). Numbers: `src/rendering/emitter_curves.gd`.

Console: `state lights` (`picked`, `candidates`, `active`, `cost_us`).

### §7.4 Risks

| Risk | Likelihood | Mitigation |
|---|---|---|
| A hull's texture maps blur or shimmer up close (cockpit view of the nose) | low | The Starfury's normal map is at twice its atlas (4 096 px), the maps have mipmaps and anisotropic filtering; the look gates are the maintainer's (H). |
| GPU time at the 500 battle | low | Every copy of a hull instances; far ships are dots in one multimesh; the importer's levels of detail; the 3D at the window's full resolution (M4-T36 removed the splat-era tile cap; §17.15 adds resolution scaling if needed). |
| VRAM | low | The maps are VRAM compressed with mipmaps, one set per asset (about 105 MB for every hull together), and streamed (§7.8): the card holds only the mip levels the view needs. |
| A Godot bump changes the importer | low | Versions pinned; CI runs `--import` and the asset tests headless. |

### §7.5 Lens flare and motion blur (M3-T25, Q23, Q26)

Two effects on the `WorldEnvironment`'s Compositor, in this order: `MotionBlurEffect`, then the lens flare (both
`POST_TRANSPARENT`, so the blur smears the stars and hulls but never the flare). The HUD and the console
are canvas layers drawn after the 3D scene and are never touched. `PostEffects` (a node of `SpaceEnvironment`) switches them from
`settings.lens_flare` (default on), `settings.motion_blur` (default on since M7-T47; off until then) and `settings.motion_blur_strength` (0-1, default 0.5), live,
and feeds them each frame. Console: `flare [on|off]`, `blur [on|off]`, provider `post`.

- **No haze (Q31).** The flare is a lens effect only: no veil, no broad lobes, no god rays, since space has nothing to scatter light (`SceneLensFlareEffect.SHADER_PATCHES`).
- **Star colour (Q30).** `data/star_systems.json` gives each `system_id` a star temperature; `StarColor` turns it into one colour for the flare and the key star's light (`SpaceEnvironment.set_star`).
- **A system's sky (M8-T23, D89).** A system entry's `sky.nebula: false` drops the nebula panorama (the star points stay); missing, the nebula shows. `SpaceEnvironment.use_star_of` applies it with the star. The civilian escort flies in `gamma_leporis` (an F6V star, the ice world `gamma_leporis_ii`, the place `leporis_relay`; no station, no gate), the rest in `local` (Epsilon Eridani).
- **Lens flare.** ARez's add-on (`addons/lens_effects/`, vendored unedited, `docs/third-party.md`) draws the sun disc, ghosts, an
  anamorphic streak (its god rays are patched out, Q31). It wants the sun's screen position from its own `world_environment.gd`; `PostEffects` sets
  `sun_position` and `sun_dir_sign` instead (`LensFlareAim`), from the key star's direction (`KeyStar`'s +Z, the way to the star).
  **Occlusion** is the add-on's: it treats depth 0 (reverse-Z far plane) as open sky, so a hull hides the flare because the hull
  mesh writes depth (§7.2). The add-on's shader `#include`s Godot's built-in `godot/scene_data_inc.glsl`, which a headless import cannot resolve (it caches an empty
  shader), so `SceneLensFlareEffect` (a thin subclass of ours) compiles it at start-up (`RuntimeShader`).
- **Motion blur.** An in-house compute effect, two passes (blur into a scratch image, copy back; Godot's colour buffer is not
  copy-readable). Hull pixels (depth above 0) blur by the velocity buffer Forward+ writes when an enabled effect has
  `needs_motion_vectors`. The buffer is zero for the sky and the stars (the star points write no depth or velocity), so pixels at depth 0 derive
  their motion from how far the camera turned since last frame (previous and current view and projection, rotation only: they
  are at infinity). That is what smears the stars on a fast turn; a far dot blurs like a star. A sky pixel never
  samples a hull pixel, so the hull's paint is not dragged across the stars. While `settings.motion_blur` is off the effect is disabled,
  so the renderer is not asked for motion vectors and nothing runs. **Rebase:** `World.rebased` calls `MotionBlurGate.note_rebase`;
  the next two frames get strength 0 (the previous-frame transforms the renderer holds are kilometres off), then the blur returns.
- **Camera cuts.** A cut moves the view in one frame, which the velocities report as motion, so the first frame of the new view would
  smear whole (seen for as long as that frame lasts: 2.6 s on an M1 Mac after a ship swap). The gate
  blanks the same two frames. `CameraRig.view_cut` tells of every jump of the rig's view: another camera made current (a shot's start
  and end, the backdrop, cockpit and chase), a shot over another, a cut or a new round inside a shot (`CinematicShot.angle_index`), the
  chase camera snapped, and any teleport of the ship followed (whoever moves a ship calls `reset_physics_interpolation`, and the rig's
  node under the cockpit anchor gets Godot's notification). Behind it `MotionBlurGate.see_view` compares the drawn camera with
  the last frame's, so a camera outside the rig, or a step no flight covers (10 km/s), is a cut too. A fast turn or fly-by is
  neither. New code that moves the camera or the ship needs no call to the blur. Tests: `test_blur_at_cuts.gd`.
- **Bolts stay sharp (M7-T52).** An additive bolt wrote no depth, so the blur took its pixels for sky and smeared them sideways with
  the camera's turn, like the stars. The bolt materials now write depth (`DEPTH_DRAW_ALWAYS`) and no velocity, so the blur leaves a
  bolt where it is drawn; its flight shows in its teardrop. They draw after the other see-through effects (`render_priority` 127),
  so the depth a bolt writes never hides a flash or a plume behind it. Under TAA the bolts are opaque and blur by their own vectors.
- Headless runs and the smoke runs have no `RenderingDevice`, so both effects do nothing there; `tests/integration/test_post_effects.gd`
  checks the wiring and the values the effects are given.

### §7.6 Anti-aliasing and motion vectors (M4-T38, Q59, Q60)

`settings.anti_aliasing` picks one of Godot's own modes for the 3D view: `off`, `fxaa`, `smaa` (the default), `msaa_2x`, `msaa_4x` or
`taa`. `AntiAliasing` (a node of `SpaceEnvironment`) applies it live to the viewport through `AntiAliasingMode` (pure: one mode sets
one of the viewport's `screen_space_aa`, `msaa_3d` and `use_taa`, so modes never stack). Console `aa [mode]`, provider `aa`.
Upscaling (FSR 1.0 and 2.2) is T40's.

**Why SMAA by default.** A look call that the costs allow, not a cost result: every mode but TAA costs well under a millisecond
more than `off` on the maintainer's RX 6950 XT, and the game is CPU-bound in every layout. With the 3D at the 6144x3456 window's own
size (scale 1, the machine's default) at `battle` 300, frozen-scene turns: off 2.83 ms, FXAA 2.99, SMAA 3.20, MSAA 2x 3.48, MSAA 4x
3.77, TAA 5.50 (the M4 Cycle log, M4-T38). SMAA smooths every edge the picture has (hull silhouettes, rocks, the shader-drawn panel
lines) where MSAA smooths only geometry edges. SMAA, TAA and MSAA each take VRAM for their buffers (at the full 6K: SMAA about
160 MB, TAA about 580 MB, MSAA 4x about 1.1 GB). TAA is offered, not defaulted: it costs the most GPU and 1 to 2 ms of CPU a frame, and
it softens thin moving things. With the 3D scaled down in a larger window (1 080 or 2 160 lines in the 6K window), `off`, MSAA and
TAA cost more than FXAA and SMAA: without a screen-space pass Godot composites the glow during the tonemap at the window's size.

**Sparkles on distant hulls.** `SparkleGuardEffect` (`settings.sparkle_guard`, on by default) takes the blinking single pixels off far
hulls; `hull_afar` calms white flashes: §17.22.

**Motion vectors (TAA, and T40's FSR 2.2).** Godot writes velocity only for opaque meshes. Measured with `VelocityProbeEffect`
(a diagnostic compositor effect that reads the velocity buffer back, used by `test_motion_vectors_gpu`):

- The sky, the star points and the far dots write no depth, so their pixels hold zero velocity. Under TAA a camera turn then blends
  each star with the dark sky it left, and the star field kept about a fifth of its light. `SkyVelocityEffect` (first on the
  Compositor, `POST_SKY`, on only under TAA) writes the camera's turn into every depth-0 pixel, the motion of a thing at infinity,
  without the TAA jitter (Godot's convention: the previous place minus the current one, in uv units). Far dots are kilometres out,
  so the turn is most of their motion too.
- Transparent meshes write no velocity: they inherit the pixel behind them. Large soft effects (plumes, the explosion's fireball,
  flashes) survive that, because TAA clamps the history to the current neighbourhood. A thin fast bolt does not: an additive bolt
  kept about 3 % of its light under TAA. So under TAA every bolt material draws opaque (`BoltMesh.set_motion_vectors`, also the
  player's node bolts through `Projectile.bolt_materials`), and a bolt writes its own vector. Over black space the opaque bolt looks
  the same as the additive one; over a hull it covers instead of adding.
- **The teardrop's core under TAA (M7-T52).** An opaque envelope would hide the core inside it. The bolt materials cull front
  faces, so a pixel shows the far walls, and inside the envelope the core's wall is the nearer one. The core's vertex colour is
  what the additive draw sums there (the envelope plus the core weighted by its vertex alpha, which an opaque draw ignores), so
  both draws show the same bright core, still one draw per look (`test_bolt_teardrop_gpu`). Vertex colours stop at 1, so a bolt
  material's albedo is `BoltShape.PEAK` (1.4) times its emission, the bolt's colour.
- A multimesh instance's previous transform is whatever its slot held in the last drawn frame. A bolt that takes a slot that was
  empty gets a vector from the world origin (NaN when the camera is there); one that takes a slot freed since the last frame gets
  the old bolt's place (a 70 px smear in the test). `BoltSlotQuarantine` draws a bolt new to its slot collapsed at its own place for
  that one frame, so the slot is drawn empty before its new occupant shows and the first real vector starts where the bolt is.
  "New" means the basis's two side axes changed (a growing tail changes only its length along the flight, M7-T52) or the bolt
  moved backwards along its flight (the same cannon's next shot). It costs one pass over
  the slots a frame, under TAA only. A World rebase, switching the bolt rows off and on, a grown buffer and a look drawn empty
  each start the slots afresh (every bolt drawn collapsed for one frame). A bolt material that is not a `BaseMaterial3D` stays as it
  is and warns once.
- Running lights, plumes, muzzle flashes, hit flashes, sparks, beams, missile bodies and the explosion stay transparent: they
  inherit the hull's or the sky's vector. A far dot gets only the camera's turn, not its own motion (a dot at 2 km crossing at
  300 m/s moves about 4 px a frame at 2 160 lines); TAA's clamp makes such a thing dim rather than ghost. None of these was measured
  moving; they are on the return checklist.
- **A rebase** shifts the camera and every hull together, so the renderer's own previous transforms stay consistent; the sky pass
  uses only the camera's turn; the bolts start afresh (above).
- **The motion blur** (§7.5) reads the velocity buffer for hulls and works out the sky's turn itself with the same sum, now also
  without the TAA jitter, so turning the sky pass on changes nothing it draws and a still camera under TAA does not blur the sky.
  It runs at `POST_TRANSPARENT`, before the TAA resolve, so the two never smear the same motion twice.

`scripts/aa_compare.sh` measures the modes against each other in one process (they take turns on a frozen or a live scene, so the
GPU's clock changes cancel) and saves a screenshot per mode.

### §7.7 Upscaling: FSR 1.0 and FSR 2.2 (M4-T40, Q59, Q60)

`settings.upscaler` picks how the 3D view is rendered and enlarged to the window: `native` (the window's own size, the default),
`bilinear`, `fsr1` (FSR 1.0, spatial, sharpened by `settings.fsr_sharpness`, Godot's scale: 0 the sharpest, 2 the softest) or `fsr2`
(FSR 2.2, temporal, its own anti-aliasing; Godot's built-in one, with no frame generation, so it adds no frames and no lag beyond its
compute). `settings.upscale_preset` picks the internal resolution as a share of the window's height: `native` 1.0, `quality` 1/1.5
(0.67, the default), `balanced` 1/1.7 (0.59), `performance` 0.5, `ultra_performance` 1/3 (0.33) or `custom`
(`settings.upscale_custom_scale`, 0.33 to 1). The ratios are AMD's, so a 2 160-line window renders whole lines (1 440, 1 080, 720).
The preset is ignored while the upscaler is `native`. `Upscaler` (a node of `SpaceEnvironment`, after `AntiAliasing`) applies them
live to the viewport's `scaling_3d_mode`, `scaling_3d_scale` and `fsr_sharpness` through `Upscaling` (pure). Console
`upscale [upscaler] [preset|scale]`, provider `upscale`.

- **The HUD and text** draw at the window's own pixels: the project sets no stretch mode, and the 3D scale changes only the 3D render
  buffers, so a one-pixel HUD line stays one window pixel wide with the 3D at a third (`test_upscaling_gpu`).
- **FSR 2.2 and the anti-aliasing setting.** Godot turns TAA off under FSR 2.2. `Upscaler` goes further and holds the whole
  anti-aliasing mode off while FSR 2.2 is on (FXAA, SMAA and MSAA would only blur or cost on top of its own anti-aliasing), keeps the
  setting as it was, shows the hold (`aa` says "held off while FSR 2.2 anti-aliases", provider `aa.held`), and gives the mode back
  when FSR 2.2 goes. Under FSR 2.2 the motion vectors stay on whatever the mode: the sky pass and the opaque bolts with their slot
  quarantine (§7.6), as under TAA. Bilinear and FSR 1.0 keep the anti-aliasing mode, applied at the internal resolution.
- **Why native by default (a measurement).** On the maintainer's RX 6950 XT the game draws a cheap scene (mostly black space), so
  FSR 2.2's own pass costs more than the pixels it saves: with the 3D at the 6144x3456 window's own size, frozen `battle` 300, native
  with SMAA takes 3.19 ms of GPU, FSR 2.2 Quality 5.86, Ultra Performance 4.46; in a 3840x2160 window native 1.27 and FSR 2.2 Quality
  2.27. Live at `battle` 300 FSR 2.2 lowers the average from 102 to 76 to 85 FPS and adds 210 to 1 770 MB of VRAM. FSR 1.0 and
  bilinear do save GPU (FSR 1.0 Quality 2.19 ms frozen, 3.28 live against 4.71), but the FPS gain is small because the frame is
  CPU-bound: +3 to +5 % in the in-process live round (native 119.0, bilinear Quality 123.1, FSR 1.0 Quality 124.7 FPS), not
  distinguishable from run-to-run noise in the single fullscreen runs. Whether FSR 1.0 Quality looks as good as native in a large
  window is the maintainer's call (H, on the return checklist). The full tables are in the M4 Cycle log, M4-T40.
- **The look.** Stars and far dots are single pixels at the internal resolution, so at Ultra Performance (FSR 1.0 or 2.2) they
  enlarge into soft blobs; at Quality they stay close to native. FSR 2.2 left no trail behind a moving point over black space, but it
  clamps its history so hard that a point without vectors left none either. A sub-pixel point (1.4 window pixels across, 6 pixels a
  frame) at half scale keeps its light under FSR 2.2 but spreads it: the light summed around it is 1.6 to 1.65 against the 1.56 a
  fully lit disc of its size gives, while its brightest pixel is only 0.25 to 0.39 of white (`test_upscaling_gpu`'s recorded
  measure, two runs), so small fast things such as far bolts read softer at low presets. No ghosting showed on the live screenshots; the look is on the return checklist. If FSR 2.2's
  ghosting proves unacceptable, FSR 3.1's upscaler (AMD's FidelityFX SDK, open source, Vulkan) in the native library is the fallback
  (Q60), still without frame generation.

`scripts/aa_compare.sh ... scale3d=setting upscalers=native,fsr1:quality,fsr2:quality` takes the same turns over upscalers, and
`FULLSCREEN_SCALE=setting` lets `scripts/fullscreen_check.sh` measure the upscaler settings, set through `FULLSCREEN_EXEC` (for
example `upscale fsr2 quality`) or a saved settings file. Until T40's fix round the measure tool dropped every `FULLSCREEN_EXEC` and
`RC_EXEC` statement, because `bench` holds the console until its run ends; it now runs them all at set-up
(`ConsoleRegistry.execute_all`), and its log prints the upscaler and anti-aliasing in use. A held scale (`1080p` or a number, the tools' default) is a bilinear stretch, as
before T40.

**Adaptive resolution (M9-T23, Q11).** With `settings.adaptive_resolution` (on by default everywhere), `Upscaler` feeds each frame's
wall-clock time to `AdaptiveScale` (pure) and applies its scale through `Upscaling.adaptive_plan`, the same path as the presets.

- **What it aims for.** The target is the display's frame time, capped at 60 Hz's: above 60 Hz, sharpness wins.
- **How it moves.** Three misses in 20 frames drop the scale to a step the mean frame time says fits, between 1.0 and 0.5 of
  the window's height. Frame cost is taken to go with the square of the scale.
- **How it rises.** A run of fast frames raises it one step. After 3 s without a miss, it probes one step up. A probe that
  misses goes back, and that step's next probe waits twice as long (up to 32 s), so it never pumps.
- **What it ignores.** The first 30 frames, stalls over 250 ms and the 4 frames after a change are not judged.
- **The player's upscaler.** Under `native` it upscales with FSR 1.0. Under a `bilinear` or `fsr1` preset it keeps that upscaler,
  and the preset is the ceiling. It is held under `fsr2`, whose temporal history goes with the render size, and when the preset
  is at 0.5 or below.
- **Console.** `state render` shows `render_scale`, `adaptive`, `target_ms`, `inside_pct` (frames inside the target since the
  scene started) and `scale_changes`.


### §7.8 Texture streaming (M9.6-T06)

Every procgen map on a mesh is a Godot 4.8 streamed texture (`StreamedTexture2D`, importer `streamed_texture_2d`) and
`rendering/textures/streaming/enabled` is on, so the card holds only the mip levels the view asks for. The generators write the
sidecars (`core.image.streamed_sidecar`, through `textured_mesh.import_sidecar`) with every option the 4.8-stable importer has; the `streaming/*` overrides stay 0, the project's defaults (full resolution allowed, a map no one
looks at decays one mip level per 5 s down to level 3). The streamed importer always block-compresses with mipmaps and has no
lossless mode, so the lettering atlases (hull digits, marks, emblems; `livery.digit_import_sidecar`, `glyphs.import_sidecar`)
keep the plain lossless importer. `MeshAssets` loads the maps as `Texture2D`; `get_image()` still works.

The plates of the White Star's bay door are not streamed either (`write_textured_mesh(streamed=False)`, the plain importer, 3.5 MB): they
take the shut door's place in one frame, before a streamed map has its fine levels.

The sky panorama stays on the plain importer (`panorama.import_sidecar`, BPTC with mipmaps, about 11 MB). Godot streams a
texture by recreating it from a lower mip, smaller and with fewer levels; the sky shader writes no streaming feedback, so a
streamed panorama sat at 512x256 (level 3) for a whole run, and the stars' `textureLod(nebula, uv, 3.0)` (§17.19) then read
the original level 6. Frames of the A/B: `references/screenshots/M9.6 T06 streaming/panorama A-B/`. The streamed hull maps
carry no such fixed-level read. The table below was measured with the panorama streamed; it adds about 11 MB back to each row.

**After a close pass** the maps go cold again; about 450 MB of upload staging stays (far-meshes.md).

Measured on the RX 6950 XT (RADV, x11, 960x540, no vsync, one `write --gpu` lock per run, 12 s after a 20 to 25 s settle, the
same assets with streaming off and on, two runs each; load 2 to 3 from other agents). VRAM and texture memory are Godot's own
(`RENDERING_INFO_VIDEO_MEM_USED`, `_TEXTURE_MEM_USED`); the streamed pool is `RENDER_STREAMING_TEXTURE_MEM_USED`:

| scene | streaming | fps (2 runs) | frame ms med / p99 | GPU ms | VRAM MB | textures MB | streamed pool MB |
|---|---|---|---|---|---|---|---|
| tutorial | off | 563, 429 | 1.5-2.2 / 3.3-5.3 | 0.35 | 1 113 | 902 | 0 |
| tutorial | on | 434, 440 | 2.1 / 3.7-4.2 | 0.37 | **573 (-49 %)** | **234 (-74 %)** | 43 |
| bay | off | 419, 448 | 2.1-2.4 / 4.2-5.6 | 0.31 | 814 | 634 | 0 |
| bay | on | 462, 443 | 2.1 / 3.0-3.4 | 0.31 | **537 (-34 %)** | **229 (-64 %)** | 38 |
| capitals (Omega 1.8 km, Nova 0.9 km) | off | 244, 240 | 4.2 / 6.7-8.5 | 0.51 | 1 105 | 905 | 0 |
| capitals | on | 242, 236 | 4.2 / 6.7-7.1 | 0.53 | **944 (-15 %)** | **616 (-32 %)** | 327 |

Frame times do not change beyond the run-to-run noise; streaming cuts VRAM. The whole card's VRAM (sysfs
`mem_info_vram_used`) moves with the desktop and other processes (3.2 to 4.9 GB) and does not separate the two. Imports are
faster too: 60 s for the streamed set against 266 s for the plain one. Pop-in when a big hull first appears close is the
maintainer's call (H); frames under `references/screenshots/M9.6 T06 streaming/`.

## 8. Camera

- **Cockpit**: `Camera3D` glued to `CockpitAnchor` (hardpoint) via `RemoteTransform3D`; FOV 75°. The pilot looks out of a built cabin (M3-T29, `docs/design-references.md`, the second
  cockpit reference, and `docs/assets-starfury.md`, "Cockpit view", for the numbers): slim red V struts landing on the sides of the octagonal display, a thin bar across the top, side panes
  past them down to low sills, and the console's three screens below. Nothing crosses the centre. Cockpit interior mesh visible, and the hull in its own paint, its canopy glass and window frames
  left out. Instruments are on the screens (§15.9); the window keeps only what must line up with the world.
- **Chase**: `top_level` camera, **rigidly attached to the ship**. Every rendered frame `CameraRig._process` sets
  its transform to the ship's *physics-interpolated* global transform (`get_global_transform_interpolated()`) times
  one fixed ship-space pose from `ChaseCameraMath.local_pose`: position = the hardpoints' `chase_anchor` (behind and
  above; the Starfury's `(0, 4, 17)` frames its 15 m claw span, `Vector3(0, 2.5, 9.0)` is the fallback without
  hardpoints), looking at the point 40 m ahead of the ship's origin along its nose, up = ship up. No easing
  and no velocity input: reverse thrust, yaw and roll cannot move the camera relative to the ship (tested to
  float32 round-off), and the camera follows *orientation*, so drift shows in the world, not in the camera. The camera node has physics interpolation
  off (already placed from the interpolated pose) and joins `world_shiftable`.
  How far out it sits is one rule for every hull, so each looks equally large: `data/camera/chase_places.json`
  (`ChasePlaces`), written by `scripts/chase_views.py` from what the drawn hull covers, not its box. A hull fills 0.24 to
  0.40 of the picture's height; one moved in stops 0.65 hull lengths behind its stern, below the crosshair and inside the picture
  (`held_by`). Run it when a hull or its anchor changes. One without a row (a test's) is kept to 35 degrees of the view
  (`ChaseCameraMath.stern_share`). The setting `chase_distance` then scales it and the look-ahead. The pause view keeps to the anchor.
  Optional lag: setting `camera_chase_smoothing_s` (0..0.5 s, default **0** = exactly rigid) lags only the
  *orientation* of the camera frame behind the ship's with that time constant (first-order, frame-rate
  independent, slerp); the position stays `ship origin + frame * offset`, so the distance to the ship never changes.
- Modes are an enum (`COCKPIT`, `CHASE`, `CINEMATIC` since M5-T08 (§18 D55), which only a shot enters; `FREE_LOOK` later). Toggle via `toggle_camera`;
  `Settings.camera_default`. `CockpitInterior.visible == (mode == COCKPIT)`.
- Camera near/far as in §7.2. Physics interpolation on, so the chase camera's `_process` reads interpolated
  transforms (the hull meshes are drawn at the same pose, §7.2). The chase camera is in group
  `world_shiftable` because `top_level` nodes do not follow a parent.
