# Dynamic model detail reduction (M10-T132)

Research only, 2026-12-14. How Team Fortress 2 (the Source engine) lowers a model's detail as it shrinks on screen, the
comparable techniques, and how each fits the procgen hulls, far meshes and the core's draw path. Costs and gains build on the
T131 measurements ([far-mesh-ladder.md](far-mesh-ladder.md), RX 6950 XT at 1080 lines): about **0.15 ms GPU per million
triangles**, so a far level of 3 to 6 k triangles costs about 0.001 ms, and draw calls (CPU) gain more than triangles do.
Nothing here is copied from any game; the sources are public engine documentation and papers.

## What we have today

- **Importer LODs.** Godot builds simplified meshes on import (`generate_lods=true` in the generated `.import` files) and picks
  one per surface by screen-space error, against `mesh_lod_threshold` (1 px by default) and each node's `lod_bias`. Good on
  fighters and the strike carrier; weak on box-built hulls, where each box keeps its 12 triangles
  (`tools/procgen/core/far_mesh.py`).
- **Far meshes.** One hand-off per capital piece (`mesh.lods[0]` in the manifest, built by `far_mesh.add_far_meshes`), swapped
  by `FarMeshRange` and `RenderPiece` through Godot visibility ranges: a cross-fade (`FADE_SELF`) over `margin_m`, the full hull
  and what rides on it as visibility dependents, so a frame never shows neither.
- **Dots and far props.** `LodSwitcher` turns a ship into a dot by pixels on screen (it reads the camera's FOV); `FarProp`
  shrinks Babylon 5 toward the eye past the far plane with `lod_bias` 100; `FarHulls` draws low-attention tier rows as one
  `MultiMesh` per class, its instances written by the native core each frame.

## Approaches

### 1. Source engine model LODs (Team Fortress 2)

- **How it works.** A model's QC file lists up to eight `$lod` levels, each a separate mesh (often with simpler materials or
  bones dropped). The switch value is a screen-size metric, about 100 divided by the screen pixels per model unit, so the swap
  follows monitor size and FOV rather than plain distance; Valve's wiki advises tuning it by eye in the model viewer's Auto LOD
  mode. The wiki describes no blend between levels: the swap is instant, so popping is hidden by putting the switch where the
  silhouette barely changes. Players and the engine can clamp it: `r_rootlod` (the Model Detail option) raises the finest level
  ever drawn, `r_lod` forces one, `$allowrootlods` lets a model drop its fine levels at low detail, `$minlod` strips them at
  build time. TF2's readable class silhouettes (Mitchell, Francke and Eng 2007) make coarse levels hold up at range.
- **Fit.** We already do this, better in two ways: our far meshes are built automatically from the finished hull with an
  outline check (IoU 0.95), and the swap cross-fades. What Source does that we do not: **the far-mesh swap is a fixed distance**
  (`from_m`, 7.9 hull lengths baked into the manifest), not a screen size. The dot switch and the importer LODs follow the FOV;
  the far mesh does not. Godot's own docs say visibility ranges, unlike mesh LOD, need the project to account for FOV and
  resolution itself.
- **Gain.** Correctness more than speed. Cinematic shots use FOVs of 10 to 30° and down to 6° (the squadron launch in
  `data/launch/`); 6° is about 13 times the magnification of the 70° chase camera: an Omega at its 13.5 km swap would fill
  about 1 300 px with a 0.93-outline, flat-normal far mesh. At 4K output the same swap shows twice the pixels. Godot gives
  no global visibility-range scale, so the fix is ours.
- **Cost.** Small: `FarMeshRange.apply` takes a scale from the active camera's FOV and output height (`FarPropMath.px_per_rad`
  already does the sum), and `RenderPiece` reapplies it when the camera or FOV changes. A Source-like "Model detail" setting
  (a `SettingsSchema` entry scaling the far ranges and setting `mesh_lod_threshold` to 1, 2 or 4 px) is a few lines more.
- **Where.** A new M10 task beside T131's follow-ups. The setting can wait for a slower GPU to need it (the macOS M1 build is the
  likely first; measure there).
- **Risk.** Reapplying ranges on every FOV change during a zooming shot; the scale should step, not glide, so the fade cannot
  flap.

### 2. Godot automatic mesh LOD (importer LODs, `lod_bias`, `mesh_lod_threshold`)

- **How it works.** meshoptimizer simplification at import into a chain of index buffers on the same vertex buffer; at
  draw time the engine picks the level whose error stays under the pixel threshold, with FOV and resolution counted
  automatically. No fade: the swap is instant, kept under about a pixel. Per node `lod_bias`, per viewport
  `mesh_lod_threshold` (project setting Rendering > Mesh LOD > Threshold Pixels).
- **Fit.** Already on for every generated glb. It is the right tool for anything that simplifies as a surface (fighters, small
  craft, the strike carrier). It cannot replace the far mesh on box hulls.
- **Gain.** T131's open items: the crew shuttle draws 23.9 k triangles at every range because its import made no LODs; Saturn 8,
  Panama and Skylark thin poorly. Also: `FarHulls` sets each class's bounds from its nearest instance, so one near tier ship
  keeps the whole class at full detail; per-instance LOD does not exist in a `MultiMesh`.
- **Cost.** Import flags and an LOD-count test (T131 change 6). No game code.
- **Where.** T131's follow-ups (crew shuttle, a test that every hull has importer LODs).
- **Risk.** Low. Godot warns the generator can be slow and can break skinned meshes; ours are rigid.

### 3. Visibility ranges and HLOD with fade modes

- **How it works.** Each `GeometryInstance3D` has begin and end distances with margins; a visibility parent hides its
  dependents until it is fully faded in. Fade modes: disabled (hysteresis only, cheapest), self (alpha cross-fade) and
  dependencies (the parent fades its children, for hierarchical merges).
- **Fit.** This is what `FarMeshRange` already uses, with `FADE_SELF`. It scales to several levels (T131 change 4: each level the
  visibility parent of the one before) and to true HLOD: merging a group of pieces, or a whole formation, into one far node.
- **Gain.** HLOD's win is draw calls, which T131 found matter more than triangles: Babylon 5 drops from 100 to 19 draws at its
  far swap; the Omega near level takes 18 to 25 draws to 1. A fleet-level HLOD (one mesh for a parked formation) would gain
  less than `FarHulls` already does with one `MultiMesh` per class.
- **Cost.** Already paid for one level; a few days for N levels (T131 change 4).
- **Where.** T131's follow-ups (Babylon 5 at 20 km, Omega near level). No fleet-level HLOD.
- **Risk.** Alpha fades draw both meshes in the transparent pass for the margin's width; `FADE_DISABLED` is cheaper if a fade
  ever shows in a profile. Visibility ranges ignore FOV (approach 1).

### 4. Progressive meshes and continuous LOD

- **How it works.** Hoppe's progressive meshes (SIGGRAPH 1996) store a coarse base mesh and a list of vertex splits, so any
  triangle count between coarse and full can be drawn, and view-dependent refinement (1997) refines only where the view needs
  it. Geomorphs blend vertex positions between counts, so there is no pop. Terrain systems (ROAM, geometry clipmaps) use the
  same idea.
- **Fit.** Godot has no runtime support: the index buffer would be rebuilt per frame per hull through `RenderingServer`, an
  engine call that must stay on the main thread. Our hulls are rigid boxes, the case where edge collapses help least.
- **Gain.** Almost nothing on this card: T131 found each further discrete level saves under 0.005 ms a hull. Smooth counts
  remove pops we already hide with a fade.
- **Cost.** Large: a mesh format, a simplifier, per-frame buffer uploads and parity tests.
- **Where.** Nowhere. Revisit only for planets or terrain, if ever.
- **Risk.** CPU time and buffer churn would cost more than the triangles saved.

### 5. Nanite-style virtualized geometry

- **How it works.** Unreal Engine 5's Nanite (Karis, Stubbe and Wihlidal, SIGGRAPH 2021) splits a mesh into clusters of about
  128 triangles in a hierarchy of simplified groups, picks clusters on the GPU per frame by screen error, culls them on the GPU,
  rasterizes small triangles in a compute shader and streams cluster pages from disk. There is no pop: neighboring clusters
  always agree on their shared edges.
- **Fit.** Godot 4.8 has nothing comparable. The 2021 proposal (godot-proposals #2793) is open; the engine's lead has said he
  prefers GPU-driven auto LODs with meshlets to a Nanite clone, and has sketched mesh streaming with meshlets as a future
  renderer direction. Bevy ships an experimental meshlet renderer. Building one ourselves means a renderer fork.
- **Gain.** Nanite pays for film-density meshes (millions of triangles a model). Our largest scene draws about 2 M triangles at
  0.72 ms; there is no triangle problem to solve.
- **Cost.** Out of scope for a fan project on stock Godot, and it would break the Windows, macOS and Linux CI parity.
- **Where.** Nowhere. Watch Godot's releases; if a meshlet path lands, evaluate it then as an engine-upgrade task.
- **Risk.** A fork, a maintenance burden and no measured need.

## Where it touches the core

Nothing in the native core needs to change for approaches 1 to 3: it writes `MultiMesh` transforms for tier rows
(`native/src/tier_rows.rs`), and the level a row draws is the class mesh `FarHulls` registered. Pointing that at the far mesh is
T131 change 3, in GDScript. Per-row level choice (near tier ships detailed, far ones coarse) would be one `MultiMesh` per class
and level, the core sorting rows by distance; the gain is small while T131 shows triangles this cheap.

## Ranked recommendation

1. **Keep the TF2 model we already have** (discrete levels, swapped by screen size, pops hidden) and finish T131's changes first:
   Babylon 5 at 20 km, the Asimov far mesh, tier capitals drawing their far mesh, the Omega near level, the crew shuttle's LODs.
2. **New task: far-mesh swaps by screen size, not distance.** Scale each far range by the active camera's FOV and the output
   height, as the dot switch already does, so a narrow cinematic shot or a 4K screen keeps the full hull. Small, and it fixes a
   visible flaw (H: check a 6° shot of an Omega at 10 to 15 km).
3. **Later, if a slower GPU needs it: a "Model detail" setting** (Source's Model Detail): one `SettingsSchema` entry that scales
   the far ranges and sets `mesh_lod_threshold`. Measure on the M1 Mac first.
4. **Do not adopt** progressive meshes or continuous LOD, nor build Nanite-style virtualized geometry. Revisit virtualized
   geometry only if Godot ships a meshlet renderer.

## Sources

- Valve Developer Community: [$lod](https://developer.valvesoftware.com/wiki/$lod), [LOD system](https://developer.valvesoftware.com/wiki/LOD_system),
  [r_lod](https://developer.valvesoftware.com/wiki/R_lod), [r_rootlod](https://developer.valvesoftware.com/wiki/R_rootlod),
  [$allowrootlods](https://developer.valvesoftware.com/wiki/$allowrootlods), [$minlod](https://developer.valvesoftware.com/wiki/$minlod).
- Mitchell, Francke, Eng, [Illustrative Rendering in Team Fortress 2](https://www.cs.princeton.edu/courses/archive/fall07/cos597B/papers/mitchell-team-fortress.pdf), SIGGRAPH 2007 courses.
- Godot docs: [Mesh level of detail](https://docs.godotengine.org/en/stable/tutorials/3d/mesh_lod.html),
  [Visibility ranges (HLOD)](https://docs.godotengine.org/en/4.8/tutorials/3d/visibility_ranges.html).
- Hoppe, [Progressive meshes](https://www.hhoppe.com/proj/pm/) (SIGGRAPH 1996) and
  [View-dependent refinement of progressive meshes](https://history.siggraph.org/?p=117265) (SIGGRAPH 1997).
- Karis, Stubbe, Wihlidal, [Nanite: A Deep Dive](https://advances.realtimerendering.com/s2021/Karis_Nanite_SIGGRAPH_Advances_2021_final.pdf), SIGGRAPH 2021.
- Godot proposals [#2793 (virtualized geometry)](https://github.com/godotengine/godot-proposals/issues/2793) and
  [#6109 (streamed meshes)](https://github.com/godotengine/godot-proposals/issues/6109); reduz's
  [GPU-driven renderer notes](https://gist.github.com/reduz/c5769d0e705d8ab7ac187d63be0099b5); Bevy's
  [virtual geometry](https://jms55.github.io/posts/2024-06-09-virtual-geometry-bevy-0-14).
