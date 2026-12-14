# Nial (`minbari_nial`, M10-T39)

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
