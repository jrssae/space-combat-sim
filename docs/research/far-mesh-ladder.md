# Far mesh ladder: where each switch pays (M10-T131)

Measured 2026-12-14 on the maintainer's RX 6950 XT (RADV, Forward+, the maintainer's `user://` settings: MSAA 4x, motion blur,
high texture detail), 1920x1080, chase camera (70° vertical FOV; the station's view 50°), in the scratch copy
`reports/scratch/t131` with the HEAD assets of the day. The probe is `scripts/far_mesh_probe_node.gd` with three additions
(station phases through `far view station <km>`, one hull class per fleet, the CPU render time); it and its logs stayed in the
scratch copy. Triangles and draw calls below have the empty scene's 24 000 and 1 taken off. Outline scores are the far mesh's
`outline_iou` (top, side and front coverage against the full mesh on a 4K view at that distance; the worst view is quoted).
Nothing in the game, the generators or the shared assets changed.

## Headline

- **Triangles are cheap on this card.** A fleet of 16 Omegas at 15 to 19 km costs 0.72 ms GPU with full hulls (2.09 M
  triangles, 63 draws) and 0.42 ms with far meshes (0.08 M, 6 draws): about **0.15 ms per million triangles**. One far level
  of 3 to 6 k triangles costs about 0.001 ms. **A second or third far level past today's one saves under 0.005 ms a hull and
  loses outline** (halving a far mesh drops its worst view by 0.01 to 0.03, under the 0.95 the generator keeps). It does not pay.
- **What pays is the first swap, where it is missing or broken:**
  1. **Babylon 5 never draws its far mesh** (the swap is at 63.2 km, beyond the 50 km far plane and the 45.4 km shrink).
     Swapping at about 20 km cuts the station from 100 to 19 draw calls and 123 k to 28 k triangles.
  2. **The Asimov's far mesh is larger than its hull**: 33.7 k triangles (hull 13.4 k, band 20.3 k) against 19.4 k full, and
     its outline is 0.87. Sixteen Asimovs at 8 km cost **0.67 ms GPU with it, 0.41 ms without**.
  3. **Capitals past the tier radius (10 km) draw their full hull mesh**: `FarHulls` draws `CapitalShip.drawn_mesh()`, the
     whole full hull (`capital_ship.gd`, `tier_parking.gd`), so the far mesh (from 8.4 to 13.5 km) mostly never shows in play.
     Found by reading the code, not measured in play.
  4. **The Omega up close.** With its sections and props it draws 150 to 220 k triangles and 18 to 25 draw calls out to 10 km.
     A near level of 24 k (outline 0.943) at about 7 km takes that to 1 draw call. This is the one place where a second level
     pays, and it goes nearer, not farther.
  5. **Civilians and the crew shuttle get little from the importer's LODs.** A Saturn 8 draws 16.8 k triangles from 1 to 20 km;
     a far mesh would be 3.9 k (outline 0.947). The crew shuttle draws all 23.9 k at every distance until it turns into a dot.
- **Fighters need nothing.** The importer's LODs thin them well, and they become dots at 3.7 to 4.8 km.

## Where the hand-offs sit today

| Class | Importer LODs (by size on screen) | Far mesh (`mesh.lods[0]`) | Dot (2 px radius ships, 4 px props) | Past 50 km |
|---|---|---|---|---|
| Babylon 5 (8 km) | sections and props, near-only props by range | 63.2 km: **never reached** | 709 km (`FarProp`) | shrunk toward the eye, `lod_bias` 100 |
| Big capitals | weak (box hulls) | 7.9 lengths: Omega 13.5, Nova 11.9, Asimov 4.7 km | 150 to 355 km | not drawn (far plane) |
| Small capital (strike carrier, then 112 m) | good: 10.4 k, then 4.0 k at 5 km, 1.3 k from 10 km | built (2.8 k at 0.9 km) but not swapped in then (`CapitalStandin`); since rebuilt at 293 m as a `CapitalShip` that swaps to its far mesh (`docs/assets-capital/ships/raider_strike_carrier.md`) | 32 km | not drawn |
| Civilians | weak: Saturn 8 33.6 k, then 16.8 k; Panama and Skylark full to 10 km | none | Saturn 8 54, Saturn 4 37, Panama 25, Skylark 14 km | not drawn |
| Fighters | good | none | Starfury 3.8, Frazi 3.7, Nial 4.8 km | - |
| Small craft | Kestrel fair (13.7 k, then 6.1 k at 5 km); crew shuttle **none** (23.9 k throughout) | none | crew shuttle 8.4, Kestrel 11.6 km | - |

Size on screen at 1 080 lines is 771 px per radian: an Omega is 264 px long at 5 km and 66 px at 20 km, Babylon 5 is 308 px at
20 km and 123 px at 50 km, a Starfury is 12 px at 1 km.

## Per hull class: the proposed levels

"Gain" compares with today at the same distance; GPU and CPU are the probe's render times (single hull, so close to noise
under 0.02 ms). The "slope" figures are triangles times 0.15 ms per million, not measured directly.

### Babylon 5 (frame + drum)

| Level | From | Triangles | Outline (frame / drum) | Gain against today |
|---|---|---|---|---|
| Full sections, props by range | - | 122 to 310 k, 67 to 173 draws (2 to 30 km) | 1 | - |
| **Today's `_distant` mesh** | **about 20 km** (300 px long; it is 2.5 lengths, not 7.9) | 14 k (9.5 k + 4.4 k) | 0.96 / 0.99 | at 20 km: 123 k → 28 k triangles, 100 → 19 draws, GPU 0.416 → 0.376 ms, CPU 0.46 → 0.21 ms; at 30 km: 67 → 23 draws, GPU −0.035 ms |
| Candidate at 50 km | 50 km | 7.3 k (5.1 k + 2.3 k) | 0.945 / 0.99 | 6.6 k triangles fewer than the 20 km level: about 0.001 ms |
| Candidate at 100 to 150 km | 100 km | 4.1 k (2.9 k + 1.2 k) | 0.937 / 0.98 | 10 k triangles fewer: about 0.0015 ms |

Past the shrink (50 km and more) the station still draws 66 to 84 k triangles with its far meshes forced on (`capital far
far`), 145 k without. The rest is probably the station's other meshes drawn at full detail by the shrunk path's `lod_bias` 100
(not traced).

### Big capitals (Omega, Nova, Asimov)

The Hyperion was measured too, before it was rebuilt; the new hull (63 k triangles, its far mesh from 9.4 km) is not measured here.

| Hull | Today, near | Today's far (from, triangles, outline) | Proposed |
|---|---|---|---|
| Omega (hull + drum) | 193 to 219 k, 19 to 24 draws to 5 km; 153 k at 10 km; 102 k at 20 km in `full` | 13.5 km, 5.0 k, 0.93 / 0.95 | **near level 24 k at about 7 km** (190 px, outline 0.943); keep the 5 k far level. Between 7 and 13.5 km: about 130 k triangles and 17 draws fewer each (slope: 0.02 ms an Omega, 0.3 ms for 16) |
| Nova | 24.1 k, 2 draws, at every distance to 20 km | 11.9 km, 6.1 k, 0.946 | nothing: a 12 k level at 6 km (0.95) saves 12 k, 0.002 ms |
| Asimov (hull + band) | 19.4 k at 0.5 km, 9.7 k at 1 to 2 km, 7.3 k at 5 km, 3.3 k at 20 km | 4.7 km, **33.7 k**, 0.87 / 0.89 | **drop the far mesh** (the importer's LODs do better) or rebuild it under 3 k. 16 at 8 km: −0.26 ms GPU |

A far level at half today's triangles scores 0.92 to 0.93 on every big capital, at every distance from 5 to 150 km (the outline
check scales with distance, so it barely changes with range).

### Small capital (raider strike carrier)

Nothing. The importer's LODs take it to 1.3 k from 10 km, under its 2.8 k far mesh; keep the far mesh for the wireframe only, as
T125 (far meshes for Babylon 5, the strike carrier and every rotating section) decided. T122 (strike carrier rebuild) may change
the numbers.

### Civilians (Saturn 8 and 4, Panama, Skylark)

Trial far meshes built in the scratch copy with `far_mesh.build_far` (3 % of the cruiser budget, the generator's own steps):

| Hull | Today (importer) | Trial far mesh at 7.9 lengths | Outline | Gain |
|---|---|---|---|---|
| Saturn 8 | 16.8 k from 1 to 20 km | 3.9 k from 2.0 km | 0.947 | 12.9 k each; 24 in traffic ≈ 0.05 ms (slope) |
| Saturn 4 | 23.8 k to 2 km, 11.9 k after | 2.8 k from 1.25 km | 0.953 | 9 to 21 k each |
| Panama | 9.9 k to 10 km | 4.3 k from 0.96 km | 0.939 | 5.6 k each; needs a coarser grid to reach 0.95 under 2 k |
| Skylark | 23.1 k to 10 km | 12.0 k from 0.47 km | 0.941 | poor: the 384-cell grid is too fine for a 60 m hull |

### Fighters (Starfury, Frazi, Nial)

| Hull | 0.25 km | 1 km | 2 km | 5 km | Dot |
|---|---|---|---|---|---|
| Starfury (34.7 k) | 8.7 k | 8.7 k | 3.6 k | 1.2 k | 3.8 km |
| Frazi (3.4 k) | 1.7 k | 0.85 k | 0.85 k | 0.2 k | 3.7 km |
| Nial (13.1 k) | 6.5 k | 3.3 k | 3.3 k | 3.3 k | 4.8 km |

No new level. A 32-Starfury fleet at 1 to 1.25 km is 0.44 ms GPU in all.

### Small craft (crew shuttle, Kestrel)

| Hull | Today | Proposed |
|---|---|---|
| Crew shuttle (`ea_shuttle`, 38 m) | 23.9 k at every distance, dot at 8.4 km: the importer made no LODs | find out why its import has no LODs (a generator or import flag); the trial far build hit the 6 GB cap |
| Kestrel (`ea_atmo_shuttle`, 52 m) | 13.7 k to 2 km, 6.1 k at 5 km, dot at 11.6 km | optional: trial far mesh 2.1 k from 230 m, outline 0.958 |

## Build work each change needs

| # | Change | Generator | Game code | Tests | Gain |
|---|---|---|---|---|---|
| 1 | Babylon 5 swaps to `_distant` at about 20 km | `babylon5_station.add_far_meshes_of` passes its own `from_m` (`add_far_meshes` gains the argument); the manifest is rewritten, the meshes stay | none (`RenderPiece` already swaps); look into the shrunk path's `lod_bias` for the rest | `test_far_mesh` (the argument), `test_far_mesh_asset` (the station's swap); (H) look at 15 to 25 km | 100 → 19 draws, 123 k → 28 k triangles at 20 km |
| 2 | Asimov far mesh | `ea_asimov`: drop `lods` or rebuild under the budget (the band is a thin ring) | none | Python: a far mesh is never larger than its piece | 16 hulls: −0.26 ms GPU |
| 3 | Tier capitals draw their far mesh | none | `CapitalShip.drawn_mesh()` or `TierParking` gives `FarHulls` the far mesh when the piece has one | `test_far_hulls`, `test_far_mesh_asset` | Omega hull 50 k → 3.7 k a far capital |
| 4 | Omega near level | `far_mesh.add_far_meshes` builds a list of levels (triangles and lengths each), `mesh.lods[0..n]` | `FarMeshRange` and `RenderPiece`: one node per level, each the visibility parent of the level before (begin and end ranges, the same fade), `capital far` per level | `test_far_mesh_range` (N levels, no gap, no overlap), `test_far_mesh` (two levels), the probe | about 130 k triangles and 17 draws an Omega from 7 to 13.5 km |
| 5 | Saturn 8 and 4 far meshes | `saturn_family` calls `add_far_mesh` | ships draw a far node with a visibility range (ships are not `RenderPiece`s); `FarHulls` takes it for tier ships | ship and far mesh tests | 9 to 21 k triangles a freighter |
| 6 | Crew shuttle LODs | the import of `ea_shuttle` | none | an LOD-count check for every hull | 23.9 k → a few k past 1 km |

Small hulls (Panama, Skylark) need the far grid scaled to the hull (`GRID_CELLS` per length) before far meshes pay there.

## Recommendation

**For Babylon 5: one swap, at about 20 km, using the meshes it already has. Do not build the 50, 100 and 150 km levels.** Each
saves under 10 k triangles (about 0.0015 ms), and the frame's outline drops to 0.94 at 50 km. What pays is the first swap itself:
between 20 and 45 km the station drops from about 100 draw calls to 19 and draws a quarter of the triangles. Check by eye at 15 to 25 km (H).

For the rest, in order of gain: fix the Asimov's far mesh (2), let tier capitals draw their far mesh (3), then the Omega's near
level (4, the only case for multi-level support). Civilian far meshes (5) and the crew shuttle's LODs (6) are cheap tidy-ups.
Fighters need nothing. On this card the whole set is worth about 0.3 to 0.6 ms in a 16-capital fleet scene and well under
0.1 ms anywhere else. Draw calls (CPU) gain more than triangles do.
