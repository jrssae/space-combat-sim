# Architecture: Asset pipeline

## 9. Asset pipeline (`tools/procgen`)

All assets come from committed generator code (D17). Generators are deterministic (`--seed`, default 42) and
CPU-only Python with NumPy. They build the same bits on every x86-64 Linux machine, because parity fixtures recorded on one
machine are checked against assets CI builds on another, and CI's runners vary (AMD Zen 3 and Zen 4, Intel, with and without
AVX-512). Four rules hold that:
- **NumPy without BLAS.** A PyPI NumPy carries OpenBLAS, which picks its kernels by CPU, so matrix products and `linalg` round
  differently per machine; forcing its core type (`OPENBLAS_CORETYPE`) segfaults on Zen 4. `scripts/build_numpy_noblas.sh`
  builds the pinned NumPy without BLAS in a pinned manylinux container (one compiler for CI and every machine), and
  `tools/numpy_check.py` makes the asset build refuse any other NumPy. The script is Linux x86-64 only (docker or podman):
  Windows and macOS take the built assets as an artifact and never build them; one that did would need such a NumPy built
  for it, and nothing checks that its bits match Linux's.
- **No AVX-512 loops.** `tools/__init__.py` turns NumPy's AVX-512 loops off before NumPy loads (`NPY_DISABLE_CPU_FEATURES`):
  they round exp, log, tan, power and sorts differently from the AVX2 ones.
- **Portable math.** glibc's `hypot`, `cbrt`, `sinh`, `cosh` and `tanh` differ between releases (Fedora's and Ubuntu's), so
  generators call `core/portable_math.py` instead of `np.hypot`, `np.cbrt`, `math.tanh` and their kin (a test forbids the raw
  calls; `math.hypot` is CPython's own and allowed). Decisions that can tie exactly (thinning, hull corners) read rounded
  values and keep a canonical order, so a stray last bit changes no mesh.
- **Authored hulls keep every corner.** A hull holds at most 32 corners; when a part has more, the corner search would cut
  through mirrored corners that tie, and which it kept would be arbitrary. `collision.convex_points` refuses that (`TieCut`):
  such a part gives its own collision points (`capital_solids.convex(..., collision_points=)`, `prism(..., collision_outline=)`),
  few enough to keep, holding its mesh. Hulls that approximate a mesh or join shapes (merges, loft groups, the station's
  pieces, a part's own vertices) drop corners by design and pass `strict=False`; the coverage checks measure them.

A PNG's pixels match everywhere, but its deflate bytes depend on the Python's zlib build (Fedora's links zlib-ng, Ubuntu's the
classic zlib), so a texture's file can differ between machines while what Godot imports from it does not.

The heavy builds (the station, the big capitals) need up to about 7 GB each (`PEAK_MB` in
`tools/procgen/assets/__init__.py`). The layout (the full table is in `tools/procgen/README.md`,
"Layout"):

```
tools/procgen/
  __main__.py, build.py  CLI: python3 -m tools.procgen list | build <asset_id>... | build all
                         [--seed N] [--out DIR] [--jobs N] [--option KEY=VALUE] [--record]
  recorded.py            --record: a build that writes down all it read, for CI's cache (§9.5)
  assets/__init__.py     the registry: ASSETS maps each asset id to build(ctx) -> AssetOutputs (47 ids; the planets and
                         the Saturn family register through their modules' BUILDERS); BUILD_ALONE and PEAK_MB say which
                         builds run alone and how much memory each needs, so --jobs starts a build only while it fits
  assets/<id>.py         one module per asset or family: the ships, the station and jumpgate, props, sky, planets, app
                         icon, the sfx_* sound sets
  core/                  shared machinery, no ship knowledge: context (BuildContext, AssetOutputs), manifest, geometry,
                         sampling, uv_atlas, textures, textured_mesh, glb, obj, chunks, pieces, collision, far_mesh,
                         civilian and capital pipelines, livery, audio, ...
  parts/                 parametric parts (hull, propulsion, structure, weapons, wing, cockpit, turret, ...) and one
                         builder per hull; <hull>_data.json holds measured shells, *_fidelity.py the STL fidelity harnesses
  styles/                design languages: a Style (material roles, panels, wear, markings) per faction or hull
  tests/                 unittest for core, parts, the CLI and every asset
```

Output contract: each asset writes to `assets/generated/<asset_id>/` (gitignored) and always includes
`manifest.json`:

```json
{"asset_id": "starfury_aurora", "generator_version": 11, "seed": 42, "frame": "godot", "units": "m",
 "aabb_min": [-7.7, -3.6, -4.4], "aabb_max": [7.7, 3.8, 5.4], "centroid_offset": [0.0, -0.1, -0.5],
 "files": {"obj": "starfury_aurora.obj", "mesh": "starfury_aurora.glb", "cockpit_mesh": "cockpit_interior.obj",
           "hardpoints": "hardpoints.json"},
 "dimensions_m": {...}, "chunks": ["cabin", "arm_ur", ...],
 "mesh": {"file": "starfury_aurora.glb", "triangles": 34738, "vertices": ..., "aabb_min": [...], "aabb_max": [...],
          "texel_m": ..., "atlas_px": 2048, "atlas_fill": ..., "mean_albedo": [...], "map_px": {...},
          "surfaces": [{"name": "hull", "blend": false, "albedo": "starfury_aurora_albedo.png", "normal": ..., "orm": ...,
                        "emissive": ..., "transmittance": 0.0, "emissive_strength": ..., "detail": ...}, {"name": "glass", ...}],
          "lods": [], "livery": {...}}}
```

The `mesh` section is the contract M5 builds against (the M4 milestone, "The contract M5 builds against"; written by
`core.textured_mesh.write_textured_mesh`, validated by `core.manifest.validate_mesh_section`): one `.glb` in the Godot frame with
one UV set into the atlas, primitive 0 the opaque hull and primitive 1 the glass, and the four maps beside it, each with a Godot
`.import` sidecar the generator writes (VRAM compressed, mipmaps, the normal map flagged). `mesh.lods` is empty: the importer
builds the levels of detail. AABBs are in the Godot frame and bound the hull mesh; `centroid_offset` is what was subtracted from the
authored positions to centre the hull on its surface samples. A big prop (the station) lists its pieces
(`pieces`), each with its own `mesh`, `aabb_min` and `aabb_max` (`core/pieces.py`). A sound set (`kind: audio`) lists
`sounds` instead. The Starfury's and the raider's `hardpoints.json` `chunks[]` name each break-up chunk's OBJ and textured mesh
(`core/chunks.py`). An asset with compound collision (the station, the Saturns, the cargo pod craft) writes a
`collision` section, its convex shapes per piece (`core/collision.py`, validated by `core.manifest.validate_collision_section`);
a fighter keeps its boxes and capsules in `hardpoints.json` instead.

### §9.1 `starfury_aurora`

1. Parametric description in the Godot frame, metres, built from `parts/` with the `earthforce` style, following
   the SA-23E silhouette in `docs/design-references.md`: a faceted wedge fuselage (arrowhead from above) with the
   cockpit window in its nose, four trussed, swept struts in a wide X (18° off horizontal), four ring-faced pods
   (rear main nozzle, forward retro nozzle), a claw of splayed vanes behind each pod carrying the RCS nozzles, and a
   ventral twin-gun mount. Details and numbers: `docs/assets-starfury.md`.
2. Outputs:
   - `starfury_aurora.glb`, its four maps and the digit atlas (the textured mesh, §17.18; the livery table in the manifest).
   - `starfury_aurora.obj` + `.mtl` (the hull's OBJ, whose material names say what the cockpit view leaves out; the chunks are cut from the same parts).
   - `<asset>_cockpit.glb`, on every hull with a cabin: the hull as its pilot sees it (`core/cockpit_hull.py`), added by the build from the finished
     files: the OBJ's faces without the canopy's, from both sides, on the textured mesh's UVs. `python3 -m tools.procgen cockpit all` adds it to
     hulls already built.
   - `cockpit_interior.obj`: the cabin seen from inside (`parts/cockpit.py`, M3-T29), nothing across the forward view; hard edges, faces toward the eye.
   - `hardpoints.json`: `screens` (M3-T29, §15.9: per screen `center`, `size`, `normal`, `up`, `corner`), `nav_lights` (M3-T27, §7.3: `port`, `starboard`, `top`, `top_lamp`, `cabin`, `top_lamp_range_m`, `cabin_range_m`; `raider_fighter` too), `target_dome` (`center`, `radius_m`: a dash's dome that holds the target's shape, `raider_fighter` only), `center_of_mass`, `cockpit_camera`, `chase_anchor`, `muzzles[]`, `pods[]` (side, main and
     retro nozzle position + exhaust direction), `rcs[]` (cosmetic nozzle positions with effect tags for glow), `mouths[]` (the openings the main
     plumes leave by, where they are not one round nozzle a pod: `docs/assets-civilian/shared.md`),
     `collision[]` (boxes/capsules), `chunks[]`. The schema is in `docs/assets-starfury.md`.
   - Re-centre **everything** (meshes, hardpoints) on the centroid of the hull's surface samples (area-weighted stratified
     sampling at 4.7 cm, the faces the pilot sees up close finer), so the hardpoints frame equals the rendered frame. The same
     samples keep the running lights clear of the hull and place the break-up chunks.

### §9.2 `sky_default`

- Stars: N≈12 000 directions on a sphere of radius R=20 000 m; magnitude distribution ~ `10^(0.5·m)` with a Milky-Way band
  density boost; colour from a blackbody temperature table; brighter stars bigger and brighter. Written as
  `sky_default_stars.f32` (direction, tint, brightness per star), drawn as points (§17.19).
- Nebula: N≈4 000 large (300-2 000 m) soft blobs clustered by a few fBm-weighted groups in one sky region
  (~40° across), two-tone palette (e.g. teal/magenta), opacity 0.02-0.08, slight anisotropy for filaments; composited into
  `sky_default_panorama.png` (4096×2048 equirectangular, RGBA: the alpha dims the stars behind the gas) + manifest.

### §9.3 `nav_buoy`

- ~4 m tall body: cylinder hull, two small panel wings, antenna mast; `earthforce` palette with a hazard stripe and an
  amber lens under the beacon. Outputs the textured `nav_buoy.glb` and its maps, `nav_buoy.obj`, `hardpoints.json` (`beacon`
  position), manifest.

### §9.4 `planet` (M6-T11, D68)

- One asset per `PlanetSpec` in `tools/procgen/assets/planet.py` (`PLANETS`: `epsilon_iii` and `gamma_leporis_ii`); the first is `epsilon_iii` (the show still described in
  `docs/design-references.md`, "Epsilon III"). Equirectangular maps from noise sampled on the unit sphere, so they are seamless
  at 0/360 degrees with no pinch at the poles: albedo (sRGB), height, tangent-space normal (red east, green north, relief
  exaggerated by `planet.normal_exaggeration`) at 4096x2048, and the wisp cover at 2048x1024, each with a VRAM-compressed,
  mipmapped `.import` sidecar. The manifest's `planet` section gives the layout (`uv`: u = 0 at the planet's +Z growing east
  toward +X, v = 0 at the north pole, +Y), the height range, the wisps' tint and the lit limb's haze tint
  (`atmosphere.limb_srgb`).
- In the game (`ScaledSpace`, D68): `PlanetLook` reads the manifest and the star system's `radius_m` and `atmosphere_top_m`.
  The planet's frame puts the maps' north on the ephemeris's z (the game's +Y) and u = 0 toward the ephemeris's +x; no tilt or
  spin yet (the data has none). `assets/shaders/scaled_planet.gdshader` draws the surface on a coarse 64x32 sphere pushed out
  just enough to enclose the true one, finds each pixel's point on the true sphere (a round limb at any distance), samples
  the maps with seam-safe gradients (anisotropic, mipmapped), lights the relief only where the sun is up, with a hard
  terminator and a near-black night side. `assets/shaders/scaled_atmosphere.gdshader` is a shell to the atmosphere's top,
  added over it: sunlit air along each view ray, so the lit limb gets a faint warm rim and glow and the night limb none.
  Both keep T10's pinned layer depth. A body without built maps keeps T10's plain stand-in, with a warning.
- `scripts/planet_sheet.sh` photographs the planet from the station's rail, a 400 km orbit, 1 000 and 10 000 km up for
  the look sheets.

### §9.5 Running

`scripts/gen_assets.sh` runs `python3 -m tools.procgen build all --jobs N` (N the cores, at most four, or `PROCGEN_JOBS`);
`PROCGEN_MEM_MB` caps the memory the builds share. `scripts/run_tests.sh` runs the generator's unittests (`python3 -m unittest`) and, in `--quick`, warns when `assets/generated/` is older than `tools/procgen`. CI builds
on Linux only; the Windows and macOS jobs get the assets as an artifact (M9 D9.1). Assets are never committed. A human opening the project in the editor runs `scripts/gen_assets.sh` once
(Python 3.11+ and NumPy are the only requirements).

**On CI, in parts, and only what changed** (`scripts/asset_parts.py`, jobs `assets-plan`, `assets-part`, `assets`). CI builds with
`--record` (`tools/procgen/recorded.py`): each build runs in a process of its own that watches itself and leaves
`assets/generated/.records/<id>.json`, a digest of every repository file it opened, looked for or listed and of every module it
ran, the versions of Python, NumPy, Pillow and zlib, its output files' SHA-256, its seconds and its peak memory.

- *Plan:* the newest joined assets come from the cache; an asset whose record still holds is kept, the others are split over at
  most `PARTS` runners by `SECONDS` (an asset with no entry counts as a new hull's 300 s).
- *Join:* the parts' assets go among the kept ones. It fails on an asset that is missing, out of date or not the files its record
  names, prints each asset's hash, and saves the whole under one key, made of every record. Every later job restores that key.
- *No list of inputs to keep:* a generator that starts to read a new file has it in its record. A build that cannot be watched
  fails: one that starts another process, or reads another generated asset. A generator may not import the registry
  (`assets/__init__.py`), which would tie it to every asset (`test_asset_parts`).
- *Three reads are narrowed* (`NARROW`), because their files change with every ship: whether the ship catalogue has the asset
  (`outline_mesh.wanted`), whether a capital's pieces get torn metal (`chunk_pieces.torn_metal`), and a weapon's shot width
  (`crossing.shot_width`). The record keeps what that function returned.
- *The check on it all:* the nightly and the manual run build every asset; an asset whose record still held but whose bytes differ
  fails the join.
- `python3 scripts/asset_parts.py show` prints the split. A release takes the same cache and builds what is stale on one runner
  (`asset_parts.py update`).

**CI imports the textures once** (`scripts/imported_textures.py`, job `imported-textures`), for every job that runs the game: they are
most of an import's time, and 15 shards each took up to 20 minutes for it. The Linux shards get the meshes, scenes and sounds as
well (`--rest`). For the Mac the textures save an hour. Godot's BPTC encoder
(`thirdparty/cvtt`) takes eight blocks at a time with SSE2 and one at a time on ARM, and the streamed-texture importer takes one file
after another: 65 high-quality maps were 62 of the Mac job's 73 minutes, and 7 on a Linux runner. So a Linux runner imports the project
and hands on each texture's `.import`, its results and Godot's checksums, by which Godot on the Mac accepts them. The Mac imports the
meshes, scenes and sounds itself, and the plain compressed textures (the sky, the doors): Godot refuses those without the ETC2/ASTC copy
that `import_etc2_astc.macos` asks for, which the export needs. The arm64 export packs no lone BPTC file by itself, so the export plugin
(`addons/scs_export`) names each one. `imported_textures.py check` fails the job if the Mac encoded a streamed texture again.

M10's design for capital and organic hulls follows (D12.1, D12.2), moved from the milestone file on 2026-12-14 (T127);
[§22.1 and §22.3](capital-ships/framework-hulls-damage.md) say how it was built.

### D12.1 Capital assets

- One generator per hull in `tools/procgen/assets/` (for example `ea_omega.py`), on a shared capital parts library in
  `tools/procgen/parts/` (hull sections, plating, weapon mounts, interceptor domes, launch bays and tubes, engine blocks,
  rotating sections, antennae) and a style per faction in `tools/procgen/styles/`.
- The output contract every asset meets (§14.8, `docs/assets-civilian.md`), plus:
  - **sections** (`manifest.sections[]`): a name, a kind (`reactor`, `magazine`, `fuel`, `bridge`, `hangar`, `engine`,
    `habitat`, `structure`), its share of hull points, its convex pieces and hit volumes, the hardpoints it holds, and
    for the explosive kinds a blast energy (D12.6);
  - **hardpoints** for every weapon kind (turrets, beam emitters, interceptors, missile launchers, mine layers), launch bays
    and tubes (a fighter's start pose and exit direction), engines (thrust direction and share), rotating parts, lights;
  - **collision** from M7's builder (D73), one set of convex pieces per section, so the break-up's chunks keep collision;
  - **break-up chunks** cut along the sections' boundaries on the hull's atlas (`core/chunks.py`).
- Texel tiers as M7's station (D72): per-piece atlases for the broad paint and a shared detail layer tiled in world space,
  so a 1 to 3 km hull reads from 50 m.
- Skins: a panel mosaic; Minbari and ISA hulls a hexagonal grid instead (Q45).
- Low and high texture sets per hull; far representations as M6's D70; a triangle and VRAM budget per class (Q38).

### D12.2 Organic hulls and sheen

- `tools/procgen/core/sdf.py` (signed distance fields, smooth unions, metaballs, spline-swept bodies, noise displacement)
  meshed to the textured mesh writer's input.
- A view-dependent sheen layer over the four maps, as the liveries are a layer: spherical-harmonic iridescence for the
  Vorlons, the Shadows' black hulls with their faint purple sheen and moving surface patterns; one shader include, its
  parameters per style. The Vorlons' faint bioluminescent glow is part of their sheen layer; Shadow
  and Vorlon organic parts have no seams or panel lines (Q46).
- Fully organic and seamless: the Shadows and Vorlons. Semi-organic, organic shapes with visible seams and panels (Q47):
  the Minbari, the ISA and the Drakh; T06's shapes carry the panel skin there (Minbari and ISA: the hexagonal grid).
