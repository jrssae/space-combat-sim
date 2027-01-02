# Capital ship assets: shared guidance

## Output contract

The civilians' (`docs/assets-civilian.md`, "Output contract"), per asset id in `assets/generated/<id>/`: `<id>.glb` with
its four maps and the low texture set's three, `<id>.obj`, the break-up chunks, `hardpoints.json` and `manifest.json`. A
capital adds:

| Where | What it is |
|---|---|
| `manifest.collision` | the compound collision (below): `max_shapes`, `max_hull_points`, `pieces[]` (one per break-up chunk, each with its convex shapes and their hit volumes) and `coverage` |
| `hardpoints.cradles[]` | docking hardpoints for a carrier's fighters (below) |
| `hardpoints.jump_point` | where the ship opens its own jump point: `position`, `forward` |
| `hardpoints.collision` | empty: the legacy box and capsule list is replaced by `manifest.collision` |

## Compound collision (M7's D73; M7-T03's builder, the carrier's helpers merged in by M8-T07)

`tools/procgen/core/collision.py`, general: one builder for M7's station, the Saturns' and the cargo pod's pieces and the
carrier (M10-T19 built a second one on its branch; M8-T07 folded it into M7-T03's, keeping M7's API and manifest format).

- **Shapes.** A part names its collision as convex shapes: `box` (centre, size, basis; `box_around` fits one round points), a
  `capsule` (centre, radius, height, basis; `capsule_between` puts one between two end points) or `hull` (the convex hull of
  a few points, cut down to the budget's point count). A concave part is several shapes: `ring_sectors` cuts a ring into
  convex sectors so its hole stays open, and `prism_points` gives the corner points of a round part's hull. A starboard
  part's shapes give their port twins with `mirrored("x")`.
- **Pieces and the budget.** Shapes are grouped by the asset's pieces (here the break-up chunks, so a chunk keeps its
  collision; D12.1's sections later). `Budget(max_shapes, max_hull_points)` is what one body may carry (128 and 32 by
  default; the carrier asks for 64 shapes). `merge_to_budget` joins a piece's shapes pairwise down to the budget (the pair
  whose common box adds the least empty space first); `section` writes the pieces.
- **Coverage.** Two measures. `coverage` takes the render triangles (the station, the Saturns): the widest gap and the
  farthest excess. `skin_coverage` takes a hull's sampled skin (the carrier): every skin point lies within `tolerance_m` of a
  shape (`covered`, `worst_gap_m`), and no point of the shapes' joint outer surface is further than `reach_m` from the skin
  (`within_reach`, `worst_excess_m`). The second is what keeps a ring's hole and a cradle's approach open: one hull round a
  ring fails it.
- **The manifest.** `collision` is `{max_shapes, max_hull_points, pieces[]}`; each piece is `{name, aabb_min, aabb_max,
  bound: {center, radius}, shapes[], hit_volumes[]}`. Shapes are `{name, type}` plus `position`, `size` and `basis` (box),
  `position`, `radius`, `height`, `axis` and `basis` (capsule, as `hardpoints.collision` wrote them) or `points` (hull), all
  in the body frame; `hit_volumes` holds a box or capsule per shape (a hull's tightest box) for the native hit sweep. The
  carrier adds `coverage`. `core/manifest.py` validates the section; `collision.shapes_of` reads it back. The game reads it
  with `CollisionPieces`: the station builds a body per piece (`CollisionBodies`), the carrier puts every shape on its one
  body (`CompoundCollision`, named by piece).
- **Tests** (`tools/procgen/tests/test_collision.py`): hull corners and the point budget, distances, the merge, both coverage
  measures, moves and mirrors, a ring covered with its hole open, one hull round a ring failing the reach check, the
  section and its validation, reading it back, determinism.

## Capital framework (M10-T05)

What every capital generator is built from. A generator composes **modules**, names the **damage section** each belongs to
and hands a `CapitalSpec` to `core/capital.build`, which writes the whole contract. `capital_test_cruiser` is the worked
example.

```
tools/procgen/parts/capital.py           Module (a part, its collision shapes, its hardpoints, in one frame), Hardpoint, twins, mounts
tools/procgen/parts/capital_hull.py      hull_section (lofted through stations), prow, armour_plates
tools/procgen/parts/capital_weapons.py   turret_mount, beam_emitter, interceptor_dome, missile_launcher, mine_layer
tools/procgen/parts/capital_bays.py      launch_bay, launch_tube
tools/procgen/parts/capital_engines.py   engine_block
tools/procgen/parts/capital_fittings.py  rotating_section, antenna, lamp
tools/procgen/styles/capital.py          CapitalStyle (a faction's paint and skin); the skins PanelMosaic, HexGrid, Seamless
tools/procgen/core/capital.py            Section, PieceSpec, CapitalSpec, problems (the checks), build (the writer)
tools/procgen/core/budgets.py            the class budgets (Q38, "Class budgets" below) and a texture set's memory
tools/procgen/assets/capital_test_cruiser.py   the test hull: one of every part, every section and hardpoint kind
```

- **Modules.** Every library part returns a `Module`: placing, turning (`transformed`, `mounted` for a part built on a
  mount) or mirroring it moves its mesh, its collision and its hardpoints together. A starboard module (`side` RIGHT, its
  name ending `_r`) gets a port twin, as do sections named `..._r`. Any other mesh joins through `capital.module(name,
  mesh, shapes)`: this is where M10-T06's organic bodies come in.
- **Sections** (`manifest.sections[]`): `name`, `kind` (`reactor`, `magazine`, `fuel`, `bridge`, `hangar`, `engine`,
  `habitat`, `structure`), `hull_share` (they add up to 1), `piece`, `chunk` and `collision` (the names of its break-up chunk
  in `hardpoints.chunks[]` and of its entry in `collision.pieces`, where its convex shapes and hit volumes are; `shapes` and
  `hit_volumes` count them), `hardpoints` (the names it holds), `modules`, `aabb_min` and `aabb_max` (body frame), and
  for the explosive kinds (`reactor`, `magazine`, `fuel`) `blast_energy_j`. A section is whole modules, so its chunk is cut
  along its modules' boundaries on its piece's atlas and keeps its own collision.
- **Pieces** (`manifest.pieces`, the station's form): `hull`, whose mesh is also the manifest's `mesh` (`<id>.glb`), and one
  piece per rotating section (`<id>_<piece>.glb`) with `pivot` (body frame, on its axis), `axis` and `spin_rad_s`. A piece
  has an atlas of its own with the high texture set and the low one a mip level down ("Class budgets"). A rotating piece's mesh and its sections' collision are in its
  own frame, on the pivot (as the station's drum: the game drives it as an `AnimatableBody3D`); its chunk draws with its own
  piece's maps, not the hull's.
- **Texel tiers** (D72): the piece's atlas carries the paint, the frame lines and the plating (tens of centimetres a texel
  on a 300 m hull); every opaque surface's `world_detail` names one shared 16 m tile (`<id>_detail_albedo.png`,
  `_normal.png`) that the game lays triplanar in the mesh's own space (`MeshAssets`), so a 1 to 3 km
  hull reads from 50 m. A hull too big for one atlas takes a bigger one within its class's budget.
- **Skins** (`styles/capital.py`): `PanelMosaic` by default; `HexGrid` for the Minbari and the Interstellar Alliance (Q45:
  `core/seams.Hexes` on the atlas and a hexagonal tile); `Seamless` for the Shadows and Vorlons (Q46: no seams, no tile).
  `CapitalStyle.surface` gives opaque surfaces `sheen` ("Sheen layer"), `coat` (`share` of the coat, `roughness`), `glint` (`specular`, `grazing_rough`). `manifest.skin`
  names the skin.
- **Seam finish** (Q69, T73): every new hull wears the Hyperion's. Its style's grooves are baked 0.22 as deep and 0.6 as wide
  as drawn, its seam lines 0.89 dark (`Style.seam_depth`, `seam_width`, `panel_line_darkness`, the defaults); its skin's
  near-field tile has lines 0.6 as wide and grooves and line darkness half the full tile's (`tile_width`, `tile_soft`), and a
  fifth of its plates are painted in the hull's own colour up to half as dark (`patches`, `darkest`; `patch_tiers` for a few
  fixed shades instead: `core/seams.PatchPlates`). `HexGrid` softens its tile alike, without patches. A style sets its own
  values only on purpose. The hulls built before Q69 pin their finish until T74 (`styles.LEGACY_SEAMS`,
  `styles/capital.LEGACY_SKIN`, `styles/capital.pinned`): the Omega's fleet finish, the Hyperion's option looks B and C, the
  test cruiser, the organic test hull, and every fighter, civilian, station and raider style.
- **Hardpoints** (`hardpoints.json`, body frame, rotating pieces at rest): the ships' contract (`pods` filled from the
  engines, `nav_lights` from the lamps, `turrets` left empty: D61's civilian turrets are not these), plus, each entry with
  its `name`, `section` and `position`:
  - `weapons[]`: `kind` (`turret`, `beam`, `interceptor`, `missile`, `mine`), `forward` (the boresight at rest; the way
    a missile or a mine leaves), `up` (the mount's normal) and the kind's numbers (`traverse_deg`, `elevation_deg`,
    `barrel_m`, `barrels`; `arc_deg`, `aperture_m`; `radius_m`; `cells`, `cell_m`; `mouth_m`);
  - `bays[]`: `kind` (`bay` or `tube`), `position` (where a craft starts), `forward` (its nose and the way out), `up`,
    `exit` (the mouth's centre) and `mouth_m`, `depth_m` or `radius_m`, `length_m`;
  - `engines[]`: `thrust` (the push on the ship), `exhaust`, `share` (1 in all), `radius_m`; `retros[]`, braking, alike;
  - `rotors[]`: `piece`, `pivot`, `axis`, `spin_rad_s`, `sections`;
  - `lights[]`: `direction`, `role` (`port`, `starboard`, `top`, `beacon`, `flood`), `colour` (linear RGB), `range_m`; or `tip` with
    `radius_m` (`tip_light`, `CapitalTipLights`), blinking with `blink`;
  - `marks[]` (painted lettering): `position` (the letter's centre on the face), `normal`, `up`, `text` (`initial`, the
    ship's first letter, or a fixed string), `height_m`, `colour`, optional `stretch` (wider print) and `glow` (its flood lamp's light, below); with `mark_atlas`
    (`file`, `chars`, `columns`, `glyph_height_share`, `widths`, `tracking`, `space`: the letters' own widths, so `HullMarks.offsets`
    spaces them as type) when any exist. `parts/capital_fittings.hull_mark` makes one; `core/glyphs.py` draws a bold condensed
    sans A to Z and 0 to 9 (strokes in code, edges antialiased) into `<asset>_marks.png` (6 by 6 cells of 256 px, lossless with mipmaps, sampled anisotropically; no geometry or
    hull texture spent). **A lamp's light on a name**: a flood's pool is baked into the hull, which a name and its board stand in front of,
    so they are given the same lamp as `glow` (`Flood.glow`: where it stands and shines in the mark's own frame, its cone, range, linear
    color and strength). The game works the pool out on the letters and the board (`hull_mark_lit.gdshader`, `hull_board_lit.gdshader`,
    `mark_light.gdshaderinc`), the same sum as the bake's (`hull_decals.flood_light`; `tests/test_mark_light.py` holds them together), so
    the plate, the board and any name on it are one pool. Paint gives back as much as it is light: black print stays dark and keeps the
    plain shared material. Far away the letters in one light share a draw call, and the far mesh's painted board has the light in its
    glow map. The lamp must stand well off the plate and over the name (`ea_hyperion_marks.arm_flood`): 3 m off, it lights only the
    paint round its foot;
  - `chunks[]` gain `piece`; `jump_point` as the carrier's.
- **Collision** (above): one entry of `collision.pieces` per section, named for it, with `piece` (the body that carries
  it); 64 shapes a section and 32 points a hull by default; `coverage` over the whole skin. A bay's hall and a rotating
  collar's bore stay open (four walls and a back; ring sectors).
- **The interior layer** (as Babylon 5's halls: docs/assets-station.md): every `bay`'s hall, a box from its
  hardpoint (`capital_bays.hall_of`: the mouth `exit` plus a sixth of its height, `mouth_m` across, `depth_m` back), takes the
  faces inside it (not the frame on the mouth's plane) out of the piece's glb into
  `<id>_interior.glb` (`mesh.interior_file`, `interior_triangles`; the chunks keep them). The game draws it under the hull's
  mesh on `LightRig.INTERIOR_LAYER` with the hull's materials, so the sun never lights a hall; a ship in a hall goes on that
  layer too (`InteriorZones.for_bays`: one trigger volume of the halls, a child of the ship, from 8 m inside the mouth, or `porch_m` ahead of it under a roof); a
  doorless bay's `bay` light is lit (`CapitalBayLamps`) and every bay lamp lights the interior layer alone
  (`LightEmitter.interior_only`), so none shows through the hull. Launch tubes are bores, not halls.
- **Also written:** `far` (M6's D70: the bounding sphere and silhouette areas), `budget` (`class`, `triangles`,
  `texture_mb` and `texture_mb_low` of this build), `dimensions_m`, and `notes` (what is not final).
- **The checks** (`capital.problems`, run by `build`): unknown kinds, shares that do not add up, an explosive section
  without a blast energy, a module in no section, a section with no module, names that repeat, thrust shares that do not
  add up, a piece beside the hull that does not spin.
- **Tests:** `test_capital_parts.py`, `test_capital_style.py`, `test_capital_framework.py`, `test_budgets.py`,
  `test_capital_test_cruiser.py` (Python); `tests/unit/test_capital_framework_asset.gd` (the test hull loads in Godot).

**The test hull**, `capital_test_cruiser`: the stand-ins' cruiser (300 by 60 by 45.6 m with its bay and antenna), 3 646
triangles, a 2 048 px hull atlas (12 cm a texel) and a 1 024 px one for the rotating section: 19.3 MB at high and 6.8 MB at
low, inside the cruiser's row; ten sections (every kind), 13 weapon mounts (every kind), a bay and two tubes, four engines,
a rotating habitat section, four lamps. The explosive sections' blast energies are placeholders until M10-T03
(`manifest.notes` says so). Pictures (gitignored): `references/screenshots/M10-T05 capital framework/test hull/`.

## Organic hulls and the sheen layer (M10-T06)

What the Shadows', the Vorlons' and the semi-organic hulls (Minbari, Interstellar Alliance, Drakh) are built from, on top of the
capital framework above. `organic_test_hull` is the worked example.

```
tools/procgen/core/sdf.py           Field (a body as a signed distance): sphere, ellipsoid, round_cone, box, torus, metaballs, swept;
                                    union, smooth_union, subtract, smooth_subtract, intersect; displaced (noise), ribbed; mesh, solid
tools/procgen/core/isosurface.py    extract: a field's skin as triangles (marching cubes on a sparse grid, its table generated)
tools/procgen/core/decimate.py      decimate: a closed mesh thinned to a triangle budget (quadric edge collapses, in rounds)
tools/procgen/core/sweep.py         Path (a curve with frames that do not twist), spline, tube (a limb's skin written directly)
tools/procgen/core/organic.py       sectioned (one body cut into a module per section), module, convex_pieces (collision)
tools/procgen/core/sheen.py         Sheen (the sheen layer's numbers), sh_from_lobes (a colour over directions)
tools/procgen/parts/organic.py      body parts as fields: lobe, pod, limb_root, body; limbs as modules: limb, taper, ribs,
                                    claw_path, leg_path, tendril_path
tools/procgen/parts/organic_petal.py  PetalPose, petal (a shell that morphs between a closed and an open pose), ring_of
tools/procgen/styles/organic.py     the looks: VORLON, SHADOW, HexColours and hex_style (MINBARI, WHITE_STAR, VICTORY)
tools/procgen/assets/organic_test_hull.py   the test hull: every organic part on one cruiser-class body
assets/shaders/hull_sheen_layer.gdshaderinc the layer; hull_organic.gdshaderinc the hull shader over it
src/rendering/hull_sheen_material.gd        HullSheenMaterial: a surface with a `sheen` draws with it
scripts/organic_sheet.sh            the looks photographed, a column a look
```

- **A body is a field, not triangles.** A generator melts body parts together (`parts/organic.body`: `smooth_union` with a
  fillet, then seeded relief), so lobes join. Limbs that stand on their own (spines, claws, legs, tendrils) are
  written directly along a path (`sweep.tube` through `parts/organic.limb`), with one UV chart along the limb. A limb is rooted by melting a `limb_root` of the same path into the body.
- **Meshing** (`sdf.mesh`): marching cubes at `cell_m`, only in the blocks the skin can pass through (a field's `lipschitz`
  and `slack` bound that), then thinned to the triangles asked. Watertight for every corner pattern (the case table is
  generated by one rule that neighbouring cubes share), the same mesh for the same field and cell, whatever the block size.
  Far from its box a field answers with the box's distance.
- **Normals.** `Mesh.vertex_normal` carries the field's own normals through every transform, so a body cut into sections
  still shades as one.
- **Sections** (`organic.sectioned`): the body is meshed once and cut into one module per damage section by region fields
  (a face goes to the region it is deepest in); limbs and petals are modules of their own in their sections. The framework
  then writes chunks, collision and hardpoints as for any capital hull, so D12.5's sections work on organic hulls.
- **Collision** (M7's builder, D73): convex hulls per section. A body is fitted part by part: each field it was melted
  from (`parts=`) gets the hulls of its own share of the skin, with points inside the body so a piece is solid,
  not a slab; `convex_pieces` cuts a piece further only where its hull would bridge a hollow deeper than the tolerance.
  Limbs get a hull per run of their sections; a petal's is fitted as a shell. Sections overlap a little at their cuts.
- **Petals** (`organic_petal.petal`): a thin leaf-shaped shell hinged at its root, built at any `opening` between a closed
  and an open `PetalPose` on one set of triangles (a hull task can write the two ends as poses). The test's closed
  pose is the Vorlon destroyer's measured petal (T01): 56 m long, chord 17.8 m, depth 6.9 m.
- **Skins.** The Shadows and Vorlons are `Seamless` (Q46: no seams, no tile). A seamless hull still gets its low texture
  set a mip level down. The semi-organic hulls take `HexGrid` (Q45, Q47): hexagons on the atlas and in the shared tile.
- **Budgets:** an organic hull is held to its class row like any other ("Class budgets"); the body's triangles are what
  `sectioned` is asked for.

### Sheen layer

A layer the game's shader lays over the four maps, as the liveries are a layer: nothing is baked. A style names a `Sheen`
(`core/sheen.py`); `CapitalStyle.surface = {"sheen": ...}` writes it on every opaque surface of the manifest;
`MeshAssets.paint_material` gives such a surface `HullSheenMaterial` (`hull_organic.gdshader`, `hull_brushed.gdshader` for brushed
metal: the four maps, the detail tile, `hull_sheen_layer.gdshaderinc` over them). Every number of a `Sheen` is a uniform of the
same name (tested). Motion reads the shader's `TIME`: a visual only.

| Effect | Numbers | What it does |
|---|---|---|
| Iridescence | `iri_sh` (nine spherical-harmonic RGB coefficients, `sh_from_lobes`), `iri_strength`, `iri_base`, `iri_power`, `iri_view`, `iri_metal`, `iri_wave`, `iri_wave_s` | a colour by direction mixed into the paint towards the rim; fixed on the hull or sliding with the view; wandering in slow waves |
| Pattern | `pattern_scale_m`, `pattern_cells` (0 mottling, 1 cells with seams), `pattern_edge`, `pattern_cover`, `pattern_dark`, `pattern_tint`, `pattern_iri`, `pattern_rough`, `pattern_speed_mps` | mottling or cells in the hull's own space; darkens the paint, dulls it, breaks the iridescence up; may drift |
| Living skin | `pattern_spots`, `pattern_pulse`, `pattern_pulse_s` | spots between the blotches; blotches and spots swell and fade, each patch on its own beat |
| Ridges and pools | `pattern_relief`, `liquid`, `liquid_dish`, `liquid_tint`, `liquid_flow_mps` | the seams between cells stand up as dull ridges; each cell is a pool of glossy liquid, higher at its edges, slowly rippling |
| Glow | `glow_colour`, `glow_energy`, `glow_veins`, `glow_rim`, `glow_pulse_s`, `glow_pulse` | a faint light of the hull's own, even or in the pattern's veins, breathing |
| Brushed metal | `brush`, `brush_*` | fine lines round the hull, which draw highlights out |
| Clear coat | `coat` | the share of `settings.hull_sheen` the skin takes |
| Variant | `variant_share`, `variant_tint`, `variant_sh`, `variant_glow`, `variant_all` | a second colouring worn by a share of the ships |

The looks (`styles/organic.py`; the maintainer's picks, 2026-11-21, from the sheets in
`references/screenshots/M10-T06 organic and sheen/`):

- **Vorlon** (`VORLON`, seamless): yellow-green with bold dark mottling, soft-edged, alive as a cuttlefish's skin (blotches
  that swell and fade, small spots opening and closing between them), a green-gold to violet iridescence that wanders, a
  faint breathing glow, deep blue petals.
- **The red-based Vorlons.** A fifth of Vorlon hulls (`variant_share` 0.2) are copper-brown with the same mottling, their
  petals still blue. The rule: `HullSheenMaterial.variant_for(sheen, ship_name)` draws it from a seeded hash of the ship's
  own name (no shared generator; the same ship is the same colour in every run) and the ship puts it on its drawn pieces
  as the instance uniform `skin_variant` (`RenderPiece.set_skin_variant`; `CapitalShip.skin_variant`). `variant_all` (the
  generator option `variant`) turns every ship, for look sheets.
- **Shadow** (`SHADOW`, seamless): the blackest skin in big slow cells. The seams are raised, dull ridges, darker than the
  skin, with a faint violet in them; each cell is a pool of glossy black liquid drawn up where it meets its ridge.
- **Hexagonal hulls** (`hex_style(HexColours)`): a hint of sheen at the rim and soft mottling, in a colour set a hull. The
  hull task hands its own set; three are made from the show's stills:

| Set | For | Skin | Mottling | Sheen |
|---|---|---|---|---|
| `MINBARI` | the Minbari hulls (T28, T39's Nial, T58's Flyer) | blue | dark blue | cyan to deep blue, no purple |
| `WHITE_STAR` | the White Star (T33) | silver | violet-blue veining | pale violet |
| `VICTORY` | the Victory class (T34) | charcoal | dull, muted red markings | steel blue |

**The test hull**, `organic_test_hull` (not a ship of the show): a cruiser-class body 300 by 180 by 97.6 m: a head, three
lobes round a core, a ribbed tail and two pods as one skin cut into `head` (bridge), `core` (reactor) and `tail` (engine);
a claw and three ribbed legs a side, three tendrils, three half-open petals. 50 250 triangles (the cruiser's 60 000), one
4 096 px atlas (11 cm a texel): 53.3 MB at high and 13.3 MB at low (56.0 / 16.0). Eight sections, 94 convex shapes; every
skin point within 3.1 m of the collision and the collision within 2.9 m of the skin. A beam on the head, one engine on the
tail. About 90 s to build and 7 GB at its peak, so it is built alone (`BUILD_ALONE`). Options: `look` (`vorlon`, `shadow`,
`minbari`, `white_star`, `victory`), `variant`, `cell_m`, `body_triangles`.

- **Tests:** `test_sdf.py` (fields, the mesher, the decimator, a mesh's own normals), `test_organic_parts.py` (paths,
  limbs, petals, a sectioned body and its collision), `test_sheen.py` (the harmonics, the numbers against the shader and
  the material, the looks), `test_organic_test_hull.py` (Python); `tests/unit/test_organic_test_hull_asset.gd` (the hull
  draws with its sheen, both texture sets, the per-ship variant).
- **Open:** the red colouring reaches a `CapitalShip`'s pieces and fighters (`HullSheenMaterial.variant_of_asset`). What moves (the Vorlons' skin, the Shadows' liquid) is judged in a
  windowed run `(H)`; the sheets are stills. The hexagons are laid on three projections, so they distort where a body
  curves sharply (limbs, pods).

## Class budgets (M10 Q38)

What a hull of each class may cost. Every M10 hull task names its
hull's class and stays inside its row; `tools/procgen/core/budgets.py` repeats the table (`CLASS_BUDGETS`, `over_budget`)
and `test_budgets.py` reads this one and holds the two together.

| Class | Triangles | Atlases | Normal map | High set, MB | Low set, MB |
|---|---|---|---|---|---|
| fighter | 40 000 | 1 x 2 048 px | 4 096 px | 32.0 | 10.0 |
| small_craft | 30 000 | 1 x 2 048 px | as the atlas | 16.0 | 6.0 |
| cruiser | 60 000 | 1 x 4 096 px | as the atlas | 56.0 | 16.0 |
| capital | 100 000 | 2 x 4 096 px | as the atlas | 122.7 | 42.7 |
| dreadnought | 150 000 | 4 x 4 096 px | as the atlas | 216.0 | 56.0 |

- **Triangles**: the whole hull, every piece, the same in both texture sets. The importer's levels of detail come on top.
- **Texture memory** is one texture set on the card as the game imports it: block compressed with mipmaps, half a byte a
  texel for the colour, ORM and glow maps, one for the normal map (53.3 MB a 4 096 px atlas, 13.3 MB a 2 048 px one), plus
  the shared 1 024 px detail tile (2.7 MB, the same in both sets). Only one set is loaded.
- **Crease band maps**: one BC4 map a piece whose band the shader cuts, in both sets.
  The capital row holds one at 4 096 px and one at 2 048 (13.3 MB); the Omega's drum takes its at half size (`band_shrink`).
- `PieceSpec`: `normal_shrink` shrinks the normal map, `fine_color` puts the high set's color map in BC7. Both are budgeted.
- **High** is the atlas at its full size. **Low** is one mip level down: every map of the set half as wide (2 048 px for
  4 096, 1 024 for 2 048, a fighter's 4 096 px normal map 2 048), about a quarter of the memory; it also keeps the major
  seams alone. `core/capital.py` writes both (`LOW_SHRINK`); the low set names its own
  glow map, which the game's hull material takes with the others (`MeshAssets.map_file`).
- **A fighter** may carry a normal map twice its atlas, as the Starfury does. The fighters and civilians built before M10
  write their low set at full size; they are not held to the low column until a task says so.
- **Which class**: fighters; small craft (shuttles, pods, the Flyer); cruisers up to about 600 m; capitals to about 2 km;
  dreadnoughts beyond. The hull task chooses, by what the hull needs up close.

**The GPU test behind it** (`scripts/class_budget_probe.sh`, on the maintainer's RX 6950 XT, `forward_plus`, uncapped): 96
stand-in hulls, each at its class's ceiling, in view at once: 2 dreadnoughts, 6 capitals, 12 cruisers, 16 small craft and 60
fighters of 18 types (so 18 hulls' textures), each surface with four maps and the detail tile laid triplanar as the game
lays it. The empty scene takes 0.33 ms of GPU time at 1920x1080.

| Run | Frames a second | GPU time, ms | Draw calls | Triangles drawn |
|---|---|---|---|---|
| 1920x1080, levels of detail on | 1 195 to 1 235 | 0.59 to 0.76 | 31 | 0.40 to 0.54 million |
| 1920x1080, none (every hull at full detail) | 506 | 1.87 | 27 | 4.5 million |
| 3840x2160, levels of detail on | 440 to 678 | 1.30 to 2.09 | 38 | 0.62 to 0.76 million |
| 3840x2160, none | 272 | 3.48 | 27 | 4.5 million |
| 1920x1080, twice the triangles, none | 354 | 2.74 | 27 | 9.0 million |

The ranges are the fleet spread out and the fleet with one dreadnought 50 m off the camera, across the whole view. The
fleet's high sets took 1 091 MB in the renderer (1 069 MB by the table's arithmetic); the test hull's high set 18 MB (19.3).
The card's own counter (`mem_info_vram_used`) rose from 5 761 to 7 608 MB, with other programs holding most of the rest.
**Texture memory is what binds, not triangles**: twice the triangles with no level of detail still draws in under 3 ms, while
a fleet's textures are a gigabyte at high and about 270 MB at low. Pictures (gitignored):
`references/screenshots/M10-T05 capital framework/probe*/`.

## Far meshes (M10-T89)

Every capital piece has a far mesh, built from the finished piece by `core/far_mesh.py` and drawn past
`from_m` (architecture §22.15): about 3 % of the class's triangles (3 000 for a capital), more (up to twice) when the outline needs
them, its own atlas of at most 1 024 px. **The class budget counts the drawn mesh only** (maintainer, 2026-11-26), not
the far mesh.

**Q145:** the outline floor falls as the swap moves out (0.95 to 0.80) and the large shapes hold (`core/far_floor.py`); tests
call `assert_far_mesh_holds`.

One-sided skins need a back (`core/far_backing.py`).

The tables here are the first measurement, on the hulls of that time; today's counts are in [far-meshes.md](../architecture/capital-ships/far-meshes.md).

| Hull | Full, triangles | Far, triangles | Outline IoU top / side / front | Swap, km | Far texel, m |
|---|---|---|---|---|---|
| `ea_omega` hull + drum | 15 982 + 1 876 | 2 736 + 314 | 0.969 / 0.962 / 0.959 (drum 0.99) | 13.5 | 1.7 |
| `ea_nova` | 24 136 | 6 170 (twice its share) | 0.959 / **0.949** / 0.957 | 11.9 | 2.0 |
| `ea_hyperion` | 62 970 | 3 174 | 0.959 / 0.958 / 0.994 | 9.4 | 3.6 |

The far step takes 20 to 35 s a hull, 1.5 GB. **The GPU** (RX 6950 XT, `forward_plus`, 1920x1080; triangles and draw
calls with the empty scene's 24 000 and 1 taken off; `scripts/far_mesh_probe.sh`, pictures in
`references/screenshots/M10-T89 far mesh/probe2/`):

| Phase | Without far meshes | With |
|---|---|---|
| Omega at 1 km / 3 km | 17 858 tris, 3 draws | the same |
| Omega at 15 km | 17 858 tris, 3 draws | 3 050 tris, 2 draws |
| Nova at 15 km | 24 136, 2 | 6 170, 1 |
| Raider carrier at 1 / 3 / 15 km | 10 440 / 4 032 / 1 292, 1 (the importer's levels) | no far mesh: not needed |
| 16 capitals, 15 to 30 km | 222 814, 23 | 64 840, 13 |
| 16 capitals, 20 to 40 km | 188 418, 28 | 64 840, 16 |

At 50 km a hull is past the far plane and drawn by neither. GPU time is small either way (0.42 against 0.39 ms for
the fleet). Video memory: under 1 MB of far maps a piece.

## M10 lengths (T01)

Stage 1 of M10-T01 (Q4, Q22, Q48): every M10 hull's quoted length with its sources, the reference STL's proportions, the
fit through a jumpgate's mouth and the pipeline. **Approved by the maintainer on 2026-11-20 with the changes of Q49**
(below, "The maintainer's answers"); the rows show the approved values.
**Lengths since 2026-12-23: [chart-lengths.md](chart-lengths.md) wins over the rows below (Q214).**
Per-hull descriptions, renders and the full axis mappings (with signs) follow in stage 2, in `docs/design-references.md`.

**Sources** (as reached on 2026-11-20; the fan wiki is read through its API, the charts as images):

- **TE**: Tim Earls, *Size Comparison Charts* 1.0 to 1.3 (19 and 26 January 1999). Earls was the visual-effects art
  director in seasons 4 and 5; the charts are the nearest thing to production figures. `isnnews.net/warlock/resources/sizecharts/Chart1.jpg` to `Chart4.jpg`.
- **TBP**: The Babylon Project wiki (`babylon5.fandom.com`) infobox or text; most of its lengths cite TE.
- **ITF**: Sierra's cancelled game *Into the Fire* (1999), its docking-bay data as quoted on TBP.
- **OG**: *The Official Guide to Babylon 5* (Sierra CD-ROM), as quoted on TBP.
- **SotG**: Mongoose, *Babylon 5: Ships of the Galaxy* (RPG), as transcribed on `d6holocron.com`; several figures are marked
  "estimated" there. **MD**: Mongoose, *Babylon 5: The Drakh*, same site.
- **B5W**: Agents of Gaming, *Babylon 5 Wars* (miniatures game), as quoted on TBP. Its scale runs about a quarter of TE's
  (Hyperion 245 m against 1 025 m).
- **WPL**: the draft "List of starships in Babylon 5" (`en.wikipedia.org/wiki/User:Jclemens/...`); it quotes TE, Mongoose and
  episode dialogue.
- **FN**: the length written into the STL's file name. **est.**: my estimate, no published figure.

**Columns.** *Axes*: the STL axes that carry length, width and height (up assumed to be file z, the print orientation; the
bow's sign is read in stage 2). *Box*: width x height in metres at the chosen length, from the STL's bounding box. *Gate*:
whether that box passes the mouth, an ellipse 2 400 by 1 510 m (Q22): **yes** (the box's corners inside the ellipse),
**rolled** (only turned 90 degrees about its length), **no**. *Opens*: the first list of hulls that open their own jump
points (Q22; T03 finalises it): **own**, **gate** (uses a gate or another ship's point), **shimmer** (Q44).

### Capital ships

| Id | Task | Hull | Length (m) | Sources | Alternatives | Axes L/W/H | Box W x H (m) | Gate | Opens | Pipeline | Flags |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `ea_omega` | T21 | Omega destroyer | **1 714.3** | TE 1.0, 1.2; TBP | ~1 700 (forums); 989 (an RPG sheet, outlier) | x/y/z | 474 x 545 | yes | own | capital | |
| `ea_hyperion` | T22 | Hyperion heavy cruiser | **1 188** (Q213) | [chart](chart-lengths.md) | 1 025.39 (TE 1.2; TBP, beam 286.5; WPL); 245 (B5W) | y/x/z | 308 x 341 (as built) | yes | own (TBP: jump engine) | capital | 6 Starfuries, no shuttles (Q213) |
| `ea_nova` | T23 | Nova dreadnought | **1 502.1** | TE 1.2 (labelled "EA Gunboat"); TBP; SotG | | y/x/z | 210 x 446 | yes | own | capital | TE names it a gunboat; TBP and SotG give the figure to the Nova |
| `ea_warlock` | T24 | Warlock destroyer | **1 992.4** | TE 1.0, 1.2 | | y/x/z | 575 x 349 | yes | own | capital | |
| `narn_gquan` | T25 | G'Quan heavy cruiser | **1 200** (Q188) | none canon | 450 (B5W); 1 000 (the STL is modelled exactly 1 000 units long); "over 1 km" (unsourced) | x/y/z | 754 x 165 | yes | own (TBP: jump yes) | capital | **No published length.** 6 to 12 Frazi (B5W, Traveller) |
| `narn_jastat` | T290 | Jastat station | **2 000** across the blade tips (Q540) | none canon | | x/y/z | 1 903 x 285 | station | none | capital | Five blades alike round an open ring |
| `centauri_vorchan` | T26 | Vorchan warship | **304** (Q185) | ITF (360 long, 475 beam, 305 draught) | | x/y/z | 392 x 254 | yes | gate (Q22) | capital | ITF's proportions match the STL's within 3 %; the beam is wider than the length (two crossed crescents) |
| `centauri_primus` | T27 | Primus battlecruiser | **1 670** (Q188) | ITF (1 586 x 1 023 x 455); FN | 455 (B5W) | y/x/z | 888 x 284 | yes | own | capital | ITF's beam and draught are 15 % and 60 % bigger than the STL's; the STL is flatter. **Launches none**: no fighter bays (OG; Q49). The mass-driver STL has the same box, so the driver sits inside the envelope |
| `minbari_sharlin` | T28 | Sharlin warcruiser | **1 600** | TBP; WPL (Mongoose, after Brandon Bray: 1 600 long, about 1 900 tall) | | x/y/z | 557 x 1 952 | rolled | own | capital | Taller than long: the STL's height-to-length (1.22) matches the 1 900/1 600 quote. Passes the mouth only on its side; it opens its own points anyway |
| `drazi_sunhawk` | T29 | Sunhawk | **350** (Q188) | ITF and SotG (197 x 135 x 49) | 350 (FN; WPL, mass 280 kt) | x/y/z | 252 x 80 | yes | gate (no Drazi jump engine; SotG lists no hyperdrive) | capital | ITF's proportions match the STL (1 : 0.69 : 0.25 against 1 : 0.72 : 0.23). |
| `drazi_stormfalcon` | T30 | Stormfalcon | **820** | SotG (est.); FN | | x/y/z | 706 x 200 | yes | own (SotG hyperdrive) | capital | SotG complement: 12 Star Snakes, 1 Sky Serpent, 2 shuttles |
| `brakiri_avioki` | T31 | Avioki cruiser | **1 000** (Q67) | SotG; TBP ("over a kilometre") | | x/y/z | 694 x 1 306 | yes | own (SotG, TBP) | capital | Taller (the fins) than long. **Launches none**: SotG lists 2 assault shuttles (Q49) |
| `vree_xill` | T32 | Xill | **500** (Q67) | SotG (est.) | 500 (a hidden, unsourced TBP note) | x (diameter)/y/z | 500 x 139 | yes | gate (Q22) | capital | OG: jump engine, 15 antimatter cannons, 1 500 troops |
| `isa_whitestar` | T33 | White Star | **268** (Q188) | TE 1.0, 1.3; TBP; WPL | | x/y/z | 129 x 46 | yes | own (its signature) | capital | Opening its own points is canon and iconic; an exception to Q22's "small ships use gates" |
| `isa_victory` | T34 | Victory destroyer | **2 990** (Q67) | Q49 | 2 990.31 (TE 1.0, as *Excalibur*; TBP; SotG): too big for a gate | x/y/z | 1 324 x 1 107 | yes | own (a destroyer) | capital | |
| `shadow_battlecrab` | T35 | Shadow battlecrab | **1 000** (the span), 1 500, 2 000 (Q215) | SotG | 1 000 (merzo.net chart); 1 to 2 km (h2g2); TBP: "variable" | span x / run y / z | run 426, height 205 | yes | shimmer (Q44) | capital + organic (T06) | The span is the STL's largest extent (148 units); the body's run is 63. Fighters: 6 (B5W) to 36 (SotG, Traveller) |
| `vorlon_destroyer` | T36 | Vorlon transport (Q215) | **100** | FN; TBP (the Vorlon transport, the same shape) | 925 (SotG "Vorlon Destroyer") | y/x/z (round) | 64.6 x 64.6 (petals open), 21 x 21 closed | yes | own | capital + organic | [Its page](ships/vorlon_destroyer.md) |
| `drakh_carrier` | T37 | Drakh carrier | **7 000** (Q67; own jump points) | TE 1.0 (the Drakh cruiser, "essentially identical" in shape, TBP) | 14 000 (MD); "much larger than a cruiser" (TBP) | y/x/z | 1 021 x 504 | yes | **own**, never a gate (too big) | capital | MD complement: 10 heavy or 40 light raiders, 40 shuttles |
| `drazi_warbird` | T59 | Warbird | **350** (Q188) | the Sunhawk's length: the same hull | none | x/y/z | 252 x 79 | yes | gate (Q22) | capital | Called Firehawk until Q259. **Launches none** (Q49), the Sunhawk's guns (Q262). [Its page](ships/drazi_warbird.md) |
| `vorlon_heavy_cruiser` | T60 | Vorlon heavy cruiser (Q49) | **1 528** | FN; ITF gave the heavy cruiser 1 330 | "over 1 300" (a B5 game, per WPL and TBP, for a "Star Dreadnought") | y/x/z | 461 x 302 | yes (ellipse 0.08) | own | capital + organic | [Its page](ships/vorlon_heavy_cruiser.md) |
| `varn_exile` | T293 | Exile warship | **950** (Q550) | none | 1 420 (weighed) | y/x/z | 928 x 813 | yes | own (Q550) | capital | **No published length.** Nothing in the show measures it. Launches none. [Its page](ships/varn_exile.md) |

### Fighters

| Id | Task | Craft | Length (m) | Sources | Alternatives | Axes L/W/H | Box W x H (m) | Flags |
|---|---|---|---|---|---|---|---|---|
| `narn_frazi` | T38 | Frazi | **22** (Q188) | | 16.8 (TE 1.1; TBP) | y/x/z | 11.0 x 4.6 | |
| `centauri_sentri` | T38 | Sentri | **15.45** (Q214) | [the chart](chart-lengths.md) | 22.25 (TE 1.1; TBP) | x/y/z | 25.0 x 6.6 | Span wider than length |
| `minbari_nial` | T39, T114 | Nial | **16** (Q214) | [the chart](chart-lengths.md) | 22.23 (TE 1.1, "Minbari Fighter"; TBP) | turned 22 degrees on its print plate | 7.4 x 6.9 | |
| `drazi_sky_serpent` | T39 | Sky Serpent | **19.12** | TE 1.1 ("Drazi Fighter"); TBP; FN (19 m) | 15.3 (ITF); 30 (SotG, a two-seat variant) | y/x/z | 13.1 x 4.7 | |
| `brakiri_falkosi` | T40 | Falkosi | **15** | SotG (est.) | | y/x/z | 12.1 x 8.7 | |
| `drakh_raider` | T40 | Drakh raider | **200** (Q188) | MD ("light raider", est.) | 76.2 (MD "heavy raider") | y/x/z | 102 x 97 | |
| `shadow_fighter` | T41 | Shadow fighter | **40** (Q188) | ITF (via TBP); SotG | | x/y/z | 10.9 x 6.3 | |
| `shadow_scout` | T41 | Shadow scout | **200** (Q188) | FN | 350 (SotG) | x/y/z | 168 x 120 | A small capital ship: **capital framework with the battlecrab's organic parts** (Q49). Shimmers (Q44) |
| `vorlon_fighter` | T42 | Vorlon light fighter | **36** (Q188) | TE 1.1; TBP | 25.5 (a B5 game, per WPL; SotG) | y/x/z | 15.9 x 15.9 (petals open) | TBP: Vorlon fighters seem to jump on their own (for T04) |
| `ea_thunderbolt` | T50 | Thunderbolt | **16.24** | TE 1.1 | 15.3 (TBP, SotG) | turned 42 degrees about file z, then 168 x 228 x 89 units | 22.0 x 8.6 (if the shorter in-plane extent is the length) | **The STL is not axis-aligned**: `refview --turn z=42` squares it up |

All fighters: the fighter pipeline (the Starfury's); none opens a jump point (Q22).

### Big civilians and small craft

| Id | Task | Hull | Length (m) | Sources | Alternatives | Axes L/W/H | Box W x H (m) | Gate | Opens | Pipeline | Flags |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `ea_panama` | T51 | Panama transport | **121.6** (Q66: 20 m tall; T71) | none | | y/x/z | 30 x 20 | yes | gate | **civilian** (Q49) | "Panama" is not on TBP; the show images match TBP's "White Star" type commercial transport (no length, no jump engine). Two of the maintainer's stills seem to show it inside a docking bay: at 180 m its section just fits B5's main bay core (45.5 x 30 m); at 20 m tall (T71) it clears the bay's mouth by 6 m |
| `ea_explorer` | T52 | Explorer | **6 103** | SotG; WPL (citation needed); TBP ("over six kilometres") | | x/y/z | 846 x 2 526 (975 without the vanes) | no (the vanes) | own (builds gates) | capital | The model's "mast" is the show's two pairs of tall vanes |
| `ea_asimov` | T53 | Asimov liner | **600** | TBP (unsourced) | | y/x/z (sphere) | 347 x 347 | yes | gate (TBP: no jump engine) | capital | **One generator with T56** (Q49): the liner variant |
| `ea_construction_tender` | T55, T69 | Construction tender | **8** (Q65; T55 built it at 50, est.) | none | | y/x/z | 11.2 x 3.8 (truss span) | yes | gate | **civilian** (Q49) | No class of this name found; the still is a work pod by a construction frame. A tug with claws and a truss |
| `ea_mining_transport` | T56 | Mining transport | **632** closed, 716 open (Q50; the Asimov's sphere and scale) | none | | y/x/z | 330 x 330 | yes | gate | capital | **T53's generator, the mining variant** (Q49): the Asimov's sphere with cargo doors (closed 182, open 206 units long), doors moving (Q43); the show still in its folder (an orange-engined freighter) is a different ship |
| `ea_shuttle` | T57, T69 | EA shuttle | **38** (Q65; T57 built it at 18.64) | TE 1.1; TBP | 18 to 25 by variant (SotG) | y/x/z | 18.8 x 10.7 | | | civilian | |
| `ea_atmo_shuttle` | T57, T69 | EA atmospheric shuttle | **29** (Q65; T57 built it at 25.59) | TE 1.1; TBP ("Kestrel" class) | | y/x/z | 51.6 x 9.6 | | | civilian | Wingspan 1.8 times the length (TE's drawing: about 1.45) |
| `centauri_shuttle` | T58 | Centauri shuttle | **36** | SotG | | x/y/z | 52 x 13.5 | | | civilian | |
| `minbari_flyer` | T58 | Minbari Flyer | **40** (Q67; T01 had 29.19) | TE 1.1; TBP | | x/y/z | 18.5 x 8.2 | | gate (TBP: jump yes; Q22: small craft never) | civilian | |

The Falkosi and the Sentri have no carrier in M10 (Q49): the sources give the Avioki and the Primus no fighters.

Cross-check on a hull already built: SotG gives the raider strike carrier "118 m (estimated)", 5 % over the 112 m chosen
in T19 (Q26).

### The maintainer's answers (Q49, 2026-11-20)

All lengths approved, with these changes (already in the rows above): the Sunhawk and the Warbird 197 m (the files'
350 m are wrong; 350 again since Q188); the Drakh carrier 3 316 m, using gates (replaced: Q67); the Victory 2 012 m, still opening its own points; the Vorlon
remap (T36 the 131 m destroyer with its petals, T60 the 1 528 m heavy cruiser, no separate dreadnought); the
battlecrab's length is its leg span. Launches follow the sources: the Hyperion 6 Starfuries, the Avioki,
the Warbird and the Primus none. Pipelines as proposed (the Panama and the construction tender civilian, the Shadow scout
on the capital framework, T53 and T56 one generator). The jump-point list below is T03's starting point.

**Jump points, first list** (for T03): own for the Omega, Hyperion, Warlock, G'Quan, Primus, Sharlin, Stormfalcon,
Avioki, White Star (canon, though small), Victory, the Vorlons and the Explorer; gates for the Nova, Vorchan, Sunhawk,
Warbird, Xill and every civilian; the Shadows shimmer (Q44). The Drakh carrier (Q67) and the Explorer
(its mast) cannot pass a gate; the Sharlin passes only rolled.

**Vorlon show folders** (gitignored, named before Q49, not renamed): `references/show/m10/vorlon_heavy_cruiser/` shows
the T36 destroyer's hull (the transport shape: 03, 04 with its petals open, Pasted image (2) and (3)), except
`Pasted image.png`, a close view of the T60 hull's body; `references/show/m10/vorlon_dreadnought/` shows the T60 heavy
cruiser (the long forward claws).

### Axis mappings and measurements (T01 stage 2)

The `refview` and `compare` mapping per hull (`--right --up --aft`), read off the renders in `reports/refs/<id>/`; the
bow is the end the shape and the show agree on (`docs/design-references.md`, "M10 hulls", says why for each). `--length`
is the approved length unless noted.

| Id | File | Mapping | Note |
|---|---|---|---|
| `ea_omega` | `EA Omega Destroyer.stl` | `+y +z +x` | the drum is turned about 40 degrees in the file |
| `ea_hyperion` | `EA Hyperion Class Heavy Cruiser.stl` | `+x +z -y` | |
| `ea_nova` | `EA Nova class destroyer.STL` | `-x +z +y` | no guns: the pairs are our own models |
| `ea_warlock` | `EA-Warlock_destroyer_1992m.stl` | `+x +z -y` | |
| `narn_gquan` | `Narn_Gquan_battlecruiser.stl` | `-x +z +y` | |
| `narn_jastat` | `Narn_Jastat_station.stl` | `-y +z -x` | its axis is in the middle of the hub, not of the box; 1 unit is 2.195 m |
| `centauri_vorchan` | `Centauri Vorchan Cruiser 304m.stl` | `+y +z +x` | |
| `centauri_primus` | `Centauri_Primus_1586m.stl` | `-x +z +y` | bow at the twin barrels |
| `centauri_primus` (mass driver) | `Centauri_Primus_w_mass_driver.stl` | `+y +z +x` | the driver: ventral, 16 to 46 %, 253 m across its mounts, to y -115 |
| `minbari_sharlin` | `Minbari_Sharlin_cruiser_1600m.stl` | `+y +z +x` | |
| `drazi_sunhawk`, `drazi_warbird` | `Drazi_Sunhawk_crusier_350m.stl`, `Drazi_Firehawk_350m.stl` | `+y +z +x` | one hull; a windowed cowl covers the Warbird's bulb |
| `drazi_stormfalcon` | `Drazi_Stormfalcon_cruiser_820m.stl` | `+y +z +x` | |
| `brakiri_avioki` | `Brakiri_Avioki_cruiser.stl` | `+y +z +x` | |
| `vree_xill` | `Vree_Xill_cruiser_500m.stl` | `-x +z +y` | saucer; bow on its symmetry line |
| `isa_whitestar` | `ISA Whitestar 266m.stl` | `+y +z +x` | bow at the single point |
| `isa_victory` | `ISA Destroyer  2990m.stl` | `+y +z +x` | |
| `shadow_battlecrab` | `Shadow_Battlecrab_3_sizes.stl` | `+x +z -y` | `--length 427.1` (the body's run) gives the 1 000 m span |
| `vorlon_destroyer` | `Vorlon_Destroyer (missing pedals) - 131m.stl` | `+x +z -y` | 100 m since Q215; petals below |
| `vorlon_heavy_cruiser` | `Vorlon Dreadnought - 1528m.stl` | `-x +z +y` | bow at the claws |
| `varn_exile` | `Varn_exile_RuHarus_Full.STL` | `-x +z +y` | bow at the gun rods |
| `drakh_carrier` | `Drakh carrier 7km.STL` | `-x +z +y` | bow at the horns |
| `narn_frazi` | `Narn_Fighter.stl` | `-x +z +y` | bow at the gun barrels |
| `centauri_sentri` | `Centari_Sentri_Fighter.stl` | `+y +z +x` | |
| `minbari_nial` | `Minbari_Nial_support2.stl` | stands on its tail, 22 degrees off upright (`parts/minbari_nial_source.py`, `FRAME`) | bow at the petalled bulb (Q113) |
| `drazi_sky_serpent` | `Drazi_Sky_serpant_fighter_19m.stl` (19.12 m, Q106) | `-x +z +y` | bow at the pointed cone (Q112; T39 had `+x +z -y`, bulb first) |
| `brakiri_falkosi` | `Brakiri_Falkosi_fighter.STL` | `-x +z +y` | |
| `drakh_raider` | `Drakh_Fighter_215m.stl` | `-x +z +y` | |
| `shadow_fighter` | `Shadow_Fighter.stl` | `+x +z -y` | |
| `shadow_scout` | `Shadow_Scout_fighter_356m.stl` | `+y +z +x` | |
| `vorlon_fighter` | `Vorlon_Light_Fighter (pedals open).stl` | `-x +z +y` | |
| `ea_thunderbolt` | `EA_Thunderbolt_fighter.stl` | turn +42 degrees about file z, then `-x +z +y` | `--turn z=42` |
| `ea_panama`, `ea_explorer`, `ea_construction_tender`, `ea_shuttle`, `ea_atmo_shuttle` | (their files) | `-x +z +y` | the Explorer's bow is the end with the dome and the launch bay (Q50) |
| `ea_asimov`, `ea_mining_transport` | `EA Asimov liner 600m.stl`, `EA_Mining_Transport_600m.stl`, `..._doors_open.stl` | `-x +z +y` | one scale (3.47 m a unit): the liner 600 m, the mining transport 632 m closed and 716 m open (`--length 632.4` and `716.3`) |
| `ea_earthforce_one` | `EA_Earth_force_one.stl` | `-x +z +y` | stretched along the ship to the show's proportions (her page) |
| `centauri_shuttle`, `minbari_flyer` | (their files) | `+y +z +x` | |

**Vorlon transport's petals (Q10; at 131 m).** Both petal STLs are single petals at the body's scale (0.18 m a unit), laid out as
print pieces (not in place). Closed: 56 m long, a curled shell of 17.8 m chord and 6.9 m depth (radius about 9.2 m against
the head's 9.8 m), so it wraps the head from the bow to about 43 %, its hinge stub aft. Open: 32 m wide and 46 m long,
standing about 50 degrees out from the axis, tip forward; four make a flower about 90 m across. The petal changes shape
between the states (curled to flat), so the generator morphs it as well as turning it. Four petals per the show; three
would close edge to edge.

**Mining transport doors (Q43).** The two STLs are one mesh moved: the sphere parts across its middle and the halves
slide apart 24.2 units (84 m at the liner's scale), the hold crossed by posts. One rigid moving part, two states.

**Launches settled (Q50).** The White Star launches 2 Nials; the Victory Starfuries, Thunderbolts and Kestrel shuttles.

## Weapons and loadouts (T03)

M10-T03 (weapons and balance concept), settled by the maintainer on 2026-11-21 (Q53). The data is
`data/capitals/loadouts.json`: every weapon's kind and numbers, and every hull's class, hull points, weapon counts,
interceptors, launches, in-battle mines and jump mode (`tools/procgen/tests/test_capital_loadouts.py` keeps it whole).
A hull task builds its manifest's `hardpoints.weapons[]` (`{name, position, up, forward, arc, weapon, section}`) to
these counts and adds its own check of the manifest against them. T12 to T15 turn each weapon into a `WeaponSpec` in
`assets/weapons/<id>.tres`. Damage and hull points are tuned until the balance fights below pass: the fights are the contract. Where this section and `docs/design-references.md`'s source counts differ (for
example Omega launches), this section wins.

### The scale (Q53)

- **No armour anywhere.** Every hit takes its full damage. Fighter numbers are unchanged from M5 (Starfury 300 hull,
  10 dmg every 0.25 s; raider 60, 6 every 0.4 s).
- **Anchor: an unescorted Omega (interceptors and guns working, no fighters launched) lasts 10 to 15 minutes against 12
  Starfuries, and the squadron loses about half.**
  - A Starfury's capacitor (100, 14 a shot, +25/s) caps it at 1.79 shots/s, about 17.9 dps sustained. **Q76 (M10-T14
    follow-up):** the Starfury fires both cannons together (linked, a pair every 0.25 s) from a capacitor of 200, 14 a bolt,
    +50/s: 3.57 bolts/s, about 35.7 dps sustained, twice M5's. A bolt still does 10.
  - Twelve Starfuries give about 215 dps nominal. That falls to about 36 dps on the hull after 50 % time on target,
    90 % hits, 75 % of the squadron alive on average, and half the bolts taken by the 8 interceptor batteries.
  - So the **Omega has 30 000 hull points** (about 14 minutes).
  - Hundreds of thousands of points cannot fit the anchor. Even if every bolt hit, nothing was intercepted and no
    Starfury died, 12 Starfuries deal at most about 161 000 in 12.5 minutes.
- **Capital weapons** are set so equal capitals take 4 to 8 minutes.
- **The ladder** is the scores below.
- **Tuning dials,** in this order: interceptor reach and rate, the anti-fighter guns' spread and traverse, hull
  points per hull, anti-capital damage per faction.

### Kinds and base numbers

| Kind | Damage | Cycle | Speed m/s | Range m | Spread, traverse | Role |
|---|---|---|---|---|---|---|
| `bolt_light` | 3 | 1.2 s | 1 500 | 3 000 | 0.3 deg, 20/16 deg/s (Q76) | anti-fighter; ranks fighters first (§20.3) |
| `bolt_medium` | 6 (EA pulse cannons: 3 x 4 a burst, cycle 3 s) | 1.0 s | 1 800 | 4 000 | EA: 1.5 deg, 10/8 deg/s (Q76) | dual role, nearer first |
| `bolt_heavy` | 3 x 20 | burst 0.35 s, cycle 5 s | 2 000 | 6 000 | 0.1 deg, 8/6 deg/s | anti-capital; ranks capitals first |
| `bolt_fixed` | 100 | 6 s | 2 500 | 7 000 | gimbal +/-8 deg at 2 deg/s | bow gun the ship points |
| `beam_pulsed` | 100 | 8 s | instant | 8 000 | 4 deg/s | one tick, first hull on the line |
| `beam_sustained` | 40 dps while on | 3 s on, 12 s cycle | instant | 7 000 | 3 deg/s sweep | each tick to the first hull under the line |
| `missile` | 40 + blast | reload 12 s | 350 | 6 000 lock | PN gain 4, 0.6 rad/s, 20 s | M4's guidance; toughness 1 |
| `torpedo` | 150 + blast | reload 20 s | 50-250 | 10 000 | 0.4-0.15 rad/s, 43 s | capitals; toughness 3 |
| `interceptor` | 0 | 4 pulses/s (4 barrels, each once a second); the Nova's pods and the Drazi 2/s (Q81) | 2 000 | 1 500 reach | 0.22 deg, 360 deg/s | the grid battery's model, shared (M10-T13, architecture §22.8) |

**Traits:** `kinetic` (an interceptor needs 2 pulses to stop it); `push` was dropped with the push beams (Q56). **Toughness**
is how many interceptor pulses stop a shot: 1 for fighter and medium bolts and for missiles; 2 for heavy, fixed and
kinetic bolts; 3 for torpedoes. Interceptors never stop beams, blasts or rams. **As built:** every
capital bolt, missile and torpedo carries its weapon's toughness (`Bolts.hits_left`); fighter bolts take 1; the grid takes it too.
A battery guards its own hull and the capitals and stations its ship perceives as friendly, never fighters; it takes missiles and
torpedoes first, then its own hull's shots before a friend's, the soonest first, and leaves friendly fire and a still-disguised
shooter's shots alone (Q81).

### Faction weapons (show names)

The numbers are in `loadouts.json`: `weapons`, a hull's `tubes` (its `_doc`).

| Faction | Ids (kind): show name |
|---|---|
| EA | `ea_sweep_beam` (beam_sustained): the Omega's particle beams (TBP: laser batteries), 100 dps while on, sweeping, drawn red (Q76). `ea_particle_cannon` (beam_pulsed): phased particle cannon, the Hyperion's, drawn red (Q76; the bolts stay orange); `_heavy` 260 dmg, bow +/-10 deg (the Warlock's particle beam cannons). `ea_particle_array` (2 x 50; on no hull): twin particle beam arrays. `ea_plasma_heavy` (bolt_heavy, 3 x 20 / 5 s): heavy plasma pulse cannon. `ea_plasma_medium` (bolt_medium, 9 / 1 s): medium plasma or twin plasma cannon. `ea_pulse_cannon_fixed` (bolt_fixed, 2 barrels x 3-shot bursts of 5 / 3 s, no traverse): the Nova's fixed pulse cannon pods (Q71). `ea_pulse_cannon_swivel` (bolt_medium, 2 x 3 x 3.75 / 3 s): its four swivel pairs and two hangar pairs (Q76: 75 % of a fixed pod), their mounts the fixed pods' 2 000 points. `ea_pulse_medium` (bolt_medium, 3 x 4 / 3 s): the Omega's pulse cannon; its beams do the damage. `ea_pulse_advanced` (3 x 33 / 3 s): the Warlock's (Q76). `ea_pulse_explorer` (3 x 6 / 3 s, its old 6 dps): the Explorer's (Q54's cut kept). `ea_pulse_light` (bolt_light): pulse discharge cannon. `ea_railgun` (bolt_medium 10, 1.5 s, 4 000 m/s, kinetic). `ea_missile`, `ea_torpedo` (tubes and silos), `ea_interceptor` (4 barrels, 0.25 s), `ea_interceptor_pod` (2 barrels, 0.5 s: the Nova's swivelling pods, Q71, Q81), `ea_mine` (scenario only) |
| Narn | `narn_heavy_laser` (beam_sustained 135 dps, 4 s on, 12 s, fore arc), `narn_twin_particle` (bolt_medium 2 x 8 / .5 s), `narn_light_pulse`, `narn_energy_mine`, `narn_mine` |
| Centauri | `centauri_plasma_accelerator` (bolt_fixed, 2 x 4 x 100 / 6 s), `centauri_battle_laser` (unused; beam_sustained 67 dps, 3 s on, 10 s), `centauri_ion_cannon` (Primus; bolt_medium 2 x 8.8 / 0.9 s; toughness 10; not kinetic), `centauri_light_particle` (bolt_light 2 x 3 / 1.1 s; toughness 3), `centauri_missile`, `centauri_mine` |
| Minbari | `minbari_neutron_cannon` (beam_pulsed 150, 9 km), `minbari_fusion_cannon` (beam_pulsed 8 / 1.4 s, 3 km, 40 deg/s, against fighters) |
| Drazi | `drazi_particle_beam` (beam_pulsed 80, nose +/-15 deg), `drazi_plasma_medium` (5 / 1 s), `drazi_heavy_particle` (2 x 17.5 / 4 s), `drazi_solar_cannon` (beam_sustained 150 dps, 3 s on, 25 s, bow +/-5 deg), `drazi_missile` (20), `drazi_interceptor` (half rate), `drazi_mine` |
| Brakiri | Pulse lasers and interceptor lasers only (Q56, no push beams): `brakiri_pulse_laser_heavy` (bolt_heavy 3 x 37.5 / 5 s, fore 90 deg), `brakiri_pulse_laser` (bolt_medium 6 / 0.6 s), `brakiri_interceptor`, `brakiri_mine` |
| Vree | `vree_antimatter` (bolt_medium 3 / 0.2 s, 5.5 km, straight down; 15 muzzles of one weapon, `one_weapon`) |
| ISA | `isa_neutron_laser` (the White Star's; beam_pulsed 361 / 6 s, bow), `isa_neutron_cannon` (8 / 0.5 s, ahead), `isa_fusion_cannon` (2 x 8 / 0.5 s, in turn), `isa_fusion_beam` (Victory; 250 dps, 5 s on, 24 s), `isa_turret_beam` (8 / 1.4 s, 3 km), `isa_main_gun` (100 000), `isa_interceptor` (twin) |
| Drakh | `drakh_beam` (beam_sustained 150), `drakh_pod_beam` (19.5), `drakh_light` |
| Exiles | `exile_plasma` (bolt_heavy 250 / 5 s, 1 200 m/s, 6 km, toughness 12, bow, crossing at a point), `exile_light_gun` (bolt_light 30 / 0.25 s, 2 500 m/s, 4 km, hoods +/-60 deg) |
| Shadows | `shadow_scout_bolt` (light, 8.8 / 0.1 s, 4 km) |
| Ancients (placeholders) | `ancient_slicer` (875 dps, 4 s on, 10 s), `ancient_lance` (2 500 / 8 s, 12 km), `ancient_lance_small` (1 250) |

### Hull loadouts

Arcs: **T** a turret (200 deg cone round its up), **F** a fore 90 deg cone, **X** fixed to the bow (gimbal only), **B**
a broadside, **A** aft, **V** the belly hemisphere. The last column is `damage_scale`: every anti-capital weapon
of the hull does that many times its own damage.

| Hull | Class | Hull pts | Weapons | Intercep. | Launches | Mines | Scale |
|---|---|---|---|---|---|---|---|
| Omega T21 | capital | 30 000 | 4 plasma_heavy T; 6 sweep_beam (2 F, 4 A hemispheres); 14 pulse_medium T; 2 missile | 6 | 32 Starfuries | scenario only | 1 |
| Hyperion T22 | capital | 17 000 | 2 plasma_heavy X (hinged); 2 plasma_medium T; 2 particle_cannon X; 4 pulse_light T; 4 torpedo, vertical tubes (Q216) | 2 | 6 Starfuries | | 0.71 |
| Nova T23 | dreadnought | 37 000 | 4 pulse_cannon_fixed F (Q71, no beams), 10 pulse_cannon_swivel (4 fore, 4 aft, 2 hangar) | 4 pods | 24 Starfuries | | 1 |
| Warlock T24 | dreadnought | 53 000 | 2 particle_cannon_heavy X; 12 torpedo; 6 railgun T; 6 plasma_medium T; 12 particle_cannon_light T | 12 | 12 Starfuries, 2 shuttles | | 2.6 |
| G'Quan T25 | capital | 33 000 | 2 heavy_laser, 2 twin_particle X; 2 energy_mine A | | 24 Frazi (Q225) | energy | 0.71 |
| Vorchan, II T26 | cruiser | 9 000; 15 400 | 2 plasma_accelerator X (bursts of 4); 6 light_particle F; the II's damage 1.8 x | | | | 0.55; 0.55 |
| Primus T27 | capital | 44 000 | 4 ion_cannon T; 4 light_particle T | | | | 1 |
| Sharlin T28 | capital | 90 000 | 6 neutron_cannon, 4 ahead and 2 astern; 13 fusion_cannon | | 15 Nial | | 2.1 |
| Sunhawk T29 | cruiser | 5 000 | 1 particle_beam X; 4 plasma_medium X; 12 missile of 6.7 (Q237) | | | | 1 |
| Warbird T59 | cruiser | 8 000 | as the Sunhawk's | | | | 1.5 |
| Stormfalcon T30 | capital | 20 000 | 1 solar_cannon X; 4 heavy_particle X; 4 plasma_medium X (Q238) | 1 | 13 Sky Serpents | | 2 |
| Avioki T31 | capital | 19 000 | 4 pulse_laser_heavy X; 4 pulse_laser F (Q187) | | | | 1 |
| Xill T32 | cruiser | 21 500 | 15 antimatter F (down) | | | | 1 |
| White Star T33 | cruiser | 19 500 | 1 neutron_laser, 2 neutron_cannon, 2 fusion_cannon X | | 2 Nial | | 1.75 |
| Victory T34 | dreadnought | 75 000 | 1 main_gun, 8 fusion_beam (4 astern) X; 15 turret_beam T | 15 twin | 12 Starfuries, 2 Kestrel | | 1.56 |
| Battlecrab T35 | capital | 52 000; 61 000; 79 000 | 2 slicers, 175 deg | | 6/12/18 fighters | | 0.66; 0.75; 0.8 |
| Shadow scout T41 | cruiser | 20 000 * | 1 scout_bolt | | | | 1.93 |
| Vorlon transport T36 | cruiser | 30 000 | 1 lance_small | | | | 1.73 |
| Vorlon heavy cruiser T60 | capital | 120 000 * | 1 lance (claws) | | 6 Vorlon fighters | | 1.8 |
| Drakh raider T40 | cruiser | 12 000 | 1 beam X | | | | 1.6 |
| Drakh carrier T37 | dreadnought | 24 000 | 7 beams, 1 F | | 40 Drakh raiders | | 0.6 |
| Explorer T52 | dreadnought | 60 000 | none (Q236) | | 24 Starfuries | | 0.38 |
| Exile warship T293 | capital | 80 000 | 4 exile_plasma X, crossing at a point; 8 exile_light_gun F | | | | 1 |
| Asimov T53, mining transport T56 | capital | 9 000 | unarmed | | | | |
| Strike carrier T19, test cruiser T07 | cruiser | 11 000, 20 000 | unarmed (as built) | | 6 Delta-Vs / none | | |

\* T04 placeholders. Unarmed civilians (Q53): the Panama 185 (T71: by volume at 20 m tall), the construction tender 50 (T69: 8 m long), the Centauri shuttle 250 hull points;
the EA shuttles as built. The Minbari Flyer (300 hull points) is not unarmed (Q91): two forward-facing plasma guns near its
central pod, about a Starfury's gun power, and it turns slower than a Starfury; its loadout comes with T58's stage 2.

**Fighters** (flight numbers are the hull tasks'):

| Fighter | Hull | Gun (damage / interval) |
|---|---|---|
| Thunderbolt T50 | 330 | nine together, 4 each / 0.6; six missiles |
| Frazi T38 | 420 | 10 / 0.3 |
| Sentri T38 | 430 | 8 / 0.25 |
| Nial T39 | 380 | 14 / 0.3 |
| Sky Serpent T39 | 300 | 11 / 0.3 |
| Falkosi T40 | 200 | 10 / 0.2 |
| Shadow fighter T41 | 400 | ball, 120 / 1.5 s |
| Vorlon fighter T42 | 600 | lance 150 / 3 s |

### Scores

The maintainer's scores say how much one ship is worth in a fight (* an estimate).
A score counts the ship without its fighters; a Starfury against a capital ship is 8.

| Ship | Score | Ship | Score |
|---|---|---|---|
| Vorlon heavy cruiser | 500 | Hyperion, Drakh carrier | 60 |
| Battlecrab: large, medium, small | 450, 350, 275 | Sunhawk | 40 |
| Exile warship (measured, not approved) | 300 | Centauri blockade platform (one) | 16 |
| Vorlon transport | 280 | Explorer | 35 * |
| Victory | 270 | Raider strike carrier | 15 |
| Sharlin | 220 | Vorlon fighter (a Starfury is 1) | 3.2 |
| Warlock | 175 | Nial, Shadow fighter | 1.6 |
| Vorchan II | 105 | Thunderbolt, Sentri | 1.2, 1.1 |
| Omega | 100 | Minbari Flyer | 1.1 |
| Babylon 5 | 98 * | Sky Serpent | 0.9 |
| G'Quan | 95 | Frazi, Falkosi, Delta-V | 0.8, 0.8, 0.6 |
| Primus | 90 | Saturn 8, Saturn 4 transports | 0.9, 0.4 |
| White Star, Stormfalcon, Shadow scout, Drakh raider | 85 | Saturn 3 freighter, Saturn 4 and 8 tankers | 0.3, 0.4, 0.3 |
| Nova | 80 | Narn transport, Bokmai | 0.4 *, 0.3 |
| Avioki | 70 | Skylark, Brezebel | 0.3 * |
| Vorchan, Xill, Warbird | 65 | unarmed ships | 0 |

**From scores to a bar.** Add up each side's scores. At 1.5 times the other's or more a side wins 4 or 5 of 5 fights, from 1.15 times
3 or more, else 1 to 4. Among fighters, over 10 fights: 9 or more, 5 to 9, and 3 to 7.

**Babylon 5 alone:** row S below.

### Sections, mounts and blasts

**Section shares** (a template; a hull task may move up to 0.05 between rows):

| Section | Warship | Carrier | Civilian |
|---|---|---|---|
| reactor | 0.14 | 0.14 | 0.12 |
| magazine | 0.10 (0 with no missiles, torpedoes or mines) | 0.08 | 0 |
| fuel | 0.08 (reaction drives only) | 0.08 | 0.12 |
| bridge | 0.05 | 0.05 | 0.06 |
| hangar | 0.06 a bay | 0.20 in total | 0 |
| engine | 0.15 in total | 0.15 | 0.15 |
| structure | the rest | the rest | the rest |
| habitat | as built | as built | as built |

**Mount hit points** (no armour): light 300, medium 800, heavy or fixed 2 000, beam emitter 2 500, launcher or silo
1 200, interceptor battery 400.

**Blasts** (D12.6, Q617). A blast hurts to `R`, 1.2 of its drawn fireball `F` (mines, missiles 1); `F` is at most 1 050 m, the station's.
`f(d) = (1 - x^2)^2`, `x` from 0 at the dying hull's skin to 1 at `R`, `d` to the nearest hit volume. The damage `D0 x f(d)` goes to
the nearest section. The push is `dv = I0 x f(d) x A / m`, where `A` is the mean face area of the target's box, capped at
50 m/s. A blast's energy, read by the flashes, is `5e6 J x D0`.

| Source | D0 | F m | I0 N s/m^2 |
|---|---|---|---|
| raider death | 40 | 25 | 1 500 |
| Starfury-class death (heavy fighters x1.3) | 60 | 25 | 2 000 |
| shuttle or small craft | 100 | half its longest side | 2 500 |
| Saturn-class civilian | 400 | as above | 3 000 |
| missile / torpedo (on top of the impact) | 20 / 100 | 20 / 60 | 500 / 1 500 |
| proximity mine / Narn energy mine | 300 / 250 | 120 / 300 | 2 000 / 4 000 |
| cruiser: magazine / fuel / reactor | 900 / 600 / 1 800 | 58 / 72 / as above | 6 000 |
| capital: magazine / fuel / reactor | 1 800 / 1 200 / 4 500 | 86 / 115 / as above | 1e4 |
| dreadnought: magazine / fuel / reactor | 2 400 / 1 800 / 7 500 | 115 / 144 / as above | 1.2e4 |
| ancients | 9 000 (T04) | as above | |

A Starfury's death takes 11 % from a wingman 20 m away. An Omega's reactor kills fighters to 900 m, and takes 9 % of an Omega at 500 m.

### Mines (Q20, Q53)

| Kind | Laid by | Behaviour | Trigger | On radar |
|---|---|---|---|---|
| `mine_prox` | scenario and mission minefields, every faction but the ancients (the Omega's too) | static row (§17.16), M7-T64's touch, shot and chain rules | 60 m from the hull's surface, hostile only | hostile within 1 000 m; own and friendly always |
| `mine_energy` | G'Quan, 2 racks in its tails, 1 a 20 s each, at most 6 in play, before a warship that chases it or crosses its wake within 4 km | dropped at 20 m/s, lies there, live after 5 s and once the ship is 450 m off, goes off by itself 120 s later | 100 m | hostile within 1 000 m |

Numbers: `data/capitals/mines.json`. One a ship laid is live once its hull has been 1.5 blast radii away.

### Jump points (Q22, Q49)

- **Own point:** Omega, Hyperion, Warlock, Vorchan II, G'Quan, Primus, Sharlin, Stormfalcon, Avioki, White Star, Victory, both
  Vorlons, the Explorer, the Drakh carrier (no gates, Q67).
- **Gate or another ship's point:** Nova (Q171), Vorchan, Sunhawk, Warbird, Xill and every civilian.
- **Shimmer:** the battlecrab and the Shadow scout.
- **Never:** fighters.

Recharge by `capitals.json` category:
- cruiser 60 s: the White Star, the Vorchan II, the Vorlon transport;
- destroyer 90 s: the Omega, Hyperion, G'Quan, Primus, Sharlin, Stormfalcon, Avioki, the Vorlon heavy cruiser;
- carrier 120 s: the Warlock, Victory, Explorer.

### Balance fights (D14)

`scripts/balance_fights.sh` flies `tests/balance/fights.json`. Seeds: 5
(fighters, B17, J 10; J10 40).

| # | Fight | Bar |
|---|---|---|
| B1 | Omega vs Omega | either may win; 240 to 480 s; the winner at 60 % hull or less |
| B2 | Omega vs G'Quan | the Omega wins 1 to 4 of 5; 200 to 480 s |
| B3 | Primus vs G'Quan | the Primus wins 1 to 4 of 5; 200 to 540 s |
| B4 | Sharlin vs 1 / 2 / 3 Omegas | wins at least 4 of 5 (170 to 480 s) / 1 to 4 of 5 / never |
| B5 | White Star vs 1 / 2 Vorchans | wins at least 3 of 5 (60 to 240 s) / 1 of 5 at most |
| B6 | Victory vs Sharlin | the Victory wins at least 4 of 5, within 120 s: its main gun |
| B7 | Vorchan vs Sunhawk | the Vorchan wins at least 4 of 5; 30 to 150 s |
| B8 | 12 Starfuries vs a Vorchan | the squadron wins in 70 to 180 s, losing 4 or fewer |
| B9 | 12 Starfuries vs a Sunhawk (96 to 40) | the squadron wins at least 4 of 5, losing half or fewer |
| B10, B17 | 12 / 24 Starfuries vs an Omega, none launched, ordered to press | twelve lose / 24 win 3 to 7 of 10 (Q510), winner 10-75 % |
| B11 | 12 Starfuries vs a Sharlin | the squadron aborts after losing 6 within 10 min; the Sharlin keeps 40 % hull or more |
| B12 | strike carrier + 6 Delta-Vs vs a Hyperion with its 6 Starfuries guarding 2 Saturns | the raid always fails, no Saturn is lost; the carrier may escape (Q651) |
| B13 | 2 strike carriers vs an Omega | the carriers withdraw within 180 s; the Omega keeps 95 % or more |
| B14 | EA (Omega, Hyperion, 12 Starfuries) vs Centauri (Primus, 2 Vorchans, 8 Sentri) | the Centauri win at least 3 of 5; 150 to 360 s |
| B15 | small battlecrab vs 3 Omegas | it wins at most 4 of 5 (Q651); 180 to 480 s |
| B16 | Nova vs Omega | the Omega wins at least 3 of 5; 240 to 540 s |
| N, C, P | the newer hulls, pairs, and platforms | by the scores |
| X1 | exile warship vs Hyperion | the exile warship wins at least 4 of 5 |
| X4 | exile warship, joined, vs Babylon 5 without its heavy cannon, a Hyperion with its 6 Starfuries, and 36 more | it wins 4 to 6 of 10. No bar: free to come apart (X4-apart), the whole station (X2, X3) |
| S | Babylon 5 alone vs an Omega / a Primus, a G'Quan, a Nova, or a Hyperion, from ahead, abeam, and astern | the Omega wins from ahead and abeam, at 60 % hull or less, and loses from astern (Q513), in 300 to 1 080 s / Babylon 5 wins at least 4 of 5 |
| J10 | EAS Jack-in-the-Box, pods open, vs 10 Delta-Vs | wins 16 to 24 (6, 8, 12: no bar) |
| F1 | 4 of each fighter vs 4 Starfuries | Sentri and Sky Serpent win 3 to 7; Frazi and Falkosi 1 to 5; Thunderbolt 5 to 9; Nial, Shadow, and Vorlon fighter 9 or more; Delta-V 2 at most |
| F2 | 6 Frazis vs 6 Sentris | the Frazis (0.8 to 1.1) win 1 to 5 |
