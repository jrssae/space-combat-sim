# `minbari_sharlin` (M10-T28)

The Minbari Sharlin-class warcruiser at **1 600 m**, drawn from its source model's own shape (`docs/research/stl-as-the-model.md`). Its bow
is the end the long bulbs stand out from. A capital by its budget class. The plan and the decisions are in `docs/milestones/m10/T28.md`.
The look is approved but for the strength of its blue highlight (Q290: 0.15 now, one number, `HIGHLIGHT` in the style).

| What | Where |
|---|---|
| Generator: sections, slices, jump point | `tools/procgen/assets/minbari_sharlin.py` |
| The model in the ship frame, cleaned, thinned, its two halls a side | `tools/procgen/parts/minbari_sharlin_source.py` |
| The halls behind the hangar openings | `tools/procgen/parts/minbari_sharlin_halls.py` |
| Regions, bays, collision | `tools/procgen/parts/minbari_sharlin_hull.py` |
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
| Triangles (capital budget 100 000) | 99 511 built: hull 96 766, halls 1 056, window panes 1 626, less a few slivers |
| Atlas | 4 096 px, 87 cm a texel |
| Textures, high and low set | 56 and 16 MB by the manifest |
| Collision shapes | 332, at most 96 a section; covered 0.993 at 4 m. Of what a shot from outside meets, 98.6 % is within 15 m of the skin; 37 m at worst, at the lobes' open stern ends, which the collision shuts 4 m within each rim |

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

Three, cut at z 558 and 1 052: 39 179, 46 066 and 12 577 triangles, less the panes (faces a plane cuts count twice). No window field and no hangar is cut. The ship has no natural joint
there: the planes cross the fins, vanes and stern bulbs, 909 faces at the aft plane.

### Sections

Fourteen, each one break-up chunk: `bow`, `bridge` (the dish and its neck), `core`, `reactor`, `tail`, `dorsal`, and `bay`, `ventral`,
`side_vane` and `aft_vane` on each side. The bow is plain structure with 14 % of the points: the ship fights bow-on, so its nose takes most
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

### Hangars

The two aftmost openings between the upper ribs, each side. Clear mouths face on and a run of 61 m from the lip to the back wall, 57 m of it clear before the inner door's frame:

| Hall | Clear mouth, width by height | Room to spare round a Nial (16 m long, 7.4 m span) | Round a Flyer |
|---|---|---|---|
| `bay_aft` | 29 by 17 m | 4.0 m | 3.8 m |
| `bay_fore` | 25 by 16.5 m | 4.0 m | 2.5 m |

The clear mouth is a box; the oval rim cuts its corners, so 92 % of it is open. The rooms to spare are measured to the rim itself.


The model's own pockets are 12 to 40 m deep with a slanted floor. Each is carried on inboard: a throat from the pocket's rim to a framed door,
and behind it a room with frames, deck strips, lockers and a shut inner door 84 m off the middle plane. The room lies wholly inside the clear
box, because the framework puts just the faces in that box out of the sun's light; a wall half in it shows light and dark wedges.

### Far mesh

6 606 triangles, used from 12.6 km (13.5 m a pixel). Outline match 0.95. The shared thinning cannot reach its target on a hull with
so many slots, and wore down the blades and stalks instead (up to 54 m), while the many small windows ran into white patches. So this hull asks for
more (`FAR_CARE`, `far_mesh.FarCare`): its outermost points are held where they are, with one more every 32 m within 123 m of each
(`held_points`), so no blade thins to a neck under its tip; and the paint is weighed by surface. Every tip stays within 3 m. The model's
ribs and lobes are sheets drawn on one side with nothing behind them: cut as they are they came out as a sieve of 3 300 holes, dark back layers
showing through as dots and six times the triangles. `far_backing.with_backs` puts a back behind each. Of the other hulls only the
Asimov asks for a back; theirs are made as before.

### Wireframe

The skin's ribs, rings and teeth are a solid patch of lines at the HUD's size. The wire mesh (3 376 triangles) draws the big shapes alone: the
lobes as smooth tubes along their measured curves, the blades and vanes as flat ribbons between their edges, a fin, a pod, the dish and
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
| Hull points | 58 000; its main beams' damage is taken 1.55 times (`damage_scale`) |
| Main beams (`minbari_neutron_cannon`, role `ac`) | 6 (4 ahead, 2 astern), each 150 (232 with the scale) every 8 s to 9 km, yellow-green |
| Small beams (`minbari_fusion_cannon`, role `af`) | 13 (11 ahead, 2 astern), each 8 every 1.4 s to 3 km, turning 40 deg/s, purple-white |
| Interceptors, electromagnetic pulse, missiles, mines | none |
| Fighters | 15 Nials in three wings of five, out in about 20 s and home in about 50 |
| Jump | its own point, 1 500 m ahead of the longest stalk; a 90 s recharge. The mouth is 3 904 m across, twice the ship's height. No jumpgate takes it: it stands taller than the gate's mouth |
| Mass | 1.493e9 kg; its inertia is the build's estimate |
| Drive | gravitic (`gravitic_fraction` 0.5): 4 m/s2 ahead, 2 back, 1.5 sideways and up (`data/capitals/handling.json`, Q320); it brakes with its bow held |
| Turn build-up: pitch, yaw, roll; top rate; a 180 deg turn | 35, 22, 44 deg/s2; 27 deg/s; 8.4 s by its AI, 8.1 s by hand: 75 % of the raider carrier's |

- **Targets:** the main beams take capitals first. The small ones keep to small craft: they do not follow the brain's order, take ships before
  capitals, and of the ships in reach one the fewest of the others hold, so they part among a squadron (`Beam::small_craft`,
  `docs/architecture/capital-ships/weapons.md`, "Aim and pick"). With nothing smaller in reach they take a capital.
- **Flown:** the trigger fires the four main beams ahead; the two astern and the small ones fire by themselves.
- **Bays:** a Nial leaves and lands through each of the four side openings. Minbari Flyers put down there too, and any craft that fits whose
  side is not hostile (`data/capitals/ship_docks.json`), kept clear of the fins, vanes and pods by five boxes.
  Craft coming home are taken in, and wait, 110 m out and more (`approach_m` in `capitals.json`), outside the widest blades.
- **Thin parts:** the blades and stalks have collision of their own, so a bolt hits them where they show and passes where they do not
  (`ON_THIN` and `PAST_TIPS` in the test).
- **Balance, measured 2026-12-24, one start each** (asserted fights are M10-T90's): against one Omega it won 3 of 3 (in 33, 62 and 128 s, where
  the plan has 240 to 480), against two 2 of 3, against three 0 of 2. An Omega falls early, by its bridge (1 500 points). Twelve
  Starfuries lost 6 to 8 in ten minutes and left it 65 to 81 % of its hull.
- **No engine light:** `main_plumes = false` in the ship's `.tres`, so nothing is drawn at its three places of push.
- **Tests:** `tests/integration/test_minbari_sharlin.gd`; its turn in `test_warship_turns.gd`.
