# Faction fighters (M10-T38 to T42)

The other factions' fighters as pooled AI fighters: each a generator held to the 90 % rule against its reference STL, a
`ShipSpec`, a catalogue entry, a pilot profile and a seeded fight against Starfuries. What they share is in
`tools/procgen/assets/faction_fighter.py` (mass and inertia from the hull, chunks with joints, the files a pooled fighter
writes, the half-size low texture set of Q52) and the generic lofts and boxes of `tools/procgen/parts/frazi.py` (`wing_loft`,
`lens_body`, `hex_loft`, `fitted_box`, `oval_nozzle`, `canted_fin`, `retro_port`), with `tools/procgen/parts/sentri.py`'s
slab bent across the span (`SpanStation`, `span_loft`, `span_boxes`) and oval loft. The Earth Alliance's own fighters are in
`docs/assets-starfury.md`, the Delta-V in `docs/assets-raider.md`.

## Frazi (`narn_frazi`, M10-T38)

The Narn Frazi heavy fighter (Q102: on par with the Starfury). `tools/procgen/assets/narn_frazi.py` places parts from
`parts/frazi.py` in the Frazi's paint on the Narn texture pack (`styles/narn_frazi.py`), the surface drawn by
`layouts.frazi()`. Outputs: `narn_frazi.glb`, its four maps and their `_low` set, the OBJ, five chunks, `hardpoints.json`,
`manifest.json`. Game side: `assets/ships/narn_frazi.tres`, `assets/weapons/frazi_gun.tres`, `assets/ai/narn_fighter.tres`,
the catalogue entry `narn_frazi` (faction `narn`, role fighter, finalized, pooled, look sheet `pool`), parked in
`ship_showcase`'s row 5. No carrier launches it yet (the G'Quan's launches are T17).

- **Reference.** `references/Narn_Fighter.stl` at 16.8 m (Q67; the older 17.53 m is superseded), mapping
  `--right=-x --up=+z --aft=+y`, the bow at the barrels' muzzles. The authored frame is the reference's ship frame: the muzzles
  at z = 0, +z aft, x and y on its box centre (the wing's plane at y = 0.2); `manifest.centroid_offset` is (0, 0.248, 8.917).
- **Shape.** A flat arrowhead 16.8 m long, 8.42 m across, 3.5 m tall: a lens-section body (1.2 m on the centre line, 0.2 m at
  its corners, z = 8.95) with a thin wedge-section prong ahead of each corner and one behind; the cockpit in the forward notch
  (a six-sided loft, its two roof faces glass, its tub running on under the belly to z = 8.3); a gun housing either side with a
  2.95 m barrel and a retro port in its face; a round tank under each wing root; in the aft notch two engine boxes, each with a
  flat oval nozzle, and the spine between them; a hexagonal fin through each aft prong, canted out above the wing and in below
  (from ahead a shallow ">"); each barrel's muzzle bored (below). 3 408 triangles.
- **Fidelity (the 90 % rule).** Top 0.957, side 0.965, front 0.928; length 1.000, width 1.000, height 1.001 of the model's
  (`.venv/bin/python3 -I tools/refview/compare.py references/Narn_Fighter.stl narn_frazi --length 16.8 --right=-x --up=+z
  --aft=+y`; overlays in `references/screenshots/M10-T38 Frazi/compare/`). Fighters need no per-part sections.
- **Hardpoints.** `muzzles` `left` and `right` at the barrels' tips along -Z (they take turns). **Each barrel is bored**
  (2026-11-30): the sleeve's face is chamfered (0.03 m) round a round bore 0.13 m across (about 40 % of the sleeve's 0.32 m) and
  0.30 m deep, a dark barrel (`bore`) whose floor glows faintly (`gun_glow`, the throats' orange at 0.8); the muzzle sits at the
  bore's mouth, where it was (it moved under 1 cm with the centroid). A `weapons` mount `guns`
  (kind `gun`, weapon `frazi_gun`, both muzzles), checked against `loadouts.json` by `core/loadout.problems` (the hull tasks'
  check; `fighter_gun` now maps to a `gun` mount); two `pods` `l` and `r`: the main at each oval nozzle's exit, the retro in
  each housing's face; twelve cosmetic `rcs` ports (up, down and outboard at each prong's front, up and down at each wing
  corner, outboard at each aft prong) whose pilot tags cover every turn; `nav_lights` red and green past the wing corners,
  white on the body behind the canopy, a lamp over it, the cabin glow at the eye; `cockpit_camera` under the canopy; the
  centre of mass trimmed onto the nozzles' line.
- **Collision.** 28 primitives named by part: the body, the cockpit's nose and tub, the spine, each wing in six boxes (two
  along the forward prong, the panel, two along the aft prong, the corner), each fin's upper and lower plate, the housings,
  the engines, the tanks and barrels as capsules. They hold every surface sample within 0.15 m and leave the notches, the
  space ahead of the leading edges, behind the trailing edges and between the fins free.
- **Chunks.** `hull`, `wing_l`, `wing_r` (a wing and its fin), `engine_l`, `engine_r`, each with its textured mesh cut from the
  hull's and its `joint`: a wing where it leaves the body (x = +-1.8, the delta damage layout's line), an engine at its front
  face, the hull on the centre of mass. The `ShipSpec`'s `damage_layout` is `delta`.
- **Look** (repainted from its own stills in M10-T95, Q114; judging it is (H)). On the Narn pack's wear (chipped edges, grime,
  streaks; the subtle seams of every hull after Q69, plates sized for a 17 m hull): a mid green frame (`GREEN` #3E7A4A, the
  `hull` role: the outline's band 0.5 m wide, the prongs, the cockpit and the spine) round a pale grey panel (`PALE` #BEBEB8) on
  the top and the belly, from behind the canopy (its front edge swept forward outboard) to the aft prongs' roots, a dark grey
  line (`LINE` #3A3C3E, 0.12 m) between them, and one bold orange chevron a side on the panel (`CHEVRON` #E8723A, 0.35 m, its
  point outboard). The fins wear the same scheme (a pale panel in a green border and line), and a **red light falls on their
  inner faces** (`FIN_LIGHT` #FF3020 at 3.0): two flood lamps at each fin's root by the engines, one above the wing and one
  below, 0.55 m inboard and shining out at it, baked as glow on the face toward the other fin and the hull only (`fin_lamps`,
  `Marking.flood`, the Nial's rim glow's way); brightest at the root, fading toward the tips and the edges (range 3 m). Gun
  housings, engine boxes and tanks in gunmetal (`GUNMETAL` #62655F, the `hull_panel` role); dark glass, dark metal nozzles with
  orange-white throats, soot behind the nozzles and retro ports. No livery. Before and after:
  `references/screenshots/M10-T95 Frazi paint/sheet_before_after.png`; the fin light: `sheet_fin_falloff.png` beside it.
- **Budget (Q38, a fighter).** 3 408 triangles of 40 000. One 2 048 px atlas with a 4 096 px normal map: 29.3 MB of 32. The
  low set is a mip level down, its glow map included (Q52): 7.3 MB of 10. **Video memory measured** (oscar: Radeon R9 200 /
  Tahiti, RADV, `forward_plus`, 1920x1080, the game's scene with and without the model): 29 MB with the high set, about 7 MB
  with the low.
- **Mass and inertia from the hull.** The hull's area (311 m2) at the Starfury's areal density (its 48 t over its hull's
  578 m2: 83 kg/m2) gives 25.8 t; the inertia is that mass spread evenly over the visible skin: (384 100, 476 500, 110 200)
  kg m2 (the gun bores' walls added 0.3 %; the torques were rescaled with it). The `ShipSpec` carries both.
- **Flight next to the Starfury's** (Q102: near its acceleration and turn rates, a little heavier to fly and slower to turn,
  retros 50 to 60 % of main):

  | | Frazi | Starfury |
  |---|---|---|
  | mass | 25.8 t | 48 t |
  | main thrust | 2 x 348.3 kN: 27.0 m/s2 (90 %) | 4 x 360 kN: 30 m/s2 |
  | retro thrust | 2 x 191.6 kN: 14.9 m/s2 (55 % of main) | 30 m/s2 (100 %) |
  | lateral RCS | 348.3 kN: 13.5 m/s2 | 720 kN: 15 m/s2 |
  | turn-in (pitch, yaw, roll) | 1.33, 1.33, 2.67 rad/s2 (85 %) | 1.57, 1.57, 3.14 rad/s2 |
  | top rates | 54, 54, 81 deg/s | 60, 60, 90 deg/s |
  | fuel | 13.9 t (ten minutes of mains) | 28.8 t |
  | hull | 320 | 300 |
  | gun | 10 a bolt (T03 12, trimmed 2026-11-29, Q102), two barrels taking turns every 0.15 s (67/s for a burst), 33/s sustained | 10 a bolt every 0.125 s (80/s), about 36/s sustained |

- **The gun.** `frazi_gun` keeps T03's cycle (0.3 s a barrel) but its damage is trimmed from 12 to 10 a bolt (2026-11-29, Q102): its row now says `barrels: 2` and names its
  `.tres`, as `pulse_cannon_ef`'s does. The two barrels take turns, a bolt every 0.15 s, and the capacitor (200, 12 a bolt,
  40 a second) holds the sustained rate to 10 per 0.3 s, 33/s against the Starfury's 36. White bolts tinted pale green
  (`fighter_bolt_frazi.tres`, maintainer 2026-11-30), 1 000 m/s, converging at 600 m (the barrels are 2.9 m apart).
- **Pilot.** `narn_fighter`: the allied Starfury pilot's skill (0.7) and aim, a little more aggressive (0.6), retreats below
  20 % hull, on the Starfury's tactics.
- **The fight.** `tests/integration/test_narn_frazi_fight.gd` (a slow file): four Frazis against four allied Starfuries, 4 km
  apart, both engaging at will, seven sim minutes headless with the low-attention tier off. Seed 1: the Frazis 4-1 (kills at
  276, 293, 393 s); seed 2: 4-2 (263, 329 s); seed 3: the Starfuries 4-2 (142, 212 s). Starfuries against renegade Starfuries
  in the same fixture went 0-4, 4-2 and 3-3 over the same seeds (in fifteen minutes), so on par holds. Fights left alone settle into long tail chases neither side closes (an AI
  matter, not the Frazi's). The test keeps the tier off because of its 6x speed-up, not the Frazi: the tier's think and beat
  rates are counted in physics ticks, so at `Engine.time_scale` 6 a tier pilot thinks every 2 s of sim time and never fires
  (no tier shot at all, Frazis and renegade Starfuries alike, while the rows close to 25 m; at 1x, or with `tier_brain_hz`
  and `tier_hz` raised six times, they fire and hit as usual).
- **The trim (2026-11-29, Q102).** At 12 the Frazis took 4 of 6 against the Starfuries and 72 % of the hits against the Sentris
  (hull 430), ahead in 8 of 9 fights. Measured with the tier off, seven sim minutes at 6x, 6 against 6 on seeds 101 to 106
  (Sentri also 4 against 4 on seeds 1 to 3); no side is wiped out in most fights, so "ahead" is more survivors at the limit.
  At 11: against Starfuries 3 fights ahead, 1 behind, 2 level, mean survivors 5.2 to 4.2, 58 % of the hits; against Sentris
  6 against 6, 5 ahead, 1 level, 5.8 to 2.5, 68 %, and 4 against 4, 3 ahead, 4.0 to 1.3, 73 %. At 10 (chosen, the floor): against
  Starfuries 4 ahead, 1 behind, 1 level, 5.5 to 4.2, 65 %; against Sentris 6 against 6, 5 ahead, 1 level (one fight decided for
  the Frazis, none for the Sentris), 5.7 to 2.7, 67 %, and 4 against 4, 3 ahead, 4.0 to 1.3, 75 %. Damage barely moves the
  Sentri matchup: the Frazis land about twice the Sentris' hits, so the gap is in aim and fire time, not damage, and 10 is not
  enough for balance there (a hull, rate or pilot change is the next lever, the maintainer's call).
- **The tier's term** (`tier_hit_scale` 3.3, kept at damage 10: full fidelity 3 of 6 Frazi wins, 606 hits against 639; tier at 3.3 also 3 of 6, 363 against 360; 2.8 gives 1 of 6, 3.8 gives 1, 4.3 gives 5. Originally, fitted as M7-T16 refit the raider's, §17.14): six Frazis against six allied
  Starfuries 1.8 km apart, both on their own pilots, 60 s at 20 km from the player (`TierWorld`), the tier against full
  fidelity on fit seeds 101 to 106 (the fairness and fight tests use 1 to 3), the Starfury at its 2.3. Full fidelity: the
  Frazis win 4 of 6, Frazi hits 608 against the Starfuries' 578, mean hull loss 0.50 and 0.68. Tier, by the Frazi's term:

  | term | Frazis win | Frazi hits | Starfury hits | hull loss (Frazi, Starfury) |
  |---|---|---|---|---|
  | 2.3 | 4 of 6 | 313 | 347 | 0.30, 0.35 |
  | 2.8 | 4 of 6 | 308 | 349 | 0.30, 0.34 |
  | 3.3 | 4 of 6 | 345 | 373 | 0.32, 0.38 |
  | 3.8 | 5 of 6 | 346 | 358 | 0.31, 0.38 |

  3.3 is the largest term that keeps full fidelity's win share (3.8 tips a seed), and the Frazis' share of the hits rises
  with the term toward full fidelity's 51 % (47 % at 2.3, 48 % at 3.3). Like the
  raider's, the term barely moves the Frazi's hits (its close shots already roll near certain). Both sides land about 60 % of
  their full-fidelity hits in this small fight (the Starfury on its own fitted term too), a tier matter, not the Frazi's. One
  schedule: `delayed` is the threaded step's bit-for-bit reference.
- **Tests.** `tools/procgen/tests/test_narn_frazi.py` (17: files, the low set's sizes, budget, the look's paint, dimensions,
  the 90 % compare where the model is present, frames, exact x symmetry, chunks and joints, engines, guns and the loadout, RCS
  terms, eye and lights, mass and inertia, collision coverage and what it leaves free, determinism by SHA-256);
  `tests/unit/test_narn_frazi.gd` (catalogue, combat numbers against T03, flight against the Starfury, mass and inertia
  against the hardpoints, the thruster layout and chunks); the pilot in `tests/unit/test_ai_profile.gd`; the fight.
- **Sheets.** `references/screenshots/M10-T38 Frazi/`: `look_sheet.png` (14, 30 and 150 m, lit and from behind, the square
  views, the rear quarter, the low set), `showcase_row5.png`. Judging the look is (H).
- **Known limits.** Faces buried in other parts (the cockpit's roof inside the body, the wing lofts' caps where they meet)
  still take atlas space. The reference's small parts are simplified: the engine boxes' teeth and top vents, the housings'
  corner ports (one retro each is built), the canopy's frame.

## Sentri (`centauri_sentri`, M10-T38)

The Centauri Sentri medium fighter (Q102: on par with the Starfury, nimbler). `tools/procgen/assets/centauri_sentri.py` places
parts from `parts/sentri.py` (and the Frazi's `fitted_box`, `hex_loft`, `chamfered_box`, `retro_port`) in the Sentri's paint on
the Centauri texture pack (`styles/centauri_sentri.py`), the surface drawn by `layouts.sentri()`. Outputs: `centauri_sentri.glb`,
its four maps and their `_low` set, the OBJ, five chunks, `hardpoints.json`, `manifest.json`. Game side:
`assets/ships/centauri_sentri.tres`, `assets/weapons/sentri_gun.tres`, `assets/ai/centauri_fighter.tres`, the catalogue entry
`centauri_sentri` (faction `centauri`, role fighter, finalized, pooled, look sheet `pool`), parked in `ship_showcase`'s row 5
behind the Frazis. No carrier launches it (Q49: the Primus has no bays); scenarios place it.

- **Reference.** `references/Centari_Sentri_Fighter.stl` at 22.25 m, mapping `--right=+y --up=+z --aft=+x`, the bow at the
  horns' tips. The authored frame is the reference's ship frame: the horns' tips at z = 0, +z aft, x and y on its box centre;
  `manifest.centroid_offset` is (0, 0.47, 13.46).
- **Shape.** A crescent 36.04 m across, 22.25 m long, 9.45 m tall: a slab bent into an arc across the span (2.1 m thick and
  3.3 m up at the root, thinning to 0.1 m and drooping to -4.7 m at the horns), flat fore and aft, cut to the crescent's
  outline, built as sections across the span (`SpanStation`: leading and trailing edge, belly and top, measured off the STL every
  0.5 to 1 m). Each section's edges are thinned as the reference's are: a 0.15 m lip under a face sloping up to the top 0.6 to
  1.1 m behind the leading edge, the belly sloping up to a 0.08 m trailing edge over its last 0.6 to 1.2 m; inboard of x = 4 the
  root ends square in the rear bay. On the root the pod fuselage (a six-sided loft 4 m across, its canopy the roof of the nose,
  tapering to a point at the stern), a strut under its nose; a gun barrel each side at x = 7.1 (its muzzle 4 m ahead of the
  leading edge, a flash suppressor's bulb, the breech in the wing) under an oval fairing on the crescent's top; four engine bells
  in the rear bay (x = 1.05 and 2.96), a retro port ahead of each in the leading edge's face; under the root a belly tray on two
  slanted walls, the gap between them and the crescent open from ahead, as on the reference; each barrel's muzzle bored (below). 5 018 triangles.
- **Fidelity (the 90 % rule).** Top 0.987, side 0.965, front 0.962; length 1.000, width 1.000, height 0.999 of the model's
  (`.venv/bin/python3 -I tools/refview/compare.py references/Centari_Sentri_Fighter.stl centauri_sentri --length 22.25 --right=+y
  --up=+z --aft=+x`; overlays in `references/screenshots/M10-T38 Sentri/compare/`). The thin crescent's front view needed the
  sections' top and belly at their extremes over the chord, not their medians, and the belly tray's walls as wedges. Fighters
  need no per-part sections.
- **Hardpoints.** `muzzles` `left` and `right` at the barrels' tips along -Z, 14.2 m apart (they take turns). **Each barrel is
  bored** (2026-11-30): the slim tip's face is chamfered (0.03 m) round a round bore 0.11 m across (about 40 % of the tip's
  0.28 m) and 0.30 m deep, a dark barrel (`bore`) whose floor glows faintly (`gun_glow`, the throats' pink-white at 0.8); the
  muzzle sits at the bore's mouth, where it was. A `weapons` mount
  `guns` (kind `gun`, weapon `sentri_gun`, both muzzles), checked against `loadouts.json` by `core/loadout.problems`; four
  `pods` `lo`, `li`, `ri`, `ro`, each a bell's exit for the main and a retro port in the leading edge's face; twelve cosmetic
  `rcs` ports (up, down and outboard at the nose, up and down near each horn's tip, outboard at the rear bay's corners) whose
  pilot tags cover every turn; `nav_lights` red and green just past the horns' tips, white on the pod's back, a lamp over it, the
  cabin glow at the eye; `cockpit_camera` under the canopy; the centre of mass trimmed onto the bells' line.
- **Collision.** 32 primitives named by part: the deck's root and its two outer strips, three boxes along each inner wing and
  five along each horn, the pod's nose, middle and tail, the fairings, the tray, the walls, the strut, the engine bells, the
  barrels as capsules. The crescent's boxes are tilted to its droop across the span but square fore and aft: turned to the
  sweep as well, a box stands far taller than the slab from ahead (the first build's covered 175 m2 seen from ahead against the
  hull's 71 m2; these cover 79). They hold every surface sample within 0.15 m and leave the crescent's hollow ahead of the root,
  the space ahead of the horns and behind the trailing edge free.
- **Chunks.** `hull` (the deck, the pod, the engines, the tray), `wing_l`, `wing_r` (an inner wing with its gun and fairing),
  `horn_l`, `horn_r`, each with its textured mesh cut from the hull's and its `joint` at the section where it leaves its
  neighbour (x = +-4.5 and +-11), the hull on the centre of mass. The `ShipSpec`'s `damage_layout` is `delta`.
- **Look** (Q102; judging it is (H)). Dark purple-maroon plating (#4E2242) on the Centauri pack's glossy, clean finish (the
  subtle seams after Q69, plates sized for a 22 m hull, in strips across the crescent); twelve ribs a side fanning out across the
  crescent from the centre of its leading edge's arc, top and belly, standing proud in the plating but unpainted (Q113, 2026-11-30:
  the gold stripes across the faces went, neither the show nor the fan renders have them); the leading edge's face a row of dark
  bays framed in gold-bronze (#A67C3A), the ribs its posts, the reference's box frames; dark glass, dark metal bells with the Centauri
  drives' pink-white throats, soot behind the bells and round the retro ports. No livery.
- **Budget (Q38, a fighter).** 5 018 triangles of 40 000. One 2 048 px atlas with a 4 096 px normal map: 29.3 MB of 32. The
  low set is a mip level down, its glow map included (Q52): 7.3 MB of 10. **Video memory measured** (oscar, `forward_plus`, the
  look scene with and without the ship): 30 MB with the high set on the Radeon R9 200 (Tahiti, RADV); 29 MB high and 7 MB low on
  llvmpipe.
- **Mass and inertia from the hull** (as the Frazi's). The hull's area (1 164 m2) at the Starfury's areal density gives
  96.7 t (96.6 t before the gun bores' walls), twice the Starfury's 48 t: the crescent is 36 m across and up to 2 m thick. The
  inertia is that mass spread evenly over the visible skin: (2 474 600, 9 831 400, 8 636 300) kg m2; the thrusts and torques were
  rescaled with the bores so every flight figure stays the same share of the Starfury's. The `ShipSpec` carries both; thrust and torques are set from them,
  so it flies to its accelerations, not its weight.
- **Flight next to the Starfury's and the Frazi's** (Q102: near the Starfury's acceleration and turn rates, nimbler, retros 50 to
  60 % of main):

  | | Sentri | Starfury | Frazi |
  |---|---|---|---|
  | mass | 96.7 t | 48 t | 25.8 t |
  | main thrust | 4 x 725.3 kN: 30 m/s2 (100 %) | 4 x 360 kN: 30 m/s2 | 2 x 348.3 kN: 27.0 m/s2 (90 %) |
  | retro thrust | 4 x 398.9 kN: 16.5 m/s2 (55 % of main) | 30 m/s2 (100 %) | 14.9 m/s2 (55 % of main) |
  | lateral RCS | 1 450.5 kN: 15 m/s2 | 720 kN: 15 m/s2 | 348.3 kN: 13.5 m/s2 |
  | turn-in (pitch, yaw, roll) | 1.80, 1.80, 3.61 rad/s2 (115 %) | 1.57, 1.57, 3.14 rad/s2 | 1.33, 1.33, 2.67 rad/s2 (85 %) |
  | top rates | 66, 66, 99 deg/s (110 %) | 60, 60, 90 deg/s | 54, 54, 81 deg/s |
  | fuel | 58 t (ten minutes of mains) | 28.8 t | 13.9 t |
  | hull | 430 (Q102; T03's 240) | 300 | 320 |
  | gun | 8 a bolt, two barrels taking turns every 0.125 s (64/s for a burst), 32/s sustained | 10 every 0.125 s (80/s), about 36/s sustained | 12 every 0.15 s (80/s), 40/s sustained |

- **The gun.** `sentri_gun` keeps T03's numbers (8 every 0.25 s a barrel): its row now says `barrels: 2` and names its `.tres`.
  The two barrels take turns, a bolt every 0.125 s, and the capacitor (200, 8 a bolt, 32 a second) holds the sustained rate to
  8 per 0.25 s. Orange-red bolts (`fighter_bolt_sentri.tres`, maintainer 2026-11-30), 1 000 m/s, converging at 1 000 m: the barrels are 14.2 m
  apart, so at the Frazi's 600 m the bolts crossed early in the pilots' 500 to 1 800 m gun runs (1 000 m lands 19 % more hits
  than 600 m in the fit's fights; 1 400 m about the same as 1 000).
- **Pilot.** `centauri_fighter`: the allied Starfury pilot's skill (0.7), aim, aggression (0.5) and retreat line (25 %), a little
  readier to evade (1.0 against 0.9), on the Starfury's tactics.
- **The hull** (Q102, 2026-11-29). At T03's 240 the Starfuries won every fight: the crescent is a big target (in six-a-side
  fights the Starfuries land 775 hits on Sentris where they landed 578 on Frazis) and a Sentri died to 24 Starfury bolts where a
  Starfury takes 38 of its; tightening the crescent's collision (175 to 79 m2 seen from ahead) and the guns' convergence (600 to
  1 000 m) did not change that. The maintainer raised the hull for parity, the gun and the mass kept; the value is tuned on the
  fit seeds 101 to 106 (six Sentris against six allied Starfuries 1.8 km apart, both on their own pilots, 60 s at 20 km from the
  player in `TierWorld`, full fidelity):

  | hull | Sentris win | Sentri hits | Starfury hits | hull loss (Sentri, Starfury) |
  |---|---|---|---|---|
  | 240 | 0 of 6 | 455 | 775 | 0.90, 0.34 |
  | 330 | 1 of 6 | 530 | 843 | 0.71, 0.39 |
  | 380 | 2 of 6 | 608 | 872 | 0.64, 0.45 |
  | **430** | **3 of 6** | 608 | 811 | 0.52, 0.45 |
  | 480 | 4 of 6 | 661 | 843 | 0.49, 0.49 |

  430 splits the fit's fights evenly, as the Frazi's 320 does.
- **The fight.** `tests/integration/test_centauri_sentri_fight.gd` (a slow file): four Sentris against four allied Starfuries,
  4 km apart, both engaging at will, seven sim minutes headless with the low-attention tier off (as the Frazi's, for the tier's
  tick-counted rates). At 430: seed 1, two Sentris lost (244 and 250 s), the Sentris 1 550 hull lost to the Starfuries' 440;
  seed 2, the Starfuries win (all four Sentris lost by 229 s, two Starfuries with them); seed 3, a Starfury lost at 117 s and the
  Sentris ahead at the end (550 lost against 764). Close, as Starfury against Starfury is.
- **The tier's term** (`tier_hit_scale` 2.3, the Starfury's own, refitted at the 430 hull as the Frazi's at `Engine.time_scale`
  1, on the same fit fights; full fidelity: the Sentris win 3 of 6 with 43 % of the hits). Tier, by the Sentri's term:

  | term | Sentris win | Sentri hits | Starfury hits | hull loss (Sentri, Starfury) |
  |---|---|---|---|---|
  | 1.3 | 1 of 6 | 264 | 353 | 0.23, 0.20 |
  | 1.8 | 1 of 6 | 286 | 369 | 0.24, 0.21 |
  | 2.3 | 3 of 6 | 352 | 324 | 0.21, 0.26 |
  | 2.8 | 4 of 6 | 351 | 361 | 0.23, 0.26 |

  2.3 is the only term that keeps full fidelity's win share (1.8 and below lose two seeds, 2.8 tips one); the Sentris' hit share
  there (52 %) runs above full fidelity's 43 %. As in the Frazi's fit, both sides land about half their full-fidelity hits in
  this small fight, a tier matter, not the Sentri's. (At the 240 hull the term fitted 1.8.)
- **Tests.** `tools/procgen/tests/test_centauri_sentri.py` (18: files, the low set's sizes, budget, the look's paint and gold lattice with no gold on the faces,
  dimensions, the 90 % compare where the model is present, the crescent's droop, frames, exact x symmetry, chunks and joints,
  engines, guns and the loadout, RCS terms, eye and lights, mass and inertia, collision coverage and what it leaves free,
  determinism by SHA-256); `tests/unit/test_centauri_sentri.gd` (catalogue, combat numbers against T03, the bolts' colour, the
  tier term, flight against the Starfury, mass and inertia against the hardpoints, the thruster layout and chunks); the pilot in
  `tests/unit/test_ai_profile.gd`; the fight.
- **Sheets.** `references/screenshots/M10-T38 Sentri/look_sheet.png` (three quarters at 25, 50 and 150 m lit, 50 m from behind
  the ship, top, front, side, below, the low set at 25 m). The desktop was not drawing when it was taken (a window there ran at
  one frame a second and every shot repeated the first), so the shots are llvmpipe in a nested X server: geometry and paint, not
  the GPU's shading. Judging the look is (H), on the GPU.
- **Known limits.** The reference's leading edge is an open box frame (bays you can see into) and its rear bay is open round
  the engines; both are built solid, the bays painted. The gun mounts' arcs, the bay's frames and the small fittings in the
  leading edge are left out. The caps where the deck, the inner wings and the horns meet still take atlas space.

## Nial (`minbari_nial`, M10-T39)

The Minbari Nial heavy fighter (Q106: superior to the Starfury). `tools/procgen/assets/minbari_nial.py` places parts from
`parts/nial.py` in the Nial's paint on the Minbari texture pack (`styles/minbari_nial.py`), the hexagonal grid drawn by
`layouts.nial()` on the reusable `layouts.hex_skin()` (Q45; the Sharlin, White Star, Victory and Flyer can wear it too). Outputs:
`minbari_nial.glb`, its four maps and their `_low` set, the OBJ, four chunks, `hardpoints.json`, `manifest.json`. Game side:
`assets/ships/minbari_nial.tres`, `assets/weapons/nial_fusion.tres`, `assets/ai/minbari_fighter.tres`, the catalogue entry
`minbari_nial` (faction `minbari`, role fighter, finalized, pooled, look sheet `pool`), parked in `ship_showcase`'s row 5 behind
the Sentris, `heavy_fighter_death`. No carrier launches it yet (the Sharlin's and the White Star's launches are T17). Its stealth
(Q13) waits for T04 and T43.

- **Reference.** `references/Minbari Liara fighter.stl` at 22.23 m (the file's "Liara" is the Nial, Q49), mapping
  `--right=-x --up=+z --aft=+y`: **the rounded, petalled bulb is the bow and the forked blades the stern** (the maintainer, Q113,
  from `references/screenshots/M10 fighter review/nial_orientation.png`; T39 had it fork first, mapping `+x +z -y`, reading the one
  dark still's beams as the Nial's own fire). The tables are written in the measured frame (the reference's ship frame from the
  fork's tips at z = 0 towards the bulb, x and y on its box centre; the hull is built round an axis 0.043 m below it) and `turned`
  end for end into the build frame (the needles' points at z = 0, +z aft). `manifest.centroid_offset` is (0, -0.055, 9.19).
- **Shape.** Three-fold round the axis, as the reference: every part but the body is laid out in a radial plane (`parts/nial.py`:
  `RadialStation` lofts at constant z through a unit ring, flat `plate`s, the `body` of revolution). The body, a 16-sided spindle
  2.5 m across near the bow, twelve petals round the bulb and a mid-blue cap on its nose, its pointed tail sheathed in the glowing
  drive; four rails along it (up, down, and down and out at -30 and 210 degrees), octagons growing towards the bow, aft the upper
  and lower curving up into the fork whose two thin blades fill the curve, the side ones running aft as prongs; three fins at 120
  degrees (90, -30, 210), each a 0.15 m plate with a glowing rim along its outer edge and a leaf across its tip (the fin pods; the
  leaves' section a gull, a ridged lens with thin wings drooping to the axis, measured off the reference); twin spindles under the
  lower leaves and on the top leaf's nose; a small leaf on each rail behind the fins (the side ones with twin spindles); two
  spikes down and aft under the body; a needle forward from each lower leaf past the bulb (the bow-most points); the three gun rails' bow ends bored (below). 13 096 triangles.
- **Fidelity (the 90 % rule).** Top 0.983, side 0.982, front 0.952 (with the bores; bulb first before them 0.984, 0.983, 0.951); length 1.000, width 0.999, height 0.999 of the model's
  (`.venv/bin/python3 -I tools/refview/compare.py "references/Minbari Liara fighter.stl" minbari_nial --length 22.23 --right=-x
  --up=+z --aft=+y`; overlays in `reports/refs/minbari_nial/compare/`; before Q113, fork first: 0.984, 0.984, 0.952). The front view needed the leaves' gull section
  (a plain lens scored 0.888). Fighters need no per-part sections.
- **Hardpoints** (Q113: everything with a direction follows the bulb). Three `muzzles` `top`, `left`, `right` just ahead of the
  bow ends of the three rails 120 degrees apart round the bulb (90, -30, 210; the maintainer during the fix round, Q113: the
  guns are in those three tubes round the cockpit window, the lower rail at 270 carries none), 1.51 m out from the axis, firing
  along -Z (a fusion cannon in each, taking turns; T39 had them in the fins' pods). **Each gun rail is bored** (2026-11-30): its
  rounded bow tip is cut back 0.08 m to a face with a 0.8 chamfer, and a round bore 0.30 m across (about 40 % of the rail's
  0.71 m depth there) runs 0.30 m into it, a dark barrel (`bore`) whose floor glows faintly (`gun_glow`, the rims' violet at
  0.8; the parts `bore_top`, `bore_r`, `bore_l`); deeper, the fins' bow edges would show through the floor. The muzzle sits 0.02 m
  ahead of the bore's mouth (0.08 m aft of the solid tip's). The rails' collision and burial tests stay the whole rail's, so
  the bores change neither; a `weapons` mount `guns` (kind
  `gun`, weapon `nial_fusion`), checked against `loadouts.json` by `core/loadout.problems`; two `pods` `l` and `r`, the main at
  the glowing drive's point inside the fork (gravitic: no plume, the drive's light) and the retro on the bulb's cap, facing
  forward; twelve cosmetic `rcs` ports whose pilot tags cover every turn (up, down and outboard on the side prongs, up and down on
  the lower leaves, outboard on the bulb); `nav_lights` past the lower leaves' outer edges, on the top leaf, a lamp over it, the
  cabin glow at the eye, just over the bulb's nose where a pilot would look out; the centre of mass on the drive's line.
- **What glows at the stern** (Q113). The body's pointed tail inside the fork, sheathed in the drive's emissive (`drive`, 1.6 m,
  the mains' light at its point): it sits on the axis and the thrust line, where the cap sat at the other end, and the fork's
  rails frame it from behind. The side prongs (0.05 m thick) and the fork's blades (flat plates, edge-on from astern) are too thin
  to carry a glow. The bulb's cap no longer glows: it is the petals' mid blue.
- **Collision.** 43 boxes named by part, square to each part's radial plane: the body in three, each rail along its fork curve,
  the body and the bow, the fork's blades, the fin plates, each rim and leaf in two or three, the spindle pairs, the needles,
  the spikes. They hold at least 97 % of the surface samples within 0.15 m and leave the gaps between the fins free.
- **Chunks.** `hull`, `fin_top`, `fin_l`, `fin_r` (a fin with its rim, its leaf and what hangs on the leaf), each with its
  textured mesh cut from the hull's and its `joint` 1 m out from the axis in its fin's plane; the hull on the centre of mass. The
  `ShipSpec`'s `damage_layout` is `delta` (the lower fins lie past x = 1.8).
- **Look** (Q106, Q107, Q108; judging it is (H)). The Minbari Flyer's family (`styles/minbari_flyer.py`, T58), as Q108 asks: a pale
  grey-blue body (#B6C6E6) under the hexagonal grid (0.7 m cells, each a shade of its own, their thin dark seams the only dark lines
  on it), purple (#9A7EDC) in soft waves over it, more on the faces turned up (the show's iridescence, painted, not a sheen); the
  fork and the fins a clear blue (#5080E6) with a touch of the purple; the spindles, petals and spikes a mid blue (#4C66C0); the
  Flyer's low-gloss paint (metallic 0.12, roughness 0.6), so the faces in shadow stay light. The fins' rims are pale lavender
  (#C2B6F2) lit from within by lamps every 0.7 m along their crests (`Marking.flood`, 0.75 m pools, strength 2): a soft glow that
  comes and goes along the rim and breaks on the hexagons' seams. The drive in the fork glows blue-white. Compared with the show's stills
  and the Flyer (`references/screenshots/M10-T39 Nial/compare_visual/nial_compare_visual.png`, its last row the Flyer's build beside
  the Nial; the stills themselves in the gitignored `reports/refs/minbari_nial/web/`): the first build was dark teal with white-hot
  rims; Q107 brightened it to lavender; Q108 found it still too dark and took it to the Flyer's pale grey, purple and blue. Left
  for (H): the show still is more saturated than the Flyer's family look; the still's fin pods read as rounded mouths where the
  reference has pointed leaves; the fork's thin blades read dark edge-on in shadow.
- **Budget (Q38, a fighter).** 13 096 triangles of 40 000 (the gun rails' sections doubled to 16 points so a round bore fits). One 2 048 px atlas with a 4 096 px normal map: 29.3 MB of 32. The low
  set is a mip level down, its glow map included (Q52): 7.3 MB of 10. **Video memory measured** (oscar: Radeon R9 200 / Tahiti,
  RADV, `forward_plus`, `scripts/model_sheet.sh` against the empty scene): 30 MB with the high set, 8 MB with the low.
- **Mass and inertia from the hull** (as the Frazi's). The hull's area (474.5 m2) at the Starfury's areal density gives 39.4 t;
  the inertia is that mass spread evenly over the visible skin: (934 800, 912 200, 172 600) kg m2, pitch and yaw alike (three-fold).
  The drive's sheath (Q113) and the gun bores' walls added 0.2 t; the thrusts, torques and fuel below were rescaled with it so every
  flight figure stays the same share of the Starfury's.
- **Flight next to the Starfury's** (Q106: faster and nimbler, a gravitic drive):

  | | Nial | Starfury |
  |---|---|---|
  | mass | 39.4 t | 48 t |
  | main thrust | 2 x 709.2 kN: 36 m/s2 (120 %) | 4 x 360 kN: 30 m/s2 |
  | retro thrust | 2 x 709.2 kN: 36 m/s2 (gravitic, 100 % of main) | 30 m/s2 (100 %) |
  | lateral RCS | 709.2 kN: 18 m/s2 (120 %) | 720 kN: 15 m/s2 |
  | turn-in (pitch, yaw, roll) | 1.88, 1.88, 3.77 rad/s2 (120 %) | 1.57, 1.57, 3.14 rad/s2 |
  | top rates | 72, 72, 108 deg/s (120 %) | 60, 60, 90 deg/s |
  | fuel | 28.4 t (ten minutes of mains) | 28.8 t |
  | hull | 380 (T03) | 300 |
  | gun | 14 a bolt (T03), three cannons taking turns every 0.1 s (140/s for a burst), 46.7/s sustained | 10 every 0.125 s (80/s), about 36/s sustained |

  `propulsion` is `gravitic` (no main plume, `gravitic_fraction` 1).
- **The gun.** `nial_fusion` keeps T03's numbers (14 per 0.3 s a cannon): its row now says `barrels: 3` and names its `.tres`. The
  three cannons take turns, a bolt every 0.1 s, and the capacitor (200, 14 a bolt, 46.7 a second) holds the sustained rate to 14 per
  0.3 s. Green bolts with a hint of yellow (`fighter_bolt_nial.tres`, maintainer 2026-11-30), 1 000 m/s, converging at 800 m (the rails' muzzles are 2.6 m apart).
  **Beam pulses since 2026-12-03 (Q122, M10-T58):** the same gate, damage, capacitor and convergence, but each shot is an instant
  green lance 1.5 km long, drawn for 0.1 s (`beam_kind` pulsed, `beam_range_m` 1500, `beam_on_s` 0.1, `beam_width_m` 0.12 in the
  `.tres`; `WeaponSpec.is_lance`), landed on the first hull along it by the hit resolver with the bolt's damage rules. Its pilot
  aims with next to no lead and opens fire only within 1.5 km. The bolt numbers (speed, material) stay in the `.tres` unused, so
  setting `beam_kind` back to none gives the bolts again. Architecture §22, "Fighter lances".
- **Pilot.** `minbari_fighter`: the allied Starfury pilot's skill (0.7), aim, aggression and tactics, slower to break off (retreats
  below 20 % hull against 25 %). The Nial's edge is its ship, not its pilot.
- **Balance (F1, Q107: the Nial stays dominant).** F1's Nial band is "the Nial wins at least 9 of 10" (docs/assets-capital.md;
  T03's 60 to 85 % was not reachable without numbers below the Starfury's). Measured with `tests/fixtures/scenarios/nial_fight.json`
  at `Engine.time_scale` 1 (`--fixed-fps 60`, headless), seeds 11 to 20, 300 s, a fight won by more ships left, then more hull:

  | Nial numbers | Nials win | |
  |---|---|---|
  | T03 (380 hull, 14 a bolt), flight 120 % (kept, Q107) | 10 of 10 | every fight 4-0 or 4-1, the Nials keeping 50 to 85 % of their hull |
  | T03, flight 105 % | 10 of 10 | |
  | T03, flight 100 % (the Starfury's) | 10 of 10 | |
  | T03 but 12 a bolt, flight 100 % | 10 of 10 | |
  | the Starfury's 300 hull and 10 a bolt, flight 120 % | 9 of 10 | |
  | the Starfury's 300 hull and 10 a bolt, flight 100 % | 7 of 10 | the hull's shape alone |

  In six-a-side full-fidelity fights (seeds 101 to 106, 60 s) the Nials land 751 hits to the Starfuries' 460 and lose a third of
  their hull while the Starfuries lose nearly all of theirs: the slim three-finned hull is far harder to hit than the Starfury.
  The maintainer kept it dominant, as T03 and the canon have it (Q107). Rerun after Q113's reversal (bulb first, the guns in the rails):
  10 of 10, numbers unchanged.
- **The fight.** `tests/integration/test_minbari_nial_fight.gd`: the slow test (seeds 1, 2 and 5, sped up 6x; seeds 3 and 4 stall 4-4 at that speed-up, the tier off as the
  T38 fights) checks both sides land hits and ships are lost; the balance test (in `tests/balance_suite.txt`) flies F1 at time
  scale 1 on seeds 11 to 20 and checks the Nials win at least 9.
- **The tier's term** (`tier_hit_scale` 2.8, fitted at `Engine.time_scale` 1 as T38's open point 4 asks: six Nials against six
  allied Starfuries 1.8 km apart, 60 s at 20 km from the player in `TierWorld`, seeds 101 to 106). Full fidelity: the Nials win 6
  of 6 with 62 % of the hits (751 to 460), mean hull loss 0.34 and 0.96. Tier:

  | term | Nials win | Nial hits | Starfury hits | hull loss (Nial, Starfury) |
  |---|---|---|---|---|
  | 1.8 | 6 of 6 | 347 | 396 | 0.29, 0.45 |
  | 2.3 | 6 of 6 | 449 | 370 | 0.27, 0.58 |
  | 2.8 | 6 of 6 | 476 | 402 | 0.29, 0.62 |
  | 3.3 | 6 of 6 | 478 | 392 | 0.28, 0.62 |

  Every term keeps full fidelity's win share; 2.8 is the smallest at which the Nials' share of the hits (54 %) and the
  Starfuries' losses stop rising. It stands with Q107's numbers (the measurement was at them).
- **Tests.** `tools/procgen/tests/test_minbari_nial.py` (19: files, the low set's sizes, budget, the look (hexagons on every hull
  part, lavender into blue-green, rims lit by lamps along them), dimensions, the 90 % compare where the model is present, three fins at 120 degrees,
  the gull section, frames, exact x symmetry, chunks and joints, the drive, the cannons and the loadout, RCS terms, eye and lights,
  mass and inertia, collision coverage and what it leaves free, determinism by SHA-256); `tests/unit/test_minbari_nial.gd`
  (catalogue, combat numbers against the loadout rows, the bolts, the tier term, flight against the Starfury, mass and inertia
  against the hardpoints, the thruster layout and chunks); the pilot in `tests/unit/test_ai_profile.gd`; the fight.
- **Sheets.** `references/screenshots/M10-T39 Nial bulb first/nial_bulb_first.png` (Q113: the build's side and top beside the
  STL's with the bow, muzzles, drive and retros marked, and GPU renders); `references/screenshots/M10-T39 Nial gun bores/nial_gun_bores.png`
  (the three bores close up, from ahead, lit and dark); `references/screenshots/M10-T39 Nial/compare_visual/nial_compare_visual.png` (the show still, a fan blueprint and
  the Sharlin and Flyer stills beside the build's three quarters, rear quarter, top, side and front, and the STL's renders) and its
  `shots/`; `references/screenshots/M10-T39 Nial/sheet/` (the first look, before the recolour). Judging the look is (H).
- **Known limits.** The reference's small fittings are simplified: the spikes' edge rods, the lower leaves' curled tips, the
  upper rim's platform under the top leaf (built as part of the rim). Faces buried in other parts (the rails in the body, the
  plates' roots) still take atlas space, which is why the texel is 2.5 cm.

## Sky Serpent (`drazi_sky_serpent`, M10-T39, T93, T94, T96)

The Drazi Sky Serpent heavy fighter (Q106: on par with the Starfury, a heavy brawler). `tools/procgen/assets/drazi_sky_serpent.py`
places parts from `parts/sky_serpent.py` (egg-section lofts: `EggStation`, `egg_loft`, `shifted`), the Sentri's span lofts and the
Nial's plate in the fighter's own colours (`styles/drazi.SKY_SERPENT`, T93) on the Drazi texture pack (`styles/drazi.py`; its
`DRAZI` pack stays the capitals', T29, T30, T59), the plating
drawn by `layouts.sky_serpent()`. Outputs: `drazi_sky_serpent.glb`, its four maps and their `_low` set, the OBJ, four chunks,
`hardpoints.json`, `manifest.json`. Game side: `assets/ships/drazi_sky_serpent.tres`, `assets/weapons/sky_serpent_gun.tres`,
`assets/ai/drazi_fighter.tres`, the catalogue entry `drazi_sky_serpent` (faction `drazi`, role fighter, finalized, pooled, look sheet
`pool`), parked in `ship_showcase`'s row 5 behind the Nials, `heavy_fighter_death`. No carrier launches it yet (the Stormfalcon's
launches are T17).

- **Reference.** `references/Drazi_Sky_serpant_fighter_19m.stl` at 19.12 m (Q106), mapping
  `--right=-x --up=+z --aft=+y`, **the bow at the pointed cone** (Q112: the maintainer's stills fly it cone first; T39 had it bulb
  first, `+x +z -y`). The authored frame is the reference's ship frame: the cone's tip at z = 0, +z aft, x and y on its box centre;
  `manifest.centroid_offset` is (0, 0.678, 9.49).
- **Shape** (T93: measured off the STL's own shells, detail included). `tools/refview/sky_serpent_measure.py` reads the
  reference's shells into `tools/procgen/parts/sky_serpent_data.json` (numbers only; the STL is listed in `docs/third-party.md`):
  14 lofts through half-breadth sections (each station's floor and top, its left and right edges at 16 heights; the round tail bulb
  and the pods through 32 polar reaches) and 62 fittings as boxes and bars. The fuselage in two pieces (the fluted fore piece from
  the cone, the tail bulb), a strake down each flank (an open sheet, filled in to the fuselage), the dorsal housing, deck, ridge,
  keel, two collars, the gull wings and fins, the pylon, and three pods (x +-4.51, y +1.78, from z 2.81; the ventral one y -1.78,
  from z 8.37): the gun bored into each pointed front (below), twin drive bores (0.25 m, 0.326 m either side) sunk 1.05 m into each blunt tail,
  their floors glowing. Fittings: the gun boxes on the pods' fronts, rails and hatches at their tails, the twin-hole boxes round
  the bulb, the cone's spikes, vents and grilles. The T39 egg-section tables stay only for the fuselage's and pods' collision
  boxes. **Thinned (T94):** the mesh lofts a lean subset of the table (`sky_serpent.lean`): a station or ring point goes where the
  rest stands in for it within 1 cm (`LEAN_TOL_M`; `LEAN_TOLS`: 2 cm on the fin, collars, keel, ridge, deck and pylon, 1.5 cm on
  the wing, 0.6 cm on the tail bulb and strakes, whose last fuselage section is small), a miss not counting where both lie 3 cm
  inside another shell. 14 658 triangles (34 748 at T93): the lofts 33 328 to 13 238, the 62 fittings unchanged (1 420); the gun
  bores (2026-11-30) brought it to 14 850. The burial tests, collision boxes, mass and frame stay the full table's (`placed_parts`).
- **Fidelity (the 90 % rule).** Silhouettes: top 0.994, side 0.987, front 0.966; length 0.999, width 0.997, height 1.000 of the
  model's (`.venv/bin/python3 -I tools/refview/compare.py references/Drazi_Sky_serpant_fighter_19m.stl drazi_sky_serpent --length
  19.12 --right=-x --up=+z --aft=+y`). **Sections per part** (`SECTION_PLANES`, 4 cm pixels, each IoU >= 0.90, checked by the
  Python test): the fuselage at 17 stations (0.92 to 0.995), the spine (0.984), each pod kind at four stations (0.95 to 0.99), the
  wing root (0.986) and wing (0.991), the pylon (0.97). Thinned (T94): silhouettes 0.994, 0.989, 0.968; sections 0.916 to 0.993,
  none more than 0.007 below T93's. Bored guns (2026-11-30): silhouettes 0.994, 0.989, 0.968 and 28 of the 29 sections
  unchanged; the pylon's cut (x = 0) runs through the ventral pod's bore, 0.971 to 0.967. Left out and why: the cone's last half metre (a section a few pixels
  across), z 4.0 to 5.0 (the reference's rows leak at the dorsal housing's front, 0.75 to 0.86), the pods' bored tails (walls a few
  pixels thick, 0.85 to 0.87). T39's smooth lofts scored 0.70 to 0.97 on the same fuselage stations and 0.37 at the pods' tails.
  Turned end for end the silhouettes score the same, so the compare cannot tell the bow (Q112).
- **Hardpoints.** Three `muzzles` `left`, `bottom`, `right` at the pods' pointed fronts along -Z (a gun in each pod, taking turns).
  **Each pod's gun is bored** (2026-11-30): the front's measured face (0.57 m by 0.30 m, already blunt, so no further cut) carries
  a round bore 0.22 m across (about 40 % of its width) and 0.30 m deep, a dark barrel (`bore`) whose floor carries the pale
  pink-white glow T93 painted over the whole tip (`gun_glow`, glow 2.0; the tip's painted glow is gone, so there is one glow, not
  two). Lean: 16 sides zipped onto the face's 32 points, 64 triangles a pod (`sky_serpent.gun_mouth`). The muzzle sits at the
  bore's mouth, where it was (it moved under 1 cm with the centroid);
  a `weapons` mount `guns` (kind `gun`, weapon `sky_serpent_gun`), checked against `loadouts.json`; two `pods` `l` and `r`, the main
  at each wing pod's twin nozzles and a retro port under its front; twelve cosmetic `rcs` ports; `nav_lights` past the fins' tips,
  on the spine, a lamp over it, the cabin glow at the eye under the canopy on the cone; the centre of mass on the drive's line.
- **Collision.** 18 boxes named by part: the fuselage in three, each pod in two, the pylon, each wing in three, each fin.
- **Chunks.** `hull` (fuselage, antennae), `wing_l`, `wing_r` (a wing with its fin and pod), `pod` (the ventral pod and its
  pylon); `damage_layout` `delta`.
- **Look** (T93, Q111, lightened by T96, from the fighter's own stills in `references/ship references/drazi_sky_serpent/`; judging it is (H)).
  `styles/drazi.SKY_SERPENT`: the Drazi pack's satin finish (metal 0.5, roughness 0.42, long plates with a mild tint, little wear,
  the subtle seams after Q69) in a **light lilac-grey** (#ACA6B6; panels #A09AAA, the pylon and frames #6E6A78; T93's dusky #8E7AAA read too dark in the
  showcase, T96), **rust-red**
  (#7E3426) over the cone ahead of z 4.2 and the pods' first 1.4 m, the pods' gun bores' floors lit pale pink-white (glow 2.0; T93 painted the whole point), the twin
  nozzles' throats orange, two rows of lit orange ports on each flank of the tail bulb (glow 3.0, 85 % lit), the canopy dark smoked
  glass on the cone's top (z 2.0 to 3.4). No rings: T39's red-orange rings came from the Drazi capitals' stills and no Sky Serpent
  still shows them (the capitals' `DRAZI` pack keeps them). Read across the stills, allowing for each shot's light: under a warm
  sun the hull is mauve to lilac (`Pasted image`, `Pasted image (4)`), under grey light near black with a green cast (`Pasted image
  (3)`), far off a dark lilac-grey (`Pasted image (2)`); `01.jpg` is washed orange; `02.jpg` shows a Drazi capital, not the
  fighter. The game's warm key light turns a neutral mauve taupe, so the base leans blue. **T96 (Q114):** the mauve and pink
  in `Pasted image` and `Pasted image (4)` is mostly the red blasts' light; the stills under neutral light read grey, so the hull
  went light silver-grey with a faint lilac tint (the maintainer chose the stronger of two strengths). Sheets:
  `references/screenshots/M10-T93 Sky Serpent/compare_visual/sky_serpent_compare_visual.png` (each still beside the build at a
  near angle, the STL's views); `references/screenshots/M10-T96 Sky Serpent lighter/sky_serpent_lighter_sheet.png` (before,
  #9C92AC and #ACA6B6 in the showcase's light, beside the stills). Left for (H): the lilac's exact shade, the ports' size and count, the canopy; the reference's small
  fittings (vents, grilles, the pods' rails) are left out.
- **Budget (Q38, a fighter).** 14 850 triangles of 40 000 (14 658 before the gun bores, 34 748 at T93, 4 536 at T39); 29.3 MB high, 7.3 MB low (the maps are unchanged in size). **Video memory measured** (oscar, Radeon R9 200 /
  Tahiti, `forward_plus`, `scripts/model_sheet.sh` against the empty scene): 30 MB high, 8 MB low.
- **Mass and inertia from the hull.** The showing skin (about 427 m2: the measured shells overlap, so `visible_area` counts the
  kept surface samples, not every shell's area; `faction_fighter.mass_properties` takes it) at the Starfury's areal density gives
  35.6 t (35.5 t before the gun bores' walls, 33.2 t at T39); inertia (793 200, 985 900, 382 700) kg m2; the thrusts and torques
  were rescaled with the bores so every flight figure stays the same share of the Starfury's. Since T94 they come from the full
  table's skin, not the lean mesh (whose skin is 1.3 m2 smaller).
- **Flight next to the Starfury's** (Q106: heavier to fly and slower to turn, retros 50 to 60 % of main):

  | | Sky Serpent | Starfury |
  |---|---|---|
  | mass | 35.6 t | 48 t |
  | main thrust | 2 x 449.5 kN: 27 m/s2 (90 %) | 4 x 360 kN: 30 m/s2 |
  | retro thrust | 2 x 247.2 kN: 14.9 m/s2 (55 % of main) | 30 m/s2 (100 %) |
  | lateral RCS | 449.5 kN: 13.5 m/s2 | 720 kN: 15 m/s2 |
  | turn-in (pitch, yaw, roll) | 1.33, 1.33, 2.67 rad/s2 (85 %) | 1.57, 1.57, 3.14 rad/s2 |
  | top rates | 54, 54, 81 deg/s (90 %) | 60, 60, 90 deg/s |
  | fuel | 18.0 t (ten minutes of mains) | 28.8 t |
  | hull | 300 (T03) | 300 |
  | gun | 11 a bolt (T03), three guns taking turns every 0.1 s, 36.7/s sustained | 10 every 0.125 s, about 36/s sustained |

- **The gun.** `sky_serpent_gun` keeps T03's 11 per 0.3 s a gun; its row now says `barrels: 3` and names its `.tres`. Capacitor 200,
  11 a bolt, 36.7 a second; Drazi green bolts (`capital_bolt_drazi.tres`), 1 000 m/s, converging at 800 m.
- **Pilot.** `drazi_fighter`: the allied Starfury pilot's skill (0.7), aim and tactics, more aggressive (0.65), slower to jink
  (evade 0.85) and to break off (20 % hull).
- **Balance (F1: the Starfuries win 30 to 70 %).** `tests/fixtures/scenarios/sky_serpent_fight.json` at `Engine.time_scale` 1
  (`--fixed-fps 60`, headless), seeds 11 to 20, 300 s, won by more ships left, then more hull: at T03's numbers and the flight above
  the Sky Serpents win 6 of 10 (seeds 13, 14, 16, 17, 18, 19), the Starfuries 4 (40 %, inside the band); no tuning was needed.
  **T93:** turned cone first (Q112) the Sky Serpents won 8 of 10; with the STL's detail measured in (35.5 t) they win 6 of 10
  (seeds 13, 15, 16, 17, 18, 19), the Starfuries 4 (40 %, inside the band); no tuning was needed. The tier term was not refitted.
- **The fight.** `tests/integration/test_drazi_sky_serpent_fight.gd`: the slow test (seeds 1 to 3, sped up 6x, the tier off as the
  T38 fights) checks both sides land hits and ships are lost; the balance test (in `tests/balance_suite.txt`) flies F1 at time
  scale 1 on seeds 11 to 20 and checks the Starfuries win 30 to 70 %.
- **The tier's term** (`tier_hit_scale` 2.8, fitted at time scale 1: six against six allied Starfuries 1.8 km apart, 60 s at 20 km
  in `TierWorld`, seeds 101 to 106). Full fidelity: the Sky Serpents win 4 of 6 with 54 % of the hits (767 to 648), mean hull loss
  0.60 and 0.77. Tier:

  | term | Sky Serpents win | their hits | Starfury hits | hull loss (Sky Serpent, Starfury) |
  |---|---|---|---|---|
  | 1.8 | 4 of 6 | 344 | 387 | 0.36, 0.35 |
  | 2.3 | 3 of 6 | 380 | 392 | 0.36, 0.39 |
  | 2.8 | 4 of 6 | 458 | 378 | 0.35, 0.47 |
  | 3.3 | 4 of 6 | 448 | 331 | 0.31, 0.46 |

  2.8 keeps full fidelity's win share with the nearest share of the hits (55 % against 54 %).
- **Tests.** `tools/procgen/tests/test_drazi_sky_serpent.py` (20: files, the low set, budget, the look, dimensions, the 90 % compare
  and the per-part sections where the model is present, the cone as the bow, the three pods' places, frames, exact x symmetry, chunks, the engines, the guns and the loadout, RCS
  terms, eye and lights, mass and inertia, collision coverage and what it leaves free, determinism); `tests/unit/test_drazi_sky_serpent.gd`
  (catalogue, combat numbers, bolts, the tier term, flight against the Starfury, mass and inertia, the hardpoints); the pilot in
  `tests/unit/test_ai_profile.gd`; the fight.
