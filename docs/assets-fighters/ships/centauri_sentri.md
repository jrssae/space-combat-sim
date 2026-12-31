# Sentri (`centauri_sentri`, M10-T38)

The Centauri Sentri medium fighter (Q102: on par with the Starfury, nimbler), drawn from its source model's own faces (Q214, Q255).
`tools/procgen/assets/centauri_sentri.py` places the parts of `parts/centauri_sentri_hull.py`, which draws the model as
`parts/centauri_sentri_source.py` reads it, in the Sentri's paint on the Centauri texture pack (`styles/centauri_sentri.py`,
`parts/centauri_sentri_marks.py`), the plating drawn by `layouts.sentri()`; the cockpit is `parts/centauri_sentri_cockpit.py`. Outputs:
`centauri_sentri.glb`, its four maps and their `_low` set, the far mesh, the OBJ, the cockpit's OBJ, five chunks, `hardpoints.json`,
`manifest.json`. Game side: `assets/ships/centauri_sentri.tres`, `assets/weapons/sentri_gun.tres`, `assets/ai/centauri_fighter.tres`, the
catalogue entry `centauri_sentri`, parked in `ship_showcase` in the Centauri row. No carrier launches it (Q49); scenarios place it. It fits
Babylon 5's docking bay at any square roll (`test_docking_bay_fit.gd`; at 22.25 m it had to lie level).

- **Reference.** `assets/source/centauri_sentri/Centari_Sentri_Fighter.stl` (Git LFS; without it the asset is skipped) at 15.45 m, mapping
  `--right=+y --up=+z --aft=+x`. The authored frame: x to starboard, y up from the model's middle, z aft from the horns' tips.
- **Shape.** 15.45 m long, 25.03 m across, 6.57 m tall, 15 466 triangles, all the model's own: the open lattice of the leading edge with
  its bays, the fittings and hoses round the guns, the machinery bay with its four bells. It differs from the model in this: the port half of
  the crescent and the pod is the starboard one mirrored; the guns and the bells have more sides; the pod is moved 5 mm onto the middle
  line; faces of two shells in one plane are set 6 mm apart. The guns' bores and the bells' throats are the model's.
- **What each face is** (skin, lattice, bay floor, bay wall, window) comes from the measured table
  (`tools/refview/centauri_sentri_measure.py`), so the paint follows the model's edges.
- **Fidelity.** Top 0.999, side 0.999, front 0.999; length, width and height 1.000; thirteen sections through every part 0.992 to 1.000.
- **Hardpoints.** `muzzles` `left` and `right` at the barrels' tips along -Z, 9.85 m apart (they take turns); one `weapons` mount `guns`
  (`sentri_gun`); four `pods` `lo`, `li`, `ri`, `ro`, the main at each bell's mouth, the retro in a small nozzle on the floor of the leading edge's
  bay ahead of it (`BRAKES`); twelve `rcs` ports (up, down and outboard at the nose, up and down near each horn's tip, outboard at the rear bay), each laid on the
  skin and painted as a small dark disc; `nav_lights` past the horns' tips; the eye in the pod; the center of mass trimmed onto the bells' line.
- **Collision.** 28 primitives (26 boxes, 2 capsules), the crescent's tilted to its droop but square fore and aft. They hold 97 % of the
  surface samples within 0.15 m and leave the crescent's hollow, the gap over the tray and the space behind the trailing edge free.
- **Chunks.** `hull` (the deck, the pod, the engines, the strut), `wing_l`, `wing_r` (an inner wing with its gun and fairing), `horn_l`,
  `horn_r`, each with its textured mesh and its `joint` (x = +-2.85 and +-7.3).
- **Look** (Q102, Q113, Q255; judging it is (H)). Dark purple-maroon plating (#4E2A35 lit) in long strips along the crescent's arc, plain but for
  the show's paint: a gold star on the wing roots that runs over the gun fairings, gold on the pod's back narrowing to a point, a gold
  scroll on each wing's top, small purple scrolls on the gold, soft dark smudges over it all. No gold stripes across the faces. The lattice is
  gold-bronze (#A67C3A), its bays near black. A small warm lamp at each horn's tip. The paint is a satin metal's (0.6,
  roughness 0.43, up to 0.16 more in dull streaks along the crescent, `marks.dull_cover`), so the star's glint is broad, pale and broken up as
  the show has it; the gold is 0.17 duller, the ribs 0.8 and the bays' walls 0.95, so they do not glare. The hull wears 0.2 of the game's
  clear coat at roughness 0.5, which whitens the glint: with more of it the maroon and the dark bays turn gray where the star faces them.
  `sheen()` in the style gives the albedo that shows a still's color in the game's warm light.
- **Drive.** No plume. The bells' insides glow pink-white on faces of their own (`drive=True`), hottest at the core, and follow the thrust
  engine by engine, a fifth of it at rest ([engine-light.md](../../assets-capital/engine-light.md)).
- **Cockpit.** No still shows a Sentri's, so it is built in the Centauri manner: three tall six-sided windows in thick beveled slate frames
  (ahead, and 57 degrees to either side) and one overhead, purple walls with gold trim, gold lattices of lit lilac panes, a teal seat, the
  uniform three screens on the dash. The windows reach 10 degrees below the horizon ahead and 23 at the sides, lower than the pane outside,
  from inside only: the pod's nose is named `st_canopy_frame`, which the game leaves out of the cockpit view, as it does the
  deck's faces that reach into the cabin (`st_canopy_...`). The light is baked into the
  mesh's vertex colors as the Frazi's is (`st_cockpit_...` in `MeshMaterials`).
- **Budget (Q38, a fighter).** 15 466 triangles of 40 000. One 2 048 px atlas with a 4 096 px normal map: 29.3 MB of 32; the low set 7.3 MB
  of 10. The **far mesh** has 1 196 triangles and a 128 px atlas, from 122 m, its outline 0.989 top, 0.986 side, 0.984 front.
- **Mass and inertia.** 39.9 t: the skin that shows (481 m2, `SHOWING_SKIN_M2`; the model's shells overlap) at the Starfury's 83 kg/m2. The
  inertia is that mass spread over the surface: (498 700, 1 766 300, 1 482 500) kg m2.
- **Flight next to the Starfury's** (Q102). Thrust, torque and fuel shrank with the mass and the inertia, so every acceleration and rate is as
  it was at 22.25 m and 96.7 t:

  | | Sentri | Starfury |
  |---|---|---|
  | mass | 39.9 t | 48 t |
  | main thrust | 4 x 299.3 kN: 30 m/s2 (100 %) | 4 x 360 kN: 30 m/s2 |
  | retro thrust | 4 x 164.6 kN: 16.5 m/s2 (55 % of main) | 30 m/s2 (100 %) |
  | lateral RCS | 598.5 kN: 15 m/s2 | 720 kN: 15 m/s2 |
  | turn-in (pitch, yaw, roll) | 1.80, 1.80, 3.61 rad/s2 (115 %) | 1.57, 1.57, 3.14 rad/s2 |
  | top rates | 66, 66, 99 deg/s (110 %) | 60, 60, 90 deg/s |
  | fuel | 23.9 t (ten minutes of mains) | 28.8 t |
  | hull | 430 (Q102; T03's 240) | 300 |
  | gun | 8 a bolt, two barrels taking turns every 0.125 s (64/s for a burst), 32/s sustained | 10 every 0.125 s (80/s), about 36/s sustained |

- **The gun.** `sentri_gun` keeps T03's numbers (8 every 0.25 s a barrel): its row now says `barrels: 2` and names its `.tres`.
  The two barrels take turns, a bolt every 0.125 s, and the capacitor (200, 8 a bolt, 32 a second) holds the sustained rate to
  8 per 0.25 s. Orange-red bolts with a pale core in a wide red light (`fighter_bolt_sentri.tres`, the look of every Centauri
  bolt, sized by the bolt: M10-T26, Q186, Q191), 1 000 m/s, converging at 1 000 m: the barrels stood 14.2 m
  apart then (9.85 m now), so at the Frazi's 600 m the bolts crossed early in the pilots' 500 to 1 800 m gun runs (1 000 m lands 19 % more hits
  than 600 m in the fit's fights; 1 400 m about the same as 1 000).
- **Pilot.** `centauri_fighter`: the allied Starfury pilot's skill (0.7), aim, aggression (0.5) and retreat line (25 %), a little
  readier to evade (1.0 against 0.9), on the Starfury's tactics.
- **The fights at 15.45 m** (2026-12-25, hull, gun, flight and tier term unchanged; reported, not retuned):
  - **F1** (`tune_fight.gd`, four against four at time scale 1, 300 s): the Starfuries win 4 of 10 (seeds 13, 17, 18, 20 of 11 to 20), inside
    the 30 to 70 %. Most fights end one-sided: nine of ten lose a whole wing or all but one of it.
  - **The fit fights** (`tier_fit.gd`, six against six, 60 s, seeds 101 to 106; full fidelity): the Sentris win 5 of 6 with 58 % of the hits
    (3 of 6 with 43 % at 22.25 m: the smaller hull takes 634 hits where it took 811, and its closer guns land 859 where they landed 608).
    By the tier's term:

    | term | Sentris win | Sentri hits | Starfury hits | hull loss (Sentri, Starfury) |
    |---|---|---|---|---|
    | full fidelity | 5 of 6 | 859 | 634 | 0.41, 0.64 |
    | 1.8 | 3 of 6 | 292 | 357 | 0.23, 0.22 |
    | **2.3** (kept) | 4 of 6 | 338 | 331 | 0.21, 0.25 |
    | 2.8 | 5 of 6 | 367 | 325 | 0.21, 0.27 |

    2.8 is nearer full fidelity than 2.3; changing it is an open question for the maintainer.
  - **The seeded fights** (`test_faction_fights.gd`, the Sentri row): seed 1 the Sentris lead 3-1 when the seven minutes are up;
    seeds 2 and 3 the Starfuries win 4-0 (at 167 and 241 s). The gate holds: both sides land hits and a Sentri is lost at 67 s.
- **The hull, as set at 22.25 m** (Q102, 2026-11-29). At T03's 240 the Starfuries won every fight: the crescent is a big target (in six-a-side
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
- **The fight, as flown at 22.25 m.** `tests/integration/test_faction_fights.gd` (the Sentri row) (a slow file): four Sentris against four allied Starfuries,
  4 km apart, both engaging at will, seven sim minutes headless with the low-attention tier off (as the Frazi's, for the tier's
  tick-counted rates). At 430: seed 1, two Sentris lost (244 and 250 s), the Sentris 1 550 hull lost to the Starfuries' 440;
  seed 2, the Starfuries win (all four Sentris lost by 229 s, two Starfuries with them); seed 3, a Starfury lost at 117 s and the
  Sentris ahead at the end (550 lost against 764). Close, as Starfury against Starfury is.
- **The tier's term, as fitted at 22.25 m** (`tier_hit_scale` 2.3, the Starfury's own, refitted at the 430 hull as the Frazi's at `Engine.time_scale`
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
- **Tests.** `tools/procgen/tests/test_centauri_sentri.py` (files, budget, far mesh, the look, silhouettes above 0.99 and thirteen sections above
  0.9 against the model, flicker, symmetry, chunks, engines and their light, guns and bores, ports, the cockpit and what its windows leave
  open, mass, collision, determinism); `tests/unit/test_centauri_sentri.gd`; the drive's light in `tests/integration/test_drive_light.gd`; the
  pilot in `tests/unit/test_ai_profile.gd`; the fight.
- **Known limits.** The show's own pictures are too small and dark to read the
  scrolls' shapes; those follow a clearer fan picture among the references.
