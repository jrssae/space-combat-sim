# Minbari Flyer (minbari_flyer)

The ship has its own asset, parts and style modules on the shared civilian small-craft pipeline. Gravitic drive with two plasma guns (Q91, Q92).

## Measurements

| Measure | Value |
| --- | --- |
| Size (L x W x H) | 40.00 x 18.41 x 8.20 m (Q67's length; T01 had 29.19) |
| Triangles (budget 30 000) | 28 336 (the reference has 25 830; T58's build had 8 284) |
| Texel | 4.8 cm (T58's build 3.7: the lobed hulls have two thirds more skin on the same atlas) |
| Texture memory, high / low set (budget 16.0 / 6.0 MB) | 13.3 / 3.3 MB |
| Video memory on the GPU, high set (RX 6950 XT, sheet run) | about 14 MB |
| Chunks | `body`, `bow`, `tail`, `crossbar`, `spindle_l`, `spindle_r` |
| 90 % compare: top, side, front IoU | 0.991, 0.997, 0.980; 77 of 77 section planes and 42 of 43 pieces (T97, below) |

## Parts

| Craft | Authored parts (x starboard, y up, z aft from nose) |
| --- | --- |
| minbari_flyer | Every part lofted from the reference's measured shells (T97, below). A round fuselage (6.1 m across, z 1.7 to 39.5) with a nose cap and a ring of 12 petals (z 1.6 to 6.4); each side an inner hull (z 3.8 to 39.5, from x 3.6 at the gun's mouth in to x 1.3 at the tail fork) and an outer hull (z 2.0 to 31.3, sweeping in from x 7.4 beside the blade to x 2.9), a 0.4 m web between them; a tall bow blade at x 8.35 (z 1.0 to 13.5, 4.1 m above and below its middle, a diamond with hollow sides in section) with a thruster pod above and below its middle (x 8.33, y ±1.28, z 0 to 4.2); a waist pod above and below the middle plane (x 2.2, z 23.4 to 29.3) and an inner fin outboard of them (x 3.2, 3.4 m tall, z 21.9 to 33.0); the crossbar (z 29.9 to 34.75, 16.7 m across, a thin lens) with a spindle at each tip (x 8.33, z 29.5 to 40, 3.67 m above and below), its tail glowing from z 37, and two rods running forward from it to bulbs at z 25.2 and 26.7. |

## Reference corrections

The blades and spindles are diamond-shaped in section, wide at the middle and thin at the edges. T58's build read the reference as pods joined by flat webs and a strake; T97 rebuilt the long lobed hulls, tall inner fins and twin rods.

## Appearance

- **Minbari Flyer: pattern P1, accepted by the maintainer (2026-11-25, Q90).** The hexagonal grid (Q45) on every surface; a
  low-gloss pale grey-blue body (#A4C4F2); a dark blue line running lengthwise, meandering a little, only on the fuselage, the two
  pods (the inner hulls since T97, the line following each as it sweeps in) and across the crossbar; thick, uneven curved bands
  branching from it (and, without a line, on the outer hulls, waist pods, webs and inner fins) towards the lobe's edges, tapering and fading, each a violet purple core (#7A3CB6) inside a blue outline about 2.2 m
  wide at the root that fades into the body (`tools/procgen/assets/minbari_flyer_pattern.py`); the blades and spindles darker blue under the
  same bands, their outboard faces bright blue with purple bands; the crossbar a brighter blue above
  and below, matched to the show stills, its bands darker blue; no light on the hull but the drive's (Q354). Sheet: `minbari_flyer_p1_round3_sheet.png`.

## Hardpoints

The Flyer lands in bays (Q93), and mates with a White Star's collar by the lock on its back, which is ours: no reference shows one. It is a low ring
of six shallow lobes, 1.3 m in radius, 6 cm over the skin, round a shut hatch with a dark groove at its edge, plain metal without the hull's pattern. The craft's
origin does not count it (`Craft.add_ons`), so everything else on the Flyer keeps its place.

| Hardpoint | Location and notes |
| --- | --- |
| Thrust line and centre of mass | y 0 (the spindles' axes) |
| `pods[]` main | `l`, `r`: the spindles' tails, (±8.3, 0, 40); the gravitic drive, drawn with no plume |
| `pods[]` retro | each bow blade's nose, (±8.35, 0, 0.96), between its two thruster pods, which draw it (Q97) |
| `rcs[]` | each blade's two thruster pods, (±8.33, ±1.28, 0), firing forward from their holes and tagged `retro` (they draw their side's braking), radius 0.34; the outer hull's front just inside each blade, (±7.42, 0, 1.7), a vectored port: `"vector"` 85° up and down, 80° inboard, 20° outboard, radius 0.27 (6, Q97) |
| `docking_ports[]` | `dorsal_lock`, (0, 3.12, 9.2) on the widest part of the fuselage's back, facing up |
| `muzzles[]` | `l_gun`, `r_gun` at the mouths of the bores in the inner hulls' fronts either side of the fuselage, (±3.59, 0, 3.8), firing forward (Q91, Q97) |
| `cockpit_camera`, `nav_lights.cabin`, `screens` | in the cabin, (0, 0, 3.38), the round window 1.4 m ahead at the glass cap's foot ("The cabin", below) |
| `nav_lights` port and starboard, top | the spindles' flanks; the fuselage's crown |
| Chunks | `body`, `bow`, `tail`, `crossbar`, `spindle_l`, `spindle_r` |
| Collision | 55 boxes, round runs of the full measured table (T97): the fuselage in four runs, its cap and petals; per side the inner hull, the outer hull and the web in four runs each, the blade in three and its two thruster pods, the two waist pods, the fin and the spindle in two runs each and the rods; the crossbar |

## In the game

| Ship data | Value |
| --- | --- |
| Mass (the generator's estimate) | 73 t |
| Drive | `gravitic`, fraction 0.5: two pods of 0.65 MN (17.8 m/s²; a Starfury 30), braking 0.325 MN each (8.9 m/s²) |
| Sideways and vertical thrust | 0.433 MN sideways (5.9 m/s²), 0.65 MN vertical (8.9 m/s²; a Starfury 15) |
| Turn rates (pitch, yaw, roll) | 40, 40, 55 deg/s (a Starfury 60, 60, 90) |
| Inertia; RCS torque | (7.5, 9.0, 1.9) x 10⁶ kg m²; (9.0, 10.8, 2.9) MN m |
| Hull points (`loadouts.json`) | 300 |
| Guns | `assets/weapons/minbari_flyer_plasma.tres`: the Starfury's `pulse_cannon_ef` numbers (10 a shot, the pair 8 shots a second, the same capacitor). Since 2026-12-03 (Q122, M10-T58) each shot is a green beam pulse, not a bolt: an instant lance 1.5 km long, drawn for 0.1 s, the Nial's green (`beam_kind` pulsed, `beam_range_m` 1500; `docs/assets-fighters.md`, "The gun"; architecture §22, "Fighter lances") |
| Plumes | none from the drive: its nozzle lights and the glow on the spindles' tails follow the thrust, the glow at a fifth while it coasts (`../../assets-capital/engine-light.md`); plumes from the blades' four forward pods when it brakes or turns, and from the inner pods, swung against the thrust, when it slides sideways or vertically (Q97) |

## The cabin

`tools/procgen/parts/minbari_flyer_cockpit.py` (`cockpit_interior.obj`, `mf_cockpit_*`), after the show's cabin for shapes and colors; original geometry.

- **Window:** the Nial's round window with its ring of glyphs, lights, lamps and three screens (`nial_cockpit.window_ring`), 2.2 times the size
  and as far from the eye, so the view is the Nial's. It stands at the foot of the ship's own glass cap; the look out is glass to its rim.
- **Room:** slate-blue slanted walls, dark angular panels in three steps with pale gray-blue tiles, black ribbed tubes, yellow bars; a dark
  console either side with keypads and a flame-orange screen; three seats, a pointed door aft. All of it inside the fuselage.
- **View:** the fuselage, its petals and the cap carry `canopy` in their paints' names (`cabin_kit.cleared`): the game leaves them out of the
  cockpit view. From outside the hull is unchanged.

## Compare command

.venv/bin/python3 -I tools/refview/compare.py references/Minbari_Flyer_diplomat_transport_40m.stl minbari_flyer --length 40 --right=+y --up=+z --aft=+x

## Minbari Flyer: the rebuild (M10-T97, Q115)

The review of 2026-12-02 put T58's Flyer at 52 % against `docs/howto-faction-fighter.md`: its outlines passed, its parts did not
(the outer hulls built as a flat web, the inner hulls as 15 m pods, the inner fins as a strake, four waist pods of another
shape, one plain tube for two bulb-tipped rods). T97 rebuilt it by the fighters' recipe: the reference's shells measured into a
table, every part lofted from it and thinned, a section plane through every part, and a per-piece check.

**The table.** `tools/refview/minbari_flyer_measure.py` reads the reference's 49 shells into
`tools/procgen/parts/minbari_flyer_data.json` (16 lofts, 564 stations, 4 boxes; numbers only, credited in `docs/third-party.md`):
one of each mirrored pair and one petal of the twelve. A round shell is read as its reach round its centre, the others as half
breadths; the crossbar, a thin lens, along its chord (`"xf"`), or its flat faces fall between levels; the web across (its
trailing edge is notched, so a cut across z meets it twice); each waist shell as its upper lobe alone (two lobes joined by a
neck). `parts/minbari_flyer.py` lofts the table and thins it (`sky_serpent.lean`, T94: 1 cm, looser on the petals, tighter on
the fins, web, spindles, crossbar and rods): 28 336 triangles from 85 024 for the whole table, the sections within 0.023 of the
whole table's (the worst an inner hull's tail at z 37.4, a section 0.3 m across; the rest within 0.014). The burial volumes,
the collision boxes and the masses come from the whole table; the hull's 72.9 t is shared out by each shell's measured skin
(the fuselage and petals 19.5 t, the cap 0.3; a side's inner hull 5.3, outer hull 3.4, web 4.4, blade and thruster pods 4.6, waist pods
1.2, fin 1.4, spindle and rods 3.6; the crossbar 5.4), which moves the centre of mass 0.4 m aft of T58's (z 16.4).

**The detail checklist** (every component of the reference 0.3 m or more, by region; all 49 shells accounted for):

| Region | Component | Count | Size (x, y, z) and place | State |
|---|---|---|---|---|
| Bow | Nose cap: the cockpit window | 1 | 2.5 m across, z 0.7 to 1.9; its own part (`canopy`) in glossy tinted `canopy_glass` (blue-violet #2C3080, lighter #4856B4 towards the rim; the maintainer, 2026-12-02), no grid or pattern on it | built |
| Bow | Petals round the nose | 12 | 2.0 x 1.1 x 4.8 m each, z 1.6 to 6.4, every 30 degrees | built |
| Bow | Blades | 2 | 1.4 x 8.2 x 12.6 m at x ±8.35, z 1.0 to 13.5 | built |
| Bow | Thruster pods on the blades | 4 | 1.3 x 1.6 x 4.2 m at (±8.33, ±1.28), z 0 to 4.2 | built; the reference's shallow dimple in each front is the game's hole instead (0.34 m radius, 0.9 m deep; Q97) |
| Bow | Studs on the webs | 6 | 0.2 m, z 4.4 to 5.0 | built as boxes (under 0.3 m, not held to a score) |
| Middle | Fuselage | 1 | 6.1 m across, z 1.7 to 39.5 | built |
| Middle | Outer hulls | 2 | 5.7 x 3.0 x 29.6 m, z 1.7 to 31.3 | built; the front is the vectoring thruster's rounded rectangle (0.54 x 1.5 m, 0.5 m deep; Q97), cut at z 2.0 |
| Middle | Inner hulls, to the tail fork | 2 | 3.9 x 2.7 x 35.8 m, z 3.6 to 39.5 | built; the front is the gun's bore (0.9 x 1.2 m, 0.9 m deep; Q91, Q97), cut at z 3.8 |
| Middle | Webs | 2 | 6.1 x 0.4 x 27.0 m, z 3.0 to 29.9 | built |
| Aft | Waist pods | 4 | 1.3 x 1.2 x 5.8 m each at (±2.2, ±0.63), z 23.4 to 29.3 | built; the 0.2 m neck joining each side's two is waived (under 0.3 m; the pods all but touch there) |
| Aft | Inner fins | 2 | 0.9 x 3.4 x 11.1 m at x ±3.2, z 21.9 to 33.0 | built |
| Aft | Crossbar | 1 | 16.7 x 0.6 x 4.9 m, z 29.9 to 34.75 | built; see the waiver below |
| Aft | Spindles | 2 | 1.8 x 7.3 x 10.5 m at x ±8.33, z 29.5 to 40 | built, the tail glowing from z 37 (Q92) |
| Aft | Rods forward of each spindle | 4 | 0.47 m across and 4.7 m long at y 0.42; 0.39 m and 4.0 m at y -0.27 | built |
| Aft | Bulbs at the rods' tips | 4 | 0.66 m at z 25.2 to 25.9; 0.51 m at z 26.7 to 27.2 | built |
| Aft | Strut between a spindle's rods | 2 | 0.13 x 0.81 x 0.24 m at z 27.6 | built, mirrored; see the waiver below |

16 of 16 built. **Per-piece fill** (`tools/refview/piece_fill.py`, new: each reference shell 0.3 m or more is cut through its
middle across its longest side, and the filled section is compared inside the shell's own box): 42 of 43 at 0.96 or more
(T58's build: 11 of 43).

**Section planes** (`SECTION_PLANES` in `tools/procgen/assets/minbari_flyer.py`, 77 cuts at 4 cm a pixel, 2 cm on the thin parts; a Python test
runs them and the silhouettes): fuselage 13 (lowest 0.983), inner hulls 10 (0.953), the tail fork 1 (0.989), outer hulls 9
(0.939), web 2 (0.927), blades 8 (0.948), thruster pods 7 (0.959), waist pods 5 (0.972), inner fins 4 (0.961), crossbar 5
(0.975), spindles 7 (0.952), rods and bulbs 6 (0.971). All 77 pass; T58's build passed 13 of the same 77.

**Waivers proposed** (the maintainer's to confirm):

1. **Crossbar, cuts along it.** The reference's crossbar shell is open (48 of its 168 edges have no partner face), so a y or z
   cut through it does not fill and scores 0.0 to 0.34 against any closed build. It is held to five cuts across it (x 0, 1.8,
   4.5, 6.0, 7.2: 0.975 to 0.984), the silhouettes and its piece check (1.000); no plane's window crosses it lengthwise.
2. **The port strut.** The reference offsets the 0.13 m strut between a spindle's rods the same way on both sides; the build
   mirrors the starboard one, so the port one sits 0.18 m off and its piece check reads 0.0 (starboard 0.972).
3. **The forward holes.** The first metre behind each gun bore, thruster hole and vectoring mouth is the game's (Q91, Q97), where
   the reference has a blunt front with a shallow dimple; the planes start behind the holes' floors.
4. **Texel 4.8 cm** against the small craft's 4 cm: the true hull has two thirds more skin than T58's on the same 2 048 px
   atlas (Q38's budget); the test's bound for the Flyer is 5 cm.

**Kept.** Pattern P1 (Q90) on the new parts: the body's grey, the violet cores (#7A3CB6) in blue outlines, lines only on the
fuselage, the inner hulls (following each as it curves) and the crossbar, the blades' and spindles' bright blue outer faces,
hexagons everywhere; the inner fins wear the body's bands. The guns' modelled bores with the hardpoint at the mouth (Q91), the
gravitic glow and the blades' forward thrusters (Q92), the vectoring thrusters' limits (85, 85, 80, 20 degrees; their plumes
clear the hull at every limit) and holes (Q97), Babylon 5's bay clearance (Q99, `test_ea_craft_bay_clearance.py`), the ShipSpec,
the catalogue and the low texture set. Sheets: `references/screenshots/M10-T97 civilian rebuild/minbari_flyer/`.

```
.venv/bin/python3 -I tools/refview/minbari_flyer_measure.py
.venv/bin/python3 -I tools/refview/piece_fill.py references/Minbari_Flyer_diplomat_transport_40m.stl minbari_flyer --length 40 --right=+y --up=+z --aft=+x
```

## Shared-guide records

### Fidelity scores from the shared guide

| Ship | Part | Top IoU | Side IoU | Front IoU | Length | Width | Height | Date |
|---|---|---|---|---|---|---|---|---|
| `minbari_flyer` | whole craft at 40 m (Q67; rebuilt from the measured shells in M10-T97, with Q97's holes; T58's build scored 0.941, 0.972, 0.912) | 0.991 | 0.997 | 0.980 | 1.000 | 0.996 | 1.000 | 2026-12-02 |
