# `minbari_sharlin` (M10-T28)

The Minbari Sharlin-class warcruiser at **1 600 m**, drawn from its source model's own shape (`docs/research/stl-as-the-model.md`). Its bow
is the end the long bulbs stand out from. A capital by its budget class. The plan and the decisions are in `docs/milestones/m10/T28.md`.
The look is approved but for the strength of its blue highlight (Q290: 0.15 now, one number, `HIGHLIGHT` in the style).

| What | Where |
|---|---|
| Generator: sections, slices, jump point | `tools/procgen/assets/minbari_sharlin.py` |
| The model in the ship frame, cleaned, thinned, the mouth cut in its bow plate | `tools/procgen/parts/minbari_sharlin_source.py` |
| The docking bay: mouth, rim, hall, racks, its hardpoints | `tools/procgen/parts/minbari_sharlin_halls.py` |
| Its door: the leaves, their ways, their mesh and maps | `tools/procgen/parts/minbari_sharlin_door.py` |
| Regions, collision | `tools/procgen/parts/minbari_sharlin_hull.py` |
| The unwrap | `tools/procgen/parts/minbari_sharlin_charts.py` |
| Beams and the tractor's place | `tools/procgen/parts/minbari_sharlin_guns.py`; the sweep `tools/refview/minbari_sharlin_guns.py` |
| The bow plate and the drive's walls, told from the shell | `tools/procgen/parts/minbari_sharlin_patches.py` |
| The HUD's wireframe | `tools/procgen/parts/minbari_sharlin_wire.py` |
| Rings, bands, blotches, window fields | `tools/procgen/parts/minbari_sharlin_paint.py` |
| How open to the sky a spot lies, for the dark hollows | `tools/procgen/parts/minbari_sharlin_openness.py` |
| Colors, finish, the hexagonal skin | `tools/procgen/styles/minbari_sharlin.py` |
| Measured tables and their script | `tools/procgen/parts/minbari_sharlin_data/{parts,lobes,faces,arcs}.json`, `tools/refview/minbari_sharlin_measure.py` |
| Source model (Git LFS; credit in `docs/third-party.md`) | `assets/source/minbari_sharlin/Minbari_Sharlin_cruiser.stl` |

### Measurements

| | |
|---|---|
| Length, span, height | 1 600, 557.4, 1 952.1 m |
| Triangles (capital budget 100 000) | 99 812 built: hull 97 418, hall and mouth 782, window panes 1 612 |
| Atlas | 4 096 px, 87 cm a texel |
| Textures, high and low set | 56 and 16 MB by the manifest |
| Collision shapes | 327, at most 96 a section; covered 0.996 at 4 m. Of what a shot from outside meets, 98.6 % is within 15 m of the skin; 37 m at worst, at the lobes' open stern ends, which the collision shuts 4 m within each rim |

### The open model

The source is one skin of 168 334 faces in 2 306 pieces with 10 021 open edges. The lobes' stern ends are real openings and stay open; the
rest are plates and pieces that pass through each other, most of them with one side only. The game draws a face from its front alone, so:

- Every face was looked at from 200 directions; a face no direction sees is left out, a face seen from its back gets a back.
- That misses what shows only through a gap or at a flat angle, chiefly behind the ribs. So the kept faces were drawn as the game draws
  them and held against the whole model from 2 292 further directions; wherever the model is closed and they were not, the face was added
  (2 073 faces from the front, 4 172 from the back). What is left open in the last round is about a thousandth of a percent of what is seen.
- The starboard ventral blade is wound inside out in the model; it is turned.
- Scraps of 30 faces or fewer that touch nothing are left out (316 faces, all inside the ship).

### Component list

Every piece is modelled; only the rings, bands, blotches and streaks are painted. `neck` is mostly hidden machinery under the dish: only
what shows is drawn. Each piece keeps its shape when thinned, alone, to within 4 cm on average.

| Part | Pieces in the model (2 m or more) | Box x, y, z (m) | Faces in the model | Faces drawn |
|---|---|---|---|---|
| `aft_vane` | 84 (41) | -139 to 138; -190 to -0; 982 to 1466 | 14789 | 7112 |
| `bow` | 107 (47) | -76 to 80; -294 to -65; 277 to 378 | 3710 | 2027 |
| `dish` | 417 (120) | -38 to 39; 99 to 294; 415 to 516 | 26543 | 6293 |
| `dorsal_blade` | 13 (10) | -10 to 11; 466 to 976; 803 to 1265 | 1298 | 979 |
| `dorsal_fin` | 2 (2) | -58 to 60; -110 to 546; 369 to 1046 | 4239 | 4632 |
| `neck` | 1255 (432) | -23 to 24; 53 to 267; 446 to 536 | 2258 | 218 |
| `pod` | 75 (65) | -199 to 200; -650 to -565; 438 to 898 | 16648 | 6720 |
| `rib` | 31 (31) | -227 to 229; -149 to 108; 364 to 950 | 15376 | 8372 |
| `shell` | 1 (1) | -252 to 252; -390 to 205; 293 to 1015 | 44812 | 38016 |
| `side_vane` | 61 (46) | -199 to 199; -402 to -212; 404 to 886 | 15190 | 6585 |
| `spar` | 4 (4) | -187 to 180; -323 to -88; 535 to 1333 | 533 | 519 |
| `stalk_1` | 7 (7) | -9 to 11; -138 to -49; 0 to 314 | 1883 | 1861 |
| `stalk_2` | 4 (4) | -30 to 32; -215 to -187; 214 to 335 | 1671 | 1254 |
| `stalk_3` | 4 (4) | -40 to 42; -312 to -302; 247 to 361 | 1589 | 709 |
| `stalk_4` | 2 (2) | -18 to 19; 142 to 154; 368 to 536 | 767 | 380 |
| `stalk_8` | 20 (18) | -130 to 132; 107 to 172; 967 to 1202 | 3645 | 2745 |
| `tail` | 16 (12) | -38 to 41; -294 to 95; 838 to 1600 | 6292 | 3777 |
| `ventral_blade` | 5 (5) | -279 to 279; -976 to -679; 825 to 1209 | 4127 | 2411 |
| `ventral_fin` | 2 (2) | -216 to 216; -706 to -254; 398 to 988 | 2303 | 2156 |

The three lobes a side are tubes round measured curves (`lobes.json`), which the rings, the collars and the collision follow.

### Slices

Three, cut at z 558 and 1 052: 42 068, 48 898 and 13 456 triangles (faces a plane cuts count twice). No window field is cut, nor the docking bay. The ship has no natural joint
there: the planes cross the fins, vanes and stern bulbs, 909 faces at the aft plane.

### Sections

Thirteen, each one break-up chunk: `bow`, `bridge` (the dish and its neck), `core`, `reactor`, `tail`, `dorsal`, `bay` (the docking bay and its rim,
12 % of the points; all fifteen Nials are lost with it), and `ventral`, `side_vane` and `aft_vane` on each side. The bow is plain structure with 14 % of the points: the ship fights bow-on, so its nose takes most
of an enemy's fire, and as the bridge it lost the ship its command after a minute.

### Drive

Gravitic. `engines[]` are three places of push with no light, no nozzle and no plume: `drive_tail` (half), `drive_vane_r` and `_l` (a quarter
each), all in the middle's height. Losing the tail costs half the push.

### Guns

Nineteen beams, each starting on the tip of a bulb that does not turn (the dish's on the feed in its bowl). A stern pair is one shot, with
one beam's target, damage, range and rate, drawn as two beams of half the width, one from each bulb to where the shot ends (`twin` in
`hardpoints.json`). No muzzle is more than 0.8 m off the drawn hull (`beam_checks.py` holds every hull to 1 m). `arc_deg` is half the cone, the widest that is clear of the ship's own hull all round,
less 2 degrees (`arcs.json`). The bulbs' numbers are those of the measurements for the setup questions.

| Seats | Weapon | Reach | Half arc |
|---|---|---|---|
| `main_bow_top`, `main_bow_low` (1b, 1c) | `minbari_neutron_cannon`, green | 9 km | 32, 35 |
| `main_pod_r`, `_l` (7a) | the same | 9 km | 49 |
| `main_stern_r`, `_l` (8b with 8c, the pair fires as one, astern) | the same | 9 km | 27 |
| `small_bow_top`, `small_bow_low`, a pair each (2a, 2b) | `minbari_fusion_cannon`, purple-white | 3 km | 24, 26 |
| `small_chin`, a pair (3a) | the same | 3 km | 43 |
| `small_side_top`, `small_side_low`, a pair each (6a, 6c) | the same | 3 km | 32, 31 |
| `small_aft`, a pair, astern (9c) | the same | 3 km | 31 |
| `small_dish` (5) | the same | 3 km | 16, inside its bowl |

`tractor` is a seat on the thin rod between the bow's two big bulbs (1d). Nothing uses it yet. No interceptors.

### The bay

One docking bay for everything that comes and goes, in the flat plate low on the bow, between the four small prongs (`stalk_2`). The model
has none and no scene shows it: it is drawn here (`minbari_sharlin_halls.py`). The rib openings are the model's own shallow pockets again.

| Part | Size |
|---|---|
| Mouth | a hexagon 44 m wide between its points and 26 m high, 25 m wide at its flat top and floor; its rim 2.2 m broad and 1.6 m proud of the plate, with the plate's own slant |
| Throat | as wide as the mouth, 16 m long, then 16 m in which it widens |
| Hall | a hexagon 52 m wide and 26 m high, 164 m long from the jamb to the back wall |
| Racks | four rows, in each two Nials over one another on both sides of the lane; the last place stays empty, so fifteen wait in sight |
| Lane between the racks | 26.6 m wide: 4.1 m to spare on each side of a Flyer (18.4 m span) |
| The Nials' lanes | four, 13 m apart side by side and 10.4 m over one another: 5.6 m between two Nials, 3.1 m to those in the racks, 4.4 m to the mouth |
| Visitors' berth | behind the racks, for one craft up to 40 m long |

- **What made room for it.** The window block on the plate is left out between y -221 and -183.6 and has a flat end on both sides of the
  mouth; small bars and panels that stood between are left out whole, and so is any window that would meet the rim (`paint.WINDOW_OFF_MOUTH_M`).
  The four prongs end at the plate: their roots behind it stood in the hall. The model's upper two have open slits that a craft in the lane
  would look through; a thin lining inside closes them (`lining()`). The plate's two skins are cut round the hall.
- **Light.** Two steady lamps, one in the hall (`bay_fore_light`) and one in the throat, lines of light along the roof and the deck, and a lit
  hexagon just inside the mouth, slanted to face ahead so that it shows from afar. The hall lies wholly inside its box (`halls.BOX_M`), because the framework puts just the faces in that box out of the sun's
  light; the rim and the jamb lie before it, in the sun.
- **Door.** Three leaves that lie 4.6 m behind the plate's face, lean as it does and wear its paint; each has a line of light along its leading edge, on both faces.
  Every leaf is a wedge between two seams and slides along its neighbor's, so they stay edge to edge and the opening is a triangle on its side until it closes
  to a point, its corners cut off by the mouth while it is bigger than that. Open they stand inside the plate, 2.5 m from its nearest side, and are not drawn. The way takes 2.4 s. A second design, six
  leaves round a hexagon, is in the same code: `DOOR` in `assets/minbari_sharlin.py` names the one that is built, and the game reads the leaves, their
  ways and their solids from `hardpoints.json` (`doors`). They are a small model of their own (`minbari_sharlin_door*`) on a 1 024 px map.
- **Collision:** a slab outside each side of the throat, the flare and the hall and one behind it (`halls.walls`); the bow's own hulls keep off the mouth.

### Far mesh

6 644 triangles, used from 12.6 km (13.5 m a pixel). Outline match 0.95. The shared thinning cannot reach its target on a hull with
so many slots, and wore down the blades and stalks instead (up to 54 m), while the many small windows ran into white patches. So this hull asks for
more (`FAR_CARE`, `far_mesh.FarCare`): its outermost points are held where they are, with one more every 32 m within 123 m of each
(`held_points`), so no blade thins to a neck under its tip; and the paint is weighed by surface. Every tip stays within 3 m. The model's
ribs and lobes are sheets drawn on one side with nothing behind them: cut as they are they came out as a sieve of 3 300 holes, dark back layers
showing through as dots and six times the triangles. `far_backing.with_backs` puts a back behind each. Of the other hulls only the
Asimov asks for a back; theirs are made as before.

### Wireframe

The skin's ribs, rings and teeth are a solid patch of lines at the HUD's size. The wire mesh (3 610 triangles) draws the big shapes alone: the
lobes as smooth tubes along their measured curves, the walls and the deck between them as one body with seven ribs, the blades and vanes as flat ribbons between their edges, a fin, a pod, the dish, the bay's rim and
the rods each as the closed shape round it.

### Light and paint

The stills are lit blue and purple. Paints were compared only within one still, where the same light falls on both, and the set was hung on
the Flyer's pale blue-gray. The same boxes were then measured in the stills and in the game's pictures from the same cameras (blue over red,
green over red, and the spread of brightness), and the paint was moved until the game's light no longer turned it lavender.

Every paint is then taken by `SHARE` (linear red, green, blue 0.82, 0.91, 1): bluer by about a third than the first build. The blues are
turned 8 degrees towards violet at the same brightness, as the stills' lit lobes are; what is violet already stays.

The hexagons (2.3 m across) are only in the near tile. The game's smaller copies of the tile average them away: clear at 50 m, gone at
300 m. The hull's own maps hold none.

Dark follows the place, not the face, in two ways:

- **Parts.** The flat bow plate with the cups its domes sit in, and the walls round the drive with the insides of the lobes' open ends, are
  parts of their own, and so are the dark sides of the fins' teeth. The shell is taken apart along its creases (a bend of 25 degrees or more) into smooth patches, and each patch belongs to
  one part as a whole. So their paint ends on the model's own edges, and the lobes' rims stay pale all round.
- **Openness.** Elsewhere each spot is asked how much of the sky before it the hull leaves open (from 150 ways). Under about a third it is
  near black. The ribs, and what lies behind them down to the lobes, go dark by how many meters a spot lies in from the skin the ribs' backs
  share, so each rib keeps a clean pale back.

**A blue highlight of its own.** The stills' lobes and blades have a soft, broad, blue sheen beside dark flanks. The engine's highlight
turns white against a low sun, metal's too, and covered the blue with gray. So the surface has a `highlight` (its color, strength,
roughness, a ceiling that keeps a blade blue under a low sun, and how dark a paint has none), and the game draws it with `hull_tinted_highlight.gdshader` (`TintedHighlightMaterial`): the
same color at every angle, from the sun alone, none on the black hollows. With strength 0 the picture is the standard material's without
its highlight. The far mesh carries the same entry. No other hull has one; the player's hull sheen setting, a white coat, does not touch it.

**No light but the windows.** They are thin dashes of mixed length in three strengths: full, a tenth and a thirtieth. The drive is gravitic: no thrust, no glow, the lobes' open ends dark.

### In the game

`assets/ships/minbari_sharlin.tres`, catalog id the same, capital class `destroyer` (its 90 s jump recharge). It stands in the Minbari row of
`ship_showcase`, and free flight offers it. Sounds are the other capitals' placeholders. Stealth is M10-T43's.

| | Sharlin |
|---|---|
| Hull points | 90 000; its main beams' damage is taken 2.1 times (`damage_scale`) |
| Main beams (`minbari_neutron_cannon`, role `ac`) | 6 (4 ahead, 2 astern), each 150 (232 with the scale) every 8 s to 9 km, yellow-green |
| Small beams (`minbari_fusion_cannon`, role `af`) | 13 (11 ahead, 2 astern), each 8 every 1.4 s to 3 km, turning 40 deg/s, purple-white |
| Interceptors, electromagnetic pulse, missiles, mines | none |
| Fighters | 15 Nials in three wings of five, the three out in about 40 s, one after another, and all home in about 100 |
| Jump | its own point, 1 500 m ahead of the longest stalk; a 90 s recharge. The mouth is 3 904 m across, twice the ship's height. No jumpgate takes it: it stands taller than the gate's mouth |
| Mass | 1.493e9 kg; its inertia is the build's estimate |
| Drive | gravitic (`gravitic_fraction` 0.5): 7 m/s2 ahead, 3.5 back, 2.6 sideways and up (`data/capitals/handling.json`); it brakes with its bow held |
| Turn build-up: pitch, yaw, roll; top rate; a 180 deg turn | 10.1, 6.4, 12.5 deg/s2; 18 deg/s; 13.9 s by its AI |

- **Targets:** the main beams take capitals first. The small ones keep to small craft: they do not follow the brain's order, take ships before
  capitals, and of the ships in reach one the fewest of the others hold, so they part among a squadron (`Beam::small_craft`,
  `docs/architecture/capital-ships/weapons.md`, "Aim and pick"). With nothing smaller in reach they take a capital.
- **Flown:** the trigger fires the four main beams ahead; the two astern and the small ones fire by themselves.
- **Bay:** everything goes through the one mouth ahead, one way at a time (`HangarTraffic`): Nials along four lanes, two by two, a visitor down
  the middle alone. A Minbari Flyer puts down there, and any craft that fits whose side is not hostile (`data/capitals/ship_docks.json`), kept
  clear of the ship by five boxes. A Nial is let go 125 m out, past the small prongs, and breaks off downward, away from the big bow
  beams; those coming home wait ahead of and below the prongs and are taken in 200 m out (`capitals.json`).
- **The bay's door** opens at once for a launch, for a visitor whose turn it is and for a Nial 1.5 km out, stays open while anyone uses the lane and shuts 10 s
  after (`door_idle_s`). Shut it is hull (`docs/architecture/capital-ships/carrier-launch.md`, "A door that is hull").
- **Beams and the bay** (`beam_lane_m`, `BayBeamLane`): the small prongs' beams, and others, can swing across the lane. While a craft flies in the 380 m
  before the mouth, or is about to, a beam whose line would pass within 18 m of the lane holds its shot or goes off, a pilot's too, and takes
  another target if it has one; nobody leaves or enters until none has burned there for a fifth of a second.
- **Thin parts:** the blades and stalks have collision of their own, so a bolt hits them where they show and passes where they do not
  (`ON_THIN` and `PAST_TIPS` in the test).
- **Balance, measured 2026-12-24, one start each** (asserted fights are M10-T90's): against one Omega it won 3 of 3 (in 33, 62 and 128 s, where
  the plan has 240 to 480), against two 2 of 3, against three 0 of 2. An Omega falls early, by its bridge (1 500 points). Twelve
  Starfuries lost 6 to 8 in ten minutes and left it 65 to 81 % of its hull.
- **No engine light:** `main_plumes = false` in the ship's `.tres`, so nothing is drawn at its three places of push.
- **Tests:** `tests/integration/test_minbari_sharlin.gd`, its bay in `test_sharlin_bay.gd`, the door in `test_sharlin_bay_door.gd` and `test_minbari_sharlin_door.py`; its turn in `test_warship_turns.gd`.
