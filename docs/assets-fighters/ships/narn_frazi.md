# Frazi (`narn_frazi`, M10-T38)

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
- **The fight.** `tests/integration/test_faction_fights.gd` (the Frazi row) (a slow file): four Frazis against four allied Starfuries, 4 km
  apart, both engaging at will, seven sim minutes headless with the low-attention tier off. On Godot 4.8 (Jolt 5.6, changed
  in M9.6): seed 1 loses no ship (hull lost 660 and 690); seed 2: the Frazis 3-1 (kills at 146, 290, 323, 408 s); seed 3:
  the Frazis 4-2 (292, 393 s). Before, on 4.7: the Frazis 4-1 and 4-2, the Starfuries 4-2. About one seed in three loses no
  ship in seven minutes on either engine, so the test asks for two ships lost over the three seeds. Starfuries against renegade Starfuries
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
