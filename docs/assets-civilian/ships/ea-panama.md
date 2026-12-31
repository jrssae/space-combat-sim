# EA Panama (ea_panama)

Generator: tools/procgen/assets/ea_work_ships.py, with ship-specific parts and the shared civilian build_craft pipeline. Both work ships are unarmed (Q49, Q53).

## Design and build

Every piece is authored as LONE; the body origin is on the reference box centre plane (x = 0).
Class: cruiser; one 4 096 px atlas. The 122 m civilian docks at Babylon 5, so a 2 048 px atlas would put a texel at 7 cm.
The Panama was rebuilt from measured reference shells and repainted to the show in M10-T97; this page's first-build values describe T51.
Fidelity passes the 90% rule. Six thin aerials are excluded from collision.
Engine glow: only the throat plate and a 1 m collar are lit; the interior is dark metal. At 60 m astern, the pair shows less lit area than one Saturn 8 bell.
In game: 4 930 t, two 9.86 MN engines, 4 m/s², 36 deg/s (as the raider carrier, `data/capitals/handling.json`) and 185 hull points. T71 rescaled mass, hull points and fuel by volume (scale 0.308) and inertia by the fifth power. Callsign PANAMA.
Compare: .venv/bin/python3 -I tools/refview/compare.py "references/EA Panama class.STL" ea_panama --length 121.6 --right=-x --up=+z --aft=+y

## Measurements

| Measure | Value |
| --- | --- |
| Size (L x W x H) | 121.59 x 30.28 x 20.00 m (T71, Q66; authored 180.00 x 44.83 x 29.61, 41.7 x 26.3 without the aerials; its part and hardpoint numbers below are the authored ones, times 0.6755 as built) |
| Triangles (budget) | 3 862 (60 000) |
| Texel, atlas fill | 3.5 cm (5.2 cm at 180 m), 0.72 |
| Texture memory, high / low set (budget) | 53.3 / 13.3 MB (56.0 / 16.0) |
| Video memory on the GPU, high / low set (RX 6950 XT, read off the sheet runs) | about 53 / 13 MB |
| Chunks | `bow`, `hold_fore`, `hold_aft`, `stern` |
| Collision primitives | 49 |
| Sample spacing | 1.01 m (authored 1.5 m) |

## Parts

| Craft | Authored parts (x starboard, y up, z aft from bow) |
| --- | --- |
| ea_panama | The **hold** (z 43.3 to 153.9, cut at 98 into two chunks): a wedge in section, mirrored top to bottom about y -0.175: a flat port face at x -20.85, a round tube (radius 3.3) along its upper and its lower edge, the roof falling 0.215 a metre to a blunt starboard edge at x 19.3; open aft, with a wall set 4.4 m into it. On it: a raised band along the port face, a plate over its after end (the cargo lock), a broad slab and a small one on the roof and under the keel aft. The **fore body** (z 21.6 to 43.3): the same wedge smaller, with a tube along its starboard edge whose nose stands forward of it. The **bow spine** on the port side (x -15, z 0 to 21.6) with a tapered nose, a fairing and rods. The **stern**: an octagonal core to z 169, an engine each side of it (x -11.7 and 11.5: a drum, a waist, a bell to z 180, four rails), a flattened tank above and below the core, two drums by the port engine, a disc tank on the port side. Six thin aerials at two stations (no hit volume). |

## Appearance

- **Panama: option B**, the still in open space: a warm brown-grey (#8A7F72, tubes #6E655C) that wanders strongly from
  plate to plate (plates 1 to 9 m), a **pale roof and keel** (#B5AB9B) with five cargo hatches each, dark tanks
  (#5C5650), two rows of lit ports along the port face and one each side of the bow spine, the throats warm white
  (#FFC8A0). Not chosen: A, dark grey with a lighter roof and tan tanks; C, near-black with red trim and bands.

## Hardpoints

The civilian shuttle hardpoint contract has no turrets and uses docking_ports.

| Hardpoint | Location and notes |
| --- | --- |
| Thrust line and centre of mass | y -0.175 (the section's mirror line), x 0 |
| `pods[]` main | `l`, `r`: the throats, (-11.7 and 11.5, -0.175, 175.0), radius 1.55 |
| `pods[]` retro | small nozzles on the foot of the bow's spar (`PANAMA_BRAKE`), (±2.7, -0.175, 13.45), radius 0.5 |
| `rcs[]` | four round the fore body, four round the hold's after end (8) |
| `cockpit_camera`, `nav_lights.cabin` | on the bridge in the bow spine, (-10.08, 2.27, 5.73) as built ("The bridge" below) |
| `nav_lights` port and starboard, top | the port band and the starboard edge amidships (not mirror images); the upper tube's crown |
| `docking_ports[]` | `port_lock` at (-22.4, -0.175, 142.7), out to port: the plate on the port side aft |
| Collision | per hull section a tall port box, boxes stepping down to starboard and a slab lying in the roof and one in the keel; boxes for the fittings, a capsule and a box per engine |

## Collision check

Every visible surface sample lies inside a primitive grown by one sample spacing, and no primitive reaches more than 0.5 m past the hull's box (test_ea_work_ships.py).

## Compare command

.venv/bin/python3 -I tools/refview/compare.py "references/EA Panama class.STL" ea_panama --length 121.6 --right=-x --up=+z --aft=+y

## Panama: the rebuild (M10-T97, Q123, Q130)

T51's build (resized by T71) modelled the hull at 180 m as a wedge mirrored top to bottom: silhouettes 0.982 / 0.983 / 0.972, 7 of
the 64 section planes below at 0.90 (2 of the baseline's 24 plain, 18 by outline), 11 of the reference's pieces filled (of 70 in the
baseline's count), 3 862 triangles. T97 rebuilds it to the **capital recipe** (`docs/howto-capital-ship.md`): Q123 puts every big
hull on it, and the Panama is a 122 m cruiser by its budget (Q38, "Which class" in `docs/assets-capital.md`), as the Saturns are
(Q129). It stays on the civilian pipeline (`build_craft`): the recipe's steps for guns, turrets and capital damage do not apply.

**Measured, then built.** `tools/refview/ea_panama_measure.py` reads `references/EA Panama class.STL` (mapping `-x, +z, +y`, 121.6
m) into `tools/procgen/parts/ea_panama_data.json` with the crew shuttle's readers: numbers only, no triangle copied. The table keeps
the STL's licence (CC BY-NC-SA 4.0, Q118; `docs/third-party.md`, the Thingiverse link pending). The reference is 96 shells of 0.3 m
or more (331 slabs, 6 784 corners). The hull is lopsided, so every shell is measured where it sits (side `a`), nothing mirrored. The
hold is a hollow sleeve with two end walls set into it and the fore body runs forward inside it; the walls and two sets of three
crossed vanes are bare planes in the reference, each given 0.1 m of thickness (on the walls, inward; the fore set 0.06 m, as it passes
through a 0.17 m brace whose sides a thicker vane would z-fight). The tube's nose stands 0.17 m clear of its socket in the fore body
in the reference, a loose part in the game: its part inside the socket is grown 0.2 m to the socket's wall (`_seated`). One engine
rail reads 0.938 against its own shell.

**The mesh** (`parts/ea_panama.py`) builds every stack, thins it (T94: 1 cm) and redraws each flat side; faces shut inside another
shell (the fore body inside the sleeve, the sleeve's inner walls between its end walls) are left out of the drawn mesh (Q125). The
sleeve's inner walls are cut at the end walls, and a hidden face any eye outside still catches is drawn (`core/open_skin.in_sight`): from
below, no panel is seen through.
10 178 triangles drawn of the cruiser's 60 000 (16 516 for the whole table). Texel 4.6 cm on the 4 096 px atlas (T51: 3.5 cm, with
faces sharing texels), atlas fill 0.67. Mass (828 400.8 kg, T71's) is shared out by measured skin. The hit volumes: the hold and the
fore body in runs and strips that step down to starboard, the spine in runs, a capsule round each bell and a box round its mouth,
boxes round the rest; 90 against 49. The six lamp posts (T51's aerials, 17 cm thick) have none, as in T51, so the hull still fits
Babylon 5's bay lying level (Q122). 19 pieces in T51's four chunks (`bow`, `hold_fore`, `hold_aft`, `stern`); the posts are
`aerials_fore` and `aerials_aft`.

**Paint (Q130, Q340, `styles/ea_work_ships.py`, `dress_panama`).** To the show's stills (`references/show/m10/ea_panama/`):
- one pale cream (#B5AB9B) over the roof and the keel in small worn plates, each a tone of its own (`plate_tone` 0.17), with no
  square painted another colour. The first versions' paint, chosen from a sheet of three after T97's checker of cream, grey, and
  brown squares read "too checkerboardy" in play (Q340; `references/screenshots/M10-T51 T55 Panama and tender/look round 2/sheet.png`);
- the plates' size shrinks with the hull, which was 180 m long when they were first sized (`PLATE_SCALE`): fields of 6.1 x 4.1 m
  split down to 0.7 m, a 1.1 m panel grid, 0.27 m lines;
- darker grey-brown sides (#8A7F72), dark charcoal-brown edge tubes and tanks (#2F2A27), orange-tan stern domes (#B9814A);
- the **accent**: a 0.8 m stripe along the crest of the hold's rounded starboard edge, the hold's front and aft rims (the frame
  round each end) and a ring round the tube's end where it enters the hold (the Vancori and 11719 stills), and pairs of rings round
  the edge tubes (every 7.5 m), in the show's red (#B3241E) in the atlas. The game repaints it per ship as the Asimov's bands (Q86): the manifest's `band_tint` (red,
  blue, green, teal, amber; `PANAMA_LIVERIES`) draws through `BandTintMaterial`, and `Ship.apply_band_livery` picks the colour from
  the ship's name (`BandTintMaterial.variant`; no names list, so the name's hash, and no name the red). A renamed pooled hull
  repaints (`ShipPool`);
- **red corner lamps**: the six thin posts at the hold's corners (two on the port edge tubes and one on the starboard edge, at each
  end) carry a red running light at their tips (`nav_lights.corners`, read by `Hardpoints` and drawn by `NavLights` after the three
  markers);
- the lit rows along the port face and on each side of the bow spine, the throats' warm glow, kept from T51.

**Scores** (`tools/procgen/tests/test_ea_panama_recipe.py`; "before" is the T51/T71 build on the same planes):

| Check | Before | After |
|---|---|---|
| Silhouettes top / side / front | 0.982 / 0.983 / 0.972 | 0.999 / 0.999 / 0.997 |
| L / W / H against the reference | 1.000 / 0.999 / 1.006 | 1.000 / 1.000 / 1.000 |
| Section planes at 0.90 (`PANAMA_SECTION_PLANES`, 56 plain, 8 closed) | 7 of 64 | 64 of 64; each the same against the unthinned table |
| Baseline's 24 planes plain / closed | 2 / - | 20 / 24 |
| Per-piece fill (96 shells of 0.3 m+): the best of plain, filled and outline | 11 | 90; the 6 others are the bare vanes (waiver) |
| Triangles drawn | 3 862 | 9 944 |
| Texel | 3.5 cm | 4.5 cm |
| Hit volumes | 49 | 90 |
| One hull / flicker / bleed (LOD0; no authored LOD1 or far mesh on a civilian craft) | - | none / none / none |

Eight planes read the reference CLOSED (each shell's gaps filled): the two bells' mouths (the reference's bells are open shells,
0.55 plain) and the long profile and plan cuts (its fore body and sleeve are open shells, 0.59 to 0.85 plain). Closed, all read
0.995 or better.

**Proposed waivers** (for the maintainer):
- Piece fill 90 of 96: the six bare vanes have no thickness in the reference, so a cut along one reads nothing to fill.
- One engine rail measured at 0.938 against its own shell.
- No world-detail tile: at 4.5 cm a texel the atlas holds the plates sharply, under the fighter recipe's 5 cm; the tile
  is for hulls whose texel runs to decimetres.

**Kept:** the ShipSpec, the loadout (185 points, unarmed), the catalogue entry (121.6 x 30.3 x 19.9 m), the four chunks, the cargo
lock on the port plate (`port_lock`), the Babylon 5 bay fit, free flight.

Sheets: `references/screenshots/M10-T97 civilian rebuild/ea_panama/`.

## The bridge

`cockpit_interior.obj`: the bridge the Earth civilians of 60 m and more share (`tools/procgen/parts/ea_bridge.py`), with this hull's windows in
`parts/panama_bridge.py`.
- **Where:** in the bow spine, behind the upright face that stands recessed over the tapered nose, close under the roof. A big pane ahead and a
  second to starboard, the grid screen in the upper starboard corner.
- **The view:** over the nose. The two ribs that slant down from that face to the nose's tip are the window's own bars: inside, the mullion stands for them.
- **From outside nothing changes.** The face and the ribs wear the paint they had under `eac_canopy_*` names, which the cockpit view leaves out.
- `tools/procgen/tests/test_ea_cockpits.py` holds the bridge against the hull.

```
.venv/bin/python3 -I tools/refview/ea_panama_measure.py
```

## Shared-guide records

### Fidelity scores from the shared guide

| Ship | Part | Top IoU | Side IoU | Front IoU | Length | Width | Height | Date |
|---|---|---|---|---|---|---|---|---|
| `ea_panama` | whole hull at 121.6 m (no shift; rebuilt from the measured shells in M10-T97, T51's build at T71's size scored 0.982, 0.983, 0.972) | 0.999 | 0.999 | 0.997 | 1.000 | 1.000 | 1.000 | 2026-12-03 |
