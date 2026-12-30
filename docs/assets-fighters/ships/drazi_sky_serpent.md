# Sky Serpent (`drazi_sky_serpent`, M10-T39, T93, T94, T96)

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
  boxes. **The light shells by their own faces** (2026-12-25): a loft through sections bends the canopy and a box hides a rod, so the
  drawn mesh takes the fuselage's fore piece (its open mouth included), the deck, the dorsal housing with its U-shaped run of
  windows, the strakes and the 30 fittings 0.1 m and longer from the table's "shells" (`parts/sky_serpent_shells.py`): the model's
  corner points and faces, a fitting's thinned until a corner moves more than 1 cm (a rod: 3 % of its width), a pair standing halfway
  between its two sides (they differ by millimeters). Round buttons are 14-sided. The measured skin that gives the mass, the frame
  and the burial tests still takes the lofts and boxes. 21 984 triangles. **Thinned (T94):** the mesh lofts a lean subset of the table (`sky_serpent.lean`): a station or ring point goes where the
  rest stands in for it within 1 cm (`LEAN_TOL_M`; `LEAN_TOLS`: 2 cm on the fin, collars, keel, ridge, deck and pylon, 1.5 cm on
  the wing, 0.6 cm on the tail bulb and strakes, whose last fuselage section is small), a miss not counting where both lie 3 cm
  inside another shell. 14 658 triangles (34 748 at T93): the lofts 33 328 to 13 238, the 62 fittings unchanged (1 420); the gun
  bores (2026-11-30) brought it to 14 850. The burial tests, collision boxes, mass and frame stay the full table's (`placed_parts`).
- **Fidelity (the 90 % rule).** With the shells drawn (2026-12-25): silhouettes 0.996, 0.994, 0.979; the 29 sections all pass; **per-piece
  fill 59 of 66** (22 before), the other seven waived in `docs/milestones/m10/T93.md` and held by the Python test on the rows of the cut
  that the model itself closes. Before: Silhouettes: top 0.994, side 0.987, front 0.966; length 0.999, width 0.997, height 1.000 of the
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
  on the spine, a lamp over it, the cabin glow at the eye; the centre of mass on the drive's line.
- **Cockpit** (2026-12-25; `parts/drazi_sky_serpent_cockpit.py`; judging it is (H)). The eye sits in the front of the dorsal housing
  (authored 0, 1.72, 4.22), level with the middle of its windows, and looks out through the model's own panes: the front one and the
  long side one to either hand, open to 130 degrees off the nose. The nose lies below their sills, so the cockpit view leaves out the
  fore fuselage, the housing and the middle fittings (`ROUND_THE_PILOT`: their paints are named `..._canopy`), the wing
  roots and strakes where they reach into the cabin, and the front window's
  middle bar, which would stand across the aim. The housing is small (its glass 0.3 m from the eye), so the cabin is drawn three times
  as large about the eye: the same view, with room for the uniform screens (`screens`). Near-black, green-gray columns, yellow glyph
  strips, green circuit boards, red-framed displays, a seat with lit slots; paints in `styles/drazi.COCKPIT`, glows in
  `MeshMaterials.COCKPIT_GLOW`, its light baked in the vertex colors. The glyphs are our own.
- **Collision.** 18 boxes named by part: the fuselage in three, each pod in two, the pylon, each wing in three, each fin.
- **Chunks.** `hull` (fuselage, antennae), `wing_l`, `wing_r` (a wing with its fin and pod), `pod` (the ventral pod and its
  pylon); `damage_layout` `delta`.
- **Look** (T93, Q111, lightened by T96, from the fighter's own stills in `references/ship references/drazi_sky_serpent/`; judging it is (H)).
  `styles/drazi.SKY_SERPENT`: the Drazi pack's finish (long plates with a mild tint, little wear,
  the subtle seams after Q69) in a **light lilac-grey** (#ACA6B6; panels #A09AAA, the pylon and frames #6E6A78; T93's dusky #8E7AAA read too dark in the
  showcase, T96), **rust-red**
  (#7E3426) over the cone ahead of z 4.2 and the pods' first 1.4 m, the pods' gun bores' floors lit pale pink-white (glow 2.0; T93 painted the whole point), the twin
  nozzles' throats orange under thrust and dark without (Q680), two rows of lit orange ports on each flank of the tail bulb (glow 3.0, 85 % lit). The housing's
  own windows are the only ones, dark smoked glass; the nose ahead of them is plain red. No rings: T39's red-orange rings came from the Drazi capitals' stills and no Sky Serpent
  still shows them (the capitals' `DRAZI` pack keeps them). Read across the stills, allowing for each shot's light: under a warm
  sun the hull is mauve to lilac (`Pasted image`, `Pasted image (4)`), under grey light near black with a green cast (`Pasted image
  (3)`), far off a dark lilac-grey (`Pasted image (2)`); `01.jpg` is washed orange; `02.jpg` shows a Drazi capital, not the
  fighter. The game's warm key light turns a neutral mauve taupe, so the base leans blue. **T96 (Q114):** the mauve and pink
  in `Pasted image` and `Pasted image (4)` is mostly the red blasts' light; the stills under neutral light read grey, so the hull
  went light silver-grey with a faint lilac tint (the maintainer chose the stronger of two strengths). Sheets:
  `references/screenshots/M10-T93 Sky Serpent/compare_visual/sky_serpent_compare_visual.png` (each still beside the build at a
  near angle, the STL's views); `references/screenshots/M10-T96 Sky Serpent lighter/sky_serpent_lighter_sheet.png` (before,
  #9C92AC and #ACA6B6 in the showcase's light, beside the stills). Left for (H): the lilac's exact shade, the ports' size and count; the reference's small
  fittings (vents, grilles, the pods' rails) are left out.
- **Shine.** The gray skin is barer metal than the pack's, metal 0.66 and roughness 0.33, so it goes dark away from the light and carries a bright
  band along the lit edge; the red paint keeps metal 0.5 and roughness 0.42 (`RED_FINISH`); the clear coat is 0.4 of the hulls' at roughness 0.5.
- **Budget (Q38, a fighter).** 21 984 triangles of 40 000 (14 850 before the shells, 14 658 before the gun bores, 34 748 at T93, 4 536 at T39); 29.3 MB high, 7.3 MB low (the maps are unchanged in size). **Video memory measured** (oscar, Radeon R9 200 /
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
- **The fight.** `tests/integration/test_faction_fights.gd` (the Sky Serpent row): the slow test (seeds 1 to 3, sped up 6x, the tier off as the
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
