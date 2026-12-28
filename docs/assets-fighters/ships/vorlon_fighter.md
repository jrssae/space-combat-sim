# Vorlon fighter (`vorlon_fighter`, M10-T42)

The Vorlon light fighter, 36.0 m long, 26.1 m wide and 26.0 m high with its petals open, 12.1 m across with them closed. It **draws the fan
model's own faces**: "Badhaircut55", thing:4238775, CC BY-NC-SA 4.0 (`docs/third-party.md`), in Git LFS as
`assets/source/vorlon_fighter/Vorlon_Light_Fighter_pedals_open.stl`; without that file the asset is left out of a build and its tests skip.
`tools/procgen/assets/vorlon_fighter.py` builds it, `parts/vorlon_fighter_source.py` reads the model, `parts/vorlon_fighter.py` holds its parts,
the petals' hinges, the eye and the beams' ends, `styles/vorlon_fighter.py` its paint. Outputs: `vorlon_fighter.glb`, its four maps and their
`_low` set, a far mesh, the OBJ, five chunks, `hardpoints.json`, `manifest.json`. Game side: `assets/ships/vorlon_fighter.tres`,
`assets/weapons/vorlon_fighter_lance.tres`, `assets/ai/vorlon_fighter.tres`, the catalogue entry `vorlon_fighter` (faction `vorlons`, role fighter).

- **The model.** 17 closed shells: the body, four lobes with a tendril out of each, four petals each on its arm. The tendrils are the bow (the file's
  `-x` is ahead, `+z` to starboard, `+y` up). The port side is the starboard one mirrored. Frame: x to starboard, y up, z aft from the tendrils' tips,
  x = y = 0 on the axis; `manifest.centroid_offset` is (0, -0.002, 24.84).
- **Fidelity.** `.venv/bin/python3 -I tools/refview/vorlon_fighter_score.py`: silhouettes top 0.997, side 0.996, front 0.993; fifteen sections, the
  lowest 0.991; sizes within 0.3 %; no two faces in one plane. The file leaves some rims open where the petals join their arms, so the sections are
  scored against the same shells with those holes closed (`source.repaired()`); against the raw file three read lower: the petals' tips 0.954, the
  arms 0.820, the petals' roots 0.776. The script prints both.
- **Paint** (Q235; after the book's render, `references/show/m10/vorlon_fighter/01.jpg`). The Vorlons' living skin (`organic.VORLON`, the
  [sheen layer](../../assets-capital/shared.md)) at this hull's size: yellow-green, its tone wandering by 30 %, with near-black blotches
  up to a meter across that swell and shrink slowly; the petals' insides blue with the same black, the stern near black. **About one in
  five is red**, by the ship's own name, with its far mesh, its folded petals, and its wreck (`HullSheenMaterial.variant_of_asset`). The
  blotches lie in the whole hull's space, so they run on over the petals' and the wreck's pieces (`piece_offset`). The render's gray
  bands and split tendrils are left off.
- **Sheen.** Gloss: roughness 0.3, metal 0.1, three quarters of the clear coat, almost no iridescence. Fine duller strokes along the hull
  (`BRUSHED`) break the white highlight up as in the render. The petals' insides are matte (0.85): a gloss there flared white against the
  sun. A surface entry's `glint_fade` spreads the highlights where the hull turns too sharply for a pixel and takes the gloss off edge-on
  skin, or rims and tendrils break up into white dots; its `matte` dulls the far mesh, whose flat faces would flash.
- **The petals** (Q228, Q250) stand open in flight and close in a fight and in a bay: each turns 45 degrees about its hinge at the stern in 2.5 s
  (`data/ships/wing_folds.json` `parts`, `WingFoldNode`). A fight starts with its first shot or the first hit it takes and ends 10 s after the
  last. Closed they are clear of the body by 0.68 m. The hit volumes follow at the end of a turn; the far mesh has a closed twin. Seen
  from the cockpit the hull is drawn whole, since the eye is inside it.
- **The weapon** (`vorlon_fighter_lance`): four thin green beams from the tendrils' tips meet midway between them, and one beam goes ahead from
  there, locked to the nose, but for the player's: that swings to the selected target within 15 degrees (Q444) (`WeaponSpec.beam_gather_width_m`, `BeamDraw.add_gather`). 120 damage in a pulse of 0.6 s every 3 s, 1 500 m. The beams start
  5 cm inside the tips. For the player a tap of the trigger fires, a hold raises the shield (Q442).
- **The shield** (Q235, Q281): while it fires, from its shot until 3.2 s after, and while the player holds the trigger, half the damage of every bolt and beam from within 45 degrees of the
  nose is stopped (`data/ships/bow_shields.json`, `BowShield`). Blasts and rams go through, and the hull does not heal meanwhile. In the core this is target flag 16: such a hit is
  landed by `Damageable` in place of the kernel, so both paths share one rule.
- **The drive** (Q252): a ring of sixteen slots at the stern, glowing yellow, a material of its own (`vf_drive`); at rest it keeps a fifth. No plume, no attitude
  jets, no running lights.
- **The pilot's eye** is at (0, 2.1, 2.2) in the hardpoints frame, above the axis, so the ball of light where the beams meet lies 4.4 degrees below the
  aim point. There is no cockpit mesh: the pilot looks out through the skin (Q280, Q352; `hull_organic_inside.gdshader`,
  `HullSheenMaterial.set_inside`), which is clear within 25 degrees of the aim point; from 40 degrees its blotches are a veil 10 % opaque.
  The four tendrils stand solid round the aim point in the paint they wear outside (`hull_prongs.gdshader`, a second pass over the clear skin);
  they come in from 6 to 12 m ahead of the hull's middle, where they leave the lobes,
  the upper one farther ahead, short of the crest of its bow, which the pilot sees from below. The manifest's `prongs` says where they are
  (`PRONGS` in `parts/vorlon_fighter.py`).
- **Death.** It bursts at once (no staged break-up, which is the Starfury chunks' own), `heavy_fighter_death`; its chunks are `hull` and the four petals.
- **Collision.** 48 boxes; between the tendrils and between the petals it is open.
- **Budget (a fighter).** 38 838 triangles of 40 000; one 2 048 px atlas with a 4 096 px normal map, 29.3 MB of 32, the low set 7.3 MB of 10.
  **Far mesh:** 1 200 triangles from 284 m, held by `assert_far_mesh_holds`.
- **Mass and inertia** from the skin that shows at the Starfury's areal density: 172.5 t, (14 302 000, 14 301 700, 10 937 300) kg m2.
- **Flight** (set by hand, nothing measured from the show): 36 m/s2 ahead and astern, 18 m/s2 sideways, 1.73, 1.73, 3.45 rad/s2, 66, 66, 99 deg/s;
  gravitic. Hull 600. `tier_hit_scale` 2.8 is the Nial's, not fitted for this ship.
- **Pilot.** `vorlon_fighter`: the allied Starfury pilot's skill, a little more aggressive, breaks off below 15 % hull.
- **Tests.** `tools/procgen/tests/test_vorlon_fighter.py`; `tests/unit/test_vorlon_fighter.gd`, `test_vorlon_fighter_look.gd`, `test_bow_shield.gd`, `test_wing_fold.gd`;
  `tests/integration/test_vorlon_fighter_in_flight.gd`; the fight in `test_faction_fights.gd` (`vorlon_fight.json`, four a side).
