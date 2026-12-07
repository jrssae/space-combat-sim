# M10.5-T21: the ready-to-apply Godot 4.8 move kit

2026-12-06, on **oscar** (Xeon E5-1680 v2, 2 x R9 280X). Every number here is oscar's; thesius is `(H)`. Base: `m10.5` at
`507ecdc6` (its code is `m10`'s `f6dd146b`). Nothing applied to any branch, nothing committed. The kit is T19's patch
(`t19-godot48.patch`) completed: five patches below, which apply cleanly to `m10.5`, in order.

## Existing tools (proven code first)

- **Godot 4.8-rc2** (2026-12-04) is still the newest 4.8 build on `godotengine/godot-builds`; no rc3 and no stable yet. The
  pins point at `godot-builds`, Godot's official build repository, which also hosts the stable releases (`4.7.2-stable` is
  there), so the move to `4.8-stable` is a version string and two hashes. The zip's SHA-256 was checked against the release's
  own `SHA512-SUMS.txt`; the templates' SHA-512 comes from that file.
- **gdext**: still no `api-4-8` (0.5.6 and master stop at `api-4-7`), so `native/` keeps `api-custom`. `GODOT4_BIN` comes from
  Cargo's own `[env]` table (`native/.cargo/config.toml`, `relative = true`, pointing at `.tools/godot/godot`), so
  `build_native.sh`, `cargo test` in `run_tests.sh` and CI need no script change. A `GODOT4_BIN` set in the environment still wins.
- **Streamed textures**: the generators now write Godot's own `streamed_texture_2d` sidecars, with every option the 4.8 importer
  has (read from `editor/import/resource_importer_streamed_texture.cpp` at 4.8-rc2). T19's converter is needed only for assets
  built before the kit.
- **The Shuttle's levels of detail**: Godot's own `EditorScenePostImport` hook and `ImporterMesh.generate_lods`. No custom
  simplifier.

## Why the Shuttle stopped, and the fix

Godot's `generate_lods` is unchanged from 4.7.2 to 4.8; meshoptimizer went 1.1.1 -> 1.3. `--verbose` shows the stop:
`LOD 1: 9874 triangles, error 0.078`, then `got 9774 triangles when asking for 4937`. It's a lock, not the error limit.
Probes on the built glb (`experiments/t21/glb_variant.py`, `glb_split_probe.py`, a 10-second import each):

| change to the glb | Godot 4.8 chain |
|---|---|
| none | 23 891, 9 874 |
| vertices welded at 1 or 5 mm | 23 891, 10 059 / 9 510 |
| normals smoothed under a 30 or 45 degree crease | 23 891, 9 596 / 9 222 |
| one colour (livery zone) everywhere | 23 891, 9 874 |
| `lods/normal_merge_angle` 20 to 89 in `_subresources` | no change (T19 saw the same) |
| one UV everywhere (no texture seams) | **23 891, 11 915, 4 566** |
| every normal smooth | 23 891, 9 785, 4 790 |

The crew shuttle's hull is a triangle soup with natural atlas charts (`parts/ea_shuttle.py` `soup`): 71 673 vertices for 23 891
triangles, many small charts. The Starfury has 32 666 for 34 732. Godot merges vertices only where UV, normal, colour and tangent
sign agree, so the hull reaches meshoptimizer as a web of texture seams, and 1.3 won't move them.

The fix keeps the hull's look: `tools/import/seamless_lods.gd`, a post-import script, makes each surface's levels with Godot's own
`ImporterMesh.generate_lods` on a copy without UVs and tangents. The levels index the same vertices, so the drawn hull keeps its
own UVs, normals, material and shadow mesh. The Shuttle's generator names the script in a `ea_shuttle.glb.import` sidecar it
writes (`Craft.seamless_lods`, the crew shuttle only). Results:

| build | Shuttle levels |
|---|---|
| 4.7.2, as today | 23 891, 11 165, 5 112 |
| 4.7.2 with the script | 23 891, 11 897, 4 548 (doesn't hurt 4.7.2) |
| 4.8-rc2, as today | 23 891, 9 874 (fails the 8 000 cap) |
| **4.8-rc2 with the script** | **23 891, 11 899, 4 550** |

The test is unchanged. `(H)`: at the levels' range, a collapse can now cross a chart seam, so a coarse level may smear the
texture a little along a seam. Check the Shuttle at 1 to 3 km.

## The patches, in the order to apply

| # | file | what |
|---|---|---|
| 1 | `t21-1-code.patch` | `native/Cargo.toml` `api-custom` + `Cargo.lock` (regex, aho-corasick, memchr, which), **`native/.cargo/config.toml`** (new), `bin/scs_native.gdextension` `compatibility_minimum = 4.8`, `project.godot` (`config/features` "4.8", texture streaming on), the exit-time guard in the six `PREDELETE` handlers (T19) |
| 2 | `t21-2-fixtures.patch` | the 9 parity recordings re-recorded on 4.8-rc2 (T19), `test_core_state` `MELEE_CONTACTS` 2959 -> 1394, and a provenance paragraph in `tests/fixtures/parity/README.md`. Review this one alone |
| 3 | `t21-3-generators-tests.patch` | `core/image.py` `streamed_sidecar`; `textured_mesh.import_sidecar` and `panorama.import_sidecar` write it (the 13 lossless lettering atlases untouched); `seamless_lods_sidecar` and `tools/import/seamless_lods.gd` (+ `.uid`); `ea_shuttles.py` `Craft.seamless_lods`; tests: `test_textured_mesh`, `test_panorama`, `test_planet` (the sidecar keys), `test_ea_shuttles` (the glb sidecar), new `tests/unit/test_seamless_lods.gd`, `test_mesh_assets` and `test_menu_compact` (T19) |
| 4 | `t21-4-scripts-ci.patch` | `setup_godot.sh` (4.8-rc2, godot-builds URL, SHA-256, a version check read from the pin), `setup_export_templates.sh` (4.8-rc2, SHA-512, 1.35 GB), `build_release.sh` (the templates' folder derived from the pin), `ci.yml` (the native cache key also follows the Godot version). `release_smoke.sh` has no version: unchanged |
| 5 | `t21-5-docs.patch` | `CLAUDE.md` (two "Godot 4.7.2" mentions), `docs/architecture.md` (stack table, D1, layout line), `docs/third-party.md` (Godot 4.8-rc2, templates, Jolt 5.6.0, SDL3, the four new build crates), `docs/research-notes.md` (the 4.8 row, the 4.8 templates) |

Every changed file is in exactly one patch (`experiments/t21/make_patches.sh` checks it). Historical "4.7.2" observations in
`architecture.md` (§ on preload errors, radar multimesh, D10) stay as they are.

## Test results (oscar, 4.8-rc2, the kit applied to a `--staged` copy of HEAD)

The five patches were applied to a `--staged` scratch copy (checked equal, file by file, to a fresh `git archive m10.5` with the
patches applied). The native library was built with `api-custom` against 4.8-rc2 (7 min 27 s). Only the Shuttle was rebuilt by
the patched generator; T19's converter streamed the other 516 VRAM maps.

| run | result |
|---|---|
| 4.8 import, every asset | clean, 241 s, no errors |
| compile check | 1 276 scripts clean (T19's 1 275 + `seamless_lods.gd`) |
| **GUT, `GUT_SLOW=1`, 6 shards** | **5 690 tests, 6 failing, all in the 3 files that fail on 4.7.2 at HEAD on oscar**: `test_blast_landing_parity` (4), `test_free_fall` (1), `test_rebase_in_play` (1, its 500 us gate: 942 us under load). `test_ship_lod_at_range` and the new `test_seamless_lods` pass |
| Rust kernel tests | 442 / 442 |
| procgen Python, 6 shards | 2 135 tests, 3 failing: `test_planet` (an old sidecar key, fixed in patch 3, its class re-run 9/9 OK); `test_far_mesh` `test_thin_parts_kept_and_buried_parts_gone` (mast -54.89 vs -55) and `test_ea_hyperion` `test_registered_built_alone_and_covered` (collision `worst_excess_m` 5.64), both failing the same on unpatched `m10.5` |
| Shuttle LOD, 4.7.2 and 4.8 (mini project) | see the table above |

## Not tried

- Export: the 4.8 templates were neither downloaded nor used (`build_release.sh`, `release_smoke.sh`), and nothing on Windows (M9).
- thesius `(H)`: the frame numbers are T19's, oscar only.
- CI from a fresh clone (the native build with `api-custom` in CI, the new cache key).
- The Shuttle's coarse levels by eye `(H)`, above.
- A full asset rebuild with the patched generators: only the Shuttle (a textured hull with streamed maps, lossless digits and the
  new glb sidecar) was rebuilt. The other assets came from the main checkout's build of the same generators (2026-12-06), with
  T19's converter turning their sidecars to streamed. The generators write the same text, checked by the Python tests.

## Steps to switch (the maintainer)

1. If a newer 4.8 is out (rc3, stable): change `GODOT_VERSION` and the hash in `setup_godot.sh` and `setup_export_templates.sh`
   (from the release's `SHA512-SUMS.txt`; the zip's SHA-256 via `sha256sum`), the version in `third-party.md`/`architecture.md`.
2. On the milestone branch, apply in order: `git apply docs/research/m10.5/t21-{1-code,2-fixtures,3-generators-tests,4-scripts-ci,5-docs}.patch`
   (or `experiments/t21/apply_kit.sh` on a `--staged` scratch copy to check first).
3. `scripts/setup_godot.sh` (installs 4.8), then `scripts/build_native.sh` (about 7.5 min: `api-custom` makes the bindings from the
   engine).
4. `scripts/gen_assets.sh` (every texture sidecar becomes streamed, the Shuttle gets its glb sidecar), then
   `.tools/godot/godot --headless --path . --import` (about 4 to 8 min).
5. With a newer build than rc2, re-check the parity recordings (`SCS_RECORD_FIXTURES=1`, README) before committing patch 2.
6. `scripts/run_tests.sh`, then commit as one reviewed merge (patch 2 its own commit).
7. Once a gdext release has `api-4-8`: set `features = ["api-4-8"]`, drop `native/.cargo/config.toml`, update `Cargo.lock` and
   `third-party.md`.
