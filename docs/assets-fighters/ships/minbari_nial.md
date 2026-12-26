# Nial (`minbari_nial`, M10-T39, rebuilt in M10-T114)

The Minbari Nial heavy fighter (Q106: superior to the Starfury), 16.0 m long, 7.39 m wide, 6.88 m high (Q214). It **draws the fan model's
own faces** (Q255): "Minbari Nial" by Badhaircut55, thing:4220670, CC BY-NC-SA 4.0 (`docs/third-party.md`), in Git LFS as
`assets/source/minbari_nial/Minbari_Nial_support2.stl`; without that file the asset is left out of a build and its tests skip.
`tools/procgen/assets/minbari_nial.py` builds it, `parts/minbari_nial_source.py` reads the model, `parts/nial_cockpit.py` makes the cabin,
`styles/minbari_nial.py` holds its paint and `layouts.nial()` its hexagons. Outputs: `minbari_nial.glb`, its four maps and their `_low` set, a
far mesh, the OBJ, four chunks, `cockpit_interior.obj`, `hardpoints.json`, `manifest.json`. Game side: `assets/ships/minbari_nial.tres`,
`assets/weapons/nial_fusion.tres`, `assets/ai/minbari_fighter.tres`, the catalogue entry `minbari_nial` (faction `minbari`, role fighter,
finalized, pooled, look sheet `pool`), parked in `ship_showcase`. The Sharlin carries 15, the White Star 2. Its stealth is Q13's (T04, T43).

- **The model.** The file is a print plate: two whole Nials standing on their tails, 22 degrees off upright, among their supports and a
  base. One is taken by its shells (38 closed ones and the hidden ball in the nose, left out), turned upright and scaled. **The rounded, petalled
  bulb is the bow** (Q113). The port side is the starboard one mirrored (the model's own sides differ by up to 3 mm), so the ship is exactly symmetric.
  Frame: x to starboard, y up, z aft from the foremost point, x = y = 0 on the axis; `manifest.centroid_offset` is (0, -0.003, 5.51).
- **Shape.** Three arms round the axis at 90, -30 and -150 degrees. The body, a spindle 2.55 m across with twelve petals round the bow, the
  one round window inside them and a pointed tail; a rail along it on each arm, aft a prong beside the tail; a wing web out from each rail to a tube along
  its outer edge; a paddle across the tube's bow with two open pods, a smaller one aft, and under that a pair of spindles.
- **Fidelity.** `.venv/bin/python3 -I tools/refview/minbari_nial_score.py`: silhouettes top 0.999, side 1.000, front 0.998; thirteen sections, the
  lowest 0.990; sizes exact; all 38 shells there; no two faces in one plane.
- **Paint** (Q106 to Q108, Q337: as approved before). A pale grey-blue (#B6C6E6) with purple (#9A7EDC) in soft waves, more on the faces turned up; the
  webs and the tail's prongs a clear blue (#5080E6); petals, pods and spindles a mid blue (#4C66C0); the tubes' outer faces pale lavender with a
  soft line of violet light. **Hexagons 0.5 m across, faint, on the body, the webs and the big paddles alone**: round and thin parts are plain (Q337), since the
  cells broke up on them. Metallic 0.12, roughness 0.68.
- **The tail's light** (Q252, Q337). The body's point (z 14.3 to 15.9) glows blue-white, rising aft, and so, softer, does a small nozzle in each end of
  the six spindles. No plume. It is painted as at **full thrust** (`DRIVE_STRENGTH` 5) in materials of its own, `nl_drive` and `nl_drive_nozzle`; coasting it
  keeps a fifth ([the drive's light](../../assets-capital/engine-light.md)).
- **Hardpoints.** Three `muzzles` `top`, `left`, `right`, 2 cm ahead of the round bores (0.30 m wide, 0.55 m deep, a faint light on the floor) in the
  rails' bow ends, firing along -Z in turns; a `weapons` mount `guns` (`nial_fusion`). Two `pods`: the mains at the tail's point, the retros behind the window,
  both as far off the axis as on the hull before (0.1 and 0.25 m), so thrust on one side turns the ship as it did. **The braking is drawn by the two open
  pods on each lower paddle** (four `rcs` ports tagged `retro`): before the window it blinded the pilot. Twelve more cosmetic `rcs` ports on the paddles, the
  small aft paddles and the body cover every pilot term. `nav_lights` on the paddles' tips; the cabin lamp's own color (`cabin_color`).
- **Cockpit** (Q337; after `references/show/cockpits/minbari_nial/nial_cockpit_maintainer.png`). The eye is at (0, -0.045, 1.4), behind the dome. One round
  window (28 degrees half angle) in a thick ring of raised plates inlaid with amber glyphs, white light segments round it, and walls clad in plates; **reddish
  brown**, as in the show. The three screens sit in amber cartouches: your ship at 8 o'clock, the radar at 6, the target at 4. All of it stands inside
  the hull's nose capsule. **Its light is baked**: `cockpit_shade` gives each corner how open it is, how it faces the window and the lamp over the pilot, and
  the pools by the white segments; the OBJ carries it as vertex colors and `cockpit_shade.gdshader` draws it (`MeshMaterials.COCKPIT_SHADED`).
- **Collision.** 42 boxes, square to each arm. **Chunks.** `hull`, `fin_top`, `fin_l`, `fin_r`; `damage_layout` `delta`.
- **Budget (Q38, a fighter).** 32 386 triangles of 40 000; one 2 048 px atlas with a 4 096 px normal map, 29.3 MB of 32, the low set 7.3 MB of 10.
  **Far mesh:** 1 238 triangles from 126 m, held by `assert_far_mesh_holds`.
- **Room in the bays.** White Star, two in line: 1.1 m at the walls, 1.7 m over, 1.1 m under, 0.7 m between the two. Sharlin: 4 m to the mouth round one that leaves, 3 m to those in the racks.
- **Mass and inertia.** The game's are the 22 m ship's, **39.4 t** and (934 800, 912 200, 172 600) kg m2, kept with the thrusts so it flies and rams as it did
  before the rebuild. The built data tells the new hull's own at the Starfury's areal density: 23.4 t and (408 500, 408 600, 108 800).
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
- **Balance (F1, Q107: the Nial stays dominant; the tables here and below were measured with the 22 m hull).** F1's Nial band is "the Nial wins at least 9 of 10" (docs/assets-capital.md;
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
- **The fight.** `tests/integration/test_faction_fights.gd` (the Nial row): the slow test (seeds 1, 2 and 5, sped up 6x; seeds 3 and 4 stall 4-4 at that speed-up, the tier off as the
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
- **Tests.** `tools/procgen/tests/test_minbari_nial.py` (files, budget, look, sizes, each shell against the model, symmetry, frames, chunks, the drive's own
  material, cannons and loadout, ports, cabin inside the nose and its baked light, collision, far mesh, determinism); `tests/unit/test_minbari_nial.gd`
  (catalogue, combat numbers, bolts, tier term, flight against the Starfury, the kept handling, chunks); `tests/unit/test_ai_profile.gd`; the fight.
- **Sheets.** `references/screenshots/M10-T114 minbari_nial/` (the show's stills, the old hull, the model and the build; the changed parts of the commit stage).
- **Thrown out.** The hull of M10-T39 was placed from parts (`parts/nial.py`'s lofts) after `Minbari Liara fighter.stl`, 22.23 m; its record is this page's history in git.
