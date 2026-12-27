# `centauri_primus_driver` (M10-T296)

The Centauri [Primus](centauri_primus.md) with a mass driver under its bow, from the same source model, which has the driver's shells. The
hull, its paint, lights, bay and body frame are the Primus's own; this page has what differs. The driver's rules:
`docs/architecture/capital-ships/mass-driver.md`.

| What | Where |
|---|---|
| Generator | `tools/procgen/assets/centauri_primus_driver.py`, on `centauri_primus.py` |
| The driver: shells, drums, paint, collision, lamps, cradle | `tools/procgen/parts/centauri_primus_driver.py` |
| Colors | `tools/procgen/styles/centauri_primus_driver.py` |
| Tests | `tools/procgen/tests/test_centauri_primus_driver.py` (the build), `test_centauri_primus_driver_layout.py`; `tests/integration/test_mass_driver.gd` |

| | |
|---|---|
| Length, span, height | 1 670, 935.1, 299.3 m, as the Primus |
| Triangles (capital budget 100 000) | 85 624 without the turrets, the driver 11 102 of them |
| Driver's atlas | 1 024 px beside the hull's 4 096 |
| Textures, high and low set | 71 and 28 MB by the manifest |
| Collision | covered 1.0 at 1.5 m, within reach 1.0 at 9 m; at most 64 shapes a section |
| Mass | 8.8e8 kg, 7 % over the Primus |
| Hull points | 45 000: the Primus's 42 000 and the driver's 3 000 |
| Strength score | 80 (the Primus 90) |

- **The driver** is a piece of its own that never moves (`PieceSpec.fixed`) and a section, `driver`. Shot off, both go.
- **Size.** The show's drums are bigger than the source model's: 90 m across here. To clear the two lower big turrets, which turn all the way
  round, the whole driver hangs 10 m lower than in the model. The big plate of the cradle keeps the show's size.
- **Six turrets.** The drums stand where the lower small turrets were (`turret_small_low_r` and `_l`), so those and their seats are left out.
- **The rock** is no part of the asset: the game takes one of its asteroids, stretched to 82 x 68 x 78 m to fill the cradle, and darkened.
- **`mass_driver` in `hardpoints.json`:** `lamps` (sixteen, each with its drum and its `place` in the run), `drums`, `cradle`, `rock_half_m`,
  `rails_fore`, and the section and piece it is.
- **Docking** as on the Primus, both berths, with one keep-out box more under the lane (`data/capitals/ship_docks.json`).
- **In the game:** free flight offers it, it stands in the Centauri row of `ship_showcase`, and `mass_driver_showcase` puts the player in one
  over Epsilon III beside an asteroid field.
