# Frazi (`narn_frazi`, M10-T38)

The Narn Frazi heavy fighter (Q102: on par with the Starfury), drawn from its source model's own faces since 2026-12-24 (Q255, Q338).
`tools/procgen/assets/narn_frazi.py` places the parts of `parts/narn_frazi_hull.py`, which draws the model as `parts/narn_frazi_source.py`
reads it, in the Frazi's paint on the Narn texture pack (`styles/narn_frazi.py`), the plating drawn by `layouts.frazi()`; the cockpit is
`parts/narn_frazi_cockpit.py`. Outputs: `narn_frazi.glb`, its four maps and their `_low` set, the far mesh, the OBJ, the cockpit's OBJ, five
chunks, `hardpoints.json`, `manifest.json`. Game side: `assets/ships/narn_frazi.tres`, `assets/weapons/frazi_gun.tres`,
`assets/ai/narn_fighter.tres`, the catalogue entry `narn_frazi`, parked in `ship_showcase` in the Narn row. The G'Quan
carries 24 ([narn_gquan.md](../../assets-capital/ships/narn_gquan.md)). It fits Babylon 5's docking bay (`test_docking_bay_fit.gd`).

- **Reference.** `assets/source/narn_frazi/Narn_Fighter.stl` (Git LFS; without it the asset is skipped) at 22 m (Q188), mapping
  `--right=-x --up=+z --aft=+y`. The authored frame: x to starboard, y up from the model's middle, z aft from the wing prongs' tips.
- **Shape.** 22.0 m long, 11.02 m across, 4.58 m tall, 20 193 triangles, all the model's own. It differs from the model in this: port is
  starboard mirrored; the barrels have 32 sides, not 16, and a floor in each bore; 9 inside-out faces are turned over and 35 thin ones drawn
  from both sides; each window pane is shaded flat; faces of two shells in one plane are set 6 mm apart.
- **Fidelity.** Top 0.998, side 0.999, front 1.000; length, width and height 1.000; twelve sections through every part 0.925 to 1.000. The
  tests hold all of them (silhouettes above 0.99, sections above 0.9).
- **Hardpoints.** `muzzles` `left` and `right` at the barrels' tips along -Z; one `weapons` mount `guns` (`frazi_gun`); two `pods`, the main at
  each oval nozzle, the retro in the toothed port of each belly tank, 0.75 m under the thrust line; six cosmetic `rcs` ports: the toothed
  jets above and below each engine and a sideways jet on each wing's edge (4.79, 0.32, 14.1), clear of the wing (Q338); `nav_lights` past the
  wing corners; the eye in the pilot's seat; the center of mass trimmed onto the nozzles' line.
- **Collision.** 31 primitives (27 boxes, 4 capsules). They hold every surface sample within 0.15 m and leave the notches, the space ahead of
  the leading edges, behind the trailing edges and between the fins free.
- **Chunks.** `hull`, `wing_l`, `wing_r` (a wing and its fin), `engine_l`, `engine_r`, each with its textured mesh and its `joint`.
- **Look** (Q114, Q338). A mid green frame (`GREEN` #44904F) round pale gray plates (`PALE` #BEBEB8) on the top, the belly and the fins, a dark
  line between them, one orange chevron a side (`CHEVRON` #E8723A). The pale plates are streaked fore and aft (`STREAK`, `streak_cover`:
  smears, runs and fine lines). An orange mark of three broken strokes sits on the upper half of each fin's outer face (`FIN_MARK`, traced
  from the second still). The red light falls on the fins' inner faces only. Guns, housings, tanks and engine boxes in gunmetal, the nozzles
  dark at rest (Q252). No livery. `clean_edges` keeps slivers of the model's long faces from smearing paint across an edge.
- **Cockpit.** The view goes out through the model's own panes, and between the edges of the bars beside the front one: the faces that fill
  those (`BAR_FILL`) are left out, their lit edges and the green lattice stay. Black frame, brown-red consoles, ribbed red strips, lamp banks, key rows and
  the red sign behind the seat, after the show's cabin; the uniform three screens on the dash. Plates, bezels and keys are modeled, and each
  corner of the mesh carries its share of light (`parts/cabin_light.py`: how much of its sky is open within 9 cm, times the lamp over the
  pilot, the windows and the strips), written as vertex colors that `cockpit_shade.gdshader` lays over paint and glow; `MeshMaterials`
  picks that shader for materials named `fz_cockpit_...`.
- **Budget (Q38, a fighter).** 20 193 triangles of 40 000. One 2 048 px atlas with a 4 096 px normal map: 29.3 MB of 32; the low set 7.3 MB of
  10. The **far mesh** has 1 200 triangles and a 128 px atlas, from 174 m, its outline 0.967 top, 0.990 side, 0.989 front.
- **Mass and inertia.** 44 t (Q338): the skin that shows (530 m2, `SHOWING_SKIN_M2`; the model's shells overlap) at the Starfury's 83 kg/m2.
  The inertia is that mass spread over the surface: (1 135 200, 1 363 400, 268 500) kg m2.
- **Flight next to the Starfury's** (Q102). Thrust, torque and fuel grew with the mass and the inertia, so every acceleration and rate is as
  it was at 16.8 m and 25.8 t. With the flight assist off, one engine alone turns the ship about a quarter more slowly than before (the
  engines sit nearer the middle for its size):

  | | Frazi | Starfury |
  |---|---|---|
  | mass | 44 t | 48 t |
  | main thrust | 2 x 594 kN: 27.0 m/s2 (90 %) | 4 x 360 kN: 30 m/s2 |
  | retro thrust | 2 x 326.8 kN: 14.9 m/s2 (55 % of main) | 30 m/s2 (100 %) |
  | lateral RCS | 594 kN: 13.5 m/s2 | 720 kN: 15 m/s2 |
  | turn-in (pitch, yaw, roll) | 1.33, 1.33, 2.67 rad/s2 (85 %) | 1.57, 1.57, 3.14 rad/s2 |
  | top rates | 54, 54, 81 deg/s | 60, 60, 90 deg/s |
  | fuel | 23.7 t (ten minutes of mains) | 28.8 t |
  | hull | 320 | 300 |
  | gun | 10 a bolt (T03 12, trimmed 2026-11-29, Q102), two barrels taking turns every 0.15 s (67/s for a burst), 33/s sustained | 10 a bolt every 0.125 s (80/s), about 36/s sustained |

- **The gun.** `frazi_gun` keeps T03's cycle (0.3 s a barrel) but its damage is trimmed from 12 to 10 a bolt (2026-11-29, Q102): its row now says `barrels: 2` and names its
  `.tres`, as `pulse_cannon_ef`'s does. The two barrels take turns, a bolt every 0.15 s, and the capacitor (200, 12 a bolt,
  40 a second) holds the sustained rate to 10 per 0.3 s, 33/s against the Starfury's 36. White bolts tinted pale green
  (`fighter_bolt_frazi.tres`, maintainer 2026-11-30), 1 000 m/s, converging at 600 m (the barrels are 3.7 m apart).
- **Pilot.** `narn_fighter`: the allied Starfury pilot's skill (0.7) and aim, a little more aggressive (0.6), retreats below
  20 % hull, on the Starfury's tactics.
- **The fights below** were flown by the 16.8 m hull; the balance numbers are unchanged since.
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
  enough for balance there. The hull was the next lever: 420 in place of 360, for a fair share of fights against Sentris.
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
- **Tests.** `tools/procgen/tests/test_narn_frazi.py` (23) and `tests/unit/test_narn_frazi.gd`; the pilot in `tests/unit/test_ai_profile.gd`; the
  fight above.
- **Sheets.** `references/screenshots/M10-T38 narn_frazi/`: `1_before_after.png` to `6_cockpit.png` (approved, Q338) and `7_changed_parts.png` (what
  changed after it). Judging the look is (H).
