# Faction fighters (M10-T38 to T42)

The other factions' fighters as pooled AI fighters: each a generator held to the 90 % rule against its reference STL, a
`ShipSpec`, a catalogue entry, a pilot profile and a seeded fight against Starfuries. What they share is in
`tools/procgen/assets/faction_fighter.py` (mass and inertia from the hull, chunks with joints, the files a pooled fighter
writes, the half-size low texture set of Q52) and the generic lofts and boxes of `tools/procgen/parts/frazi.py` (`wing_loft`,
`lens_body`, `hex_loft`, `fitted_box`, `oval_nozzle`, `canted_fin`, `retro_port`). The Earth Alliance's own fighters are in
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
  (from ahead a shallow ">"). 3 344 triangles.
- **Fidelity (the 90 % rule).** Top 0.957, side 0.965, front 0.928; length 1.000, width 1.000, height 1.001 of the model's
  (`.venv/bin/python3 -I tools/refview/compare.py references/Narn_Fighter.stl narn_frazi --length 16.8 --right=-x --up=+z
  --aft=+y`; overlays in `references/screenshots/M10-T38 Frazi/compare/`). Fighters need no per-part sections.
- **Hardpoints.** `muzzles` `left` and `right` at the barrels' tips along -Z (they take turns); a `weapons` mount `guns`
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
- **Look** (Q102; judging it is (H)). Pale grey-white plating with dark seams on the Narn pack's wear (chipped edges, grime,
  streaks; the subtle seams of every hull after Q69, plates sized for a 17 m hull), two orange-red chevrons across each wing
  root top and belly pointing forward, a dark red band inside the outline's outer edge and on the fins' tips, dark glass,
  dark metal nozzles with orange-white throats, soot behind the nozzles and retro ports. No livery.
- **Budget (Q38, a fighter).** 3 344 triangles of 40 000. One 2 048 px atlas with a 4 096 px normal map: 29.3 MB of 32. The
  low set is a mip level down, its glow map included (Q52): 7.3 MB of 10. **Video memory measured** (oscar: Radeon R9 200 /
  Tahiti, RADV, `forward_plus`, 1920x1080, the game's scene with and without the model): 29 MB with the high set, about 7 MB
  with the low.
- **Mass and inertia from the hull.** The hull's area (311 m2) at the Starfury's areal density (its 48 t over its hull's
  578 m2: 83 kg/m2) gives 25.8 t; the inertia is that mass spread evenly over the visible skin: (383 000, 475 500, 110 200)
  kg m2. The `ShipSpec` carries both.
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
  | gun | 12 a bolt, two barrels taking turns every 0.15 s (80/s for a burst), 40/s sustained | 10 a bolt every 0.125 s (80/s), about 36/s sustained |

- **The gun.** `frazi_gun` keeps T03's numbers (12 every 0.3 s a barrel): its row now says `barrels: 2` and names its
  `.tres`, as `pulse_cannon_ef`'s does. The two barrels take turns, a bolt every 0.15 s, and the capacitor (200, 12 a bolt,
  40 a second) holds the sustained rate to 12 per 0.3 s, 40/s against the Starfury's 36. Narn amber bolts
  (`capital_bolt_narn.tres`), 1 000 m/s, converging at 600 m (the barrels are 2.9 m apart).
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
- **The tier's term** (`tier_hit_scale` 3.3, fitted as M7-T16 refit the raider's, §17.14): six Frazis against six allied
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
