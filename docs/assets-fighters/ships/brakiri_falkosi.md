# Falkosi (`brakiri_falkosi`, M10-T40)

The Brakiri light interceptor (Q282): quicker and nimbler than the Starfury on a thin hull. `tools/procgen/assets/brakiri_falkosi.py` on the faction
fighters' writer (`faction_fighter.py`), with `parts/brakiri_falkosi{,_source,_cockpit}.py`, `styles/brakiri_falkosi.py`, `layouts.falkosi()` and the
measured table `parts/brakiri_falkosi_data/shells.json` (`tools/refview/brakiri_falkosi_measure.py`). Game side: `assets/ships/brakiri_falkosi.tres`,
`assets/weapons/falkosi_bolt.tres`, `assets/ai/brakiri_fighter.tres`, the catalogue entry, `ship_showcase`, free flight. No carrier launches it (Q49).

- **Reference.** Badhaircut55's model, thing:4289955, CC BY-NC-SA, in `assets/source/brakiri_falkosi/` (Git LFS): the hull is the model's own faces,
  rounded (Q259), so the built asset keeps that license. No show frame of it exists; the paint is the Avioki's (Q128).
- **Shape.** 15 m long, 12.07 m wide, 8.73 m high (`chart-lengths.md`); x to starboard, y up, z aft from the nose. A nose with the cabin (z 0 to 4.9), three
  booms with collars, a stern body open over the booms, two upper wings and one lower. Added, since the model has none: a braking jet on each upper
  collar and six side jets a side. Left out: the thin inlay on the lower wing's sides, which lies in the wing's own skin and would flicker.
- **Fidelity.** Silhouettes 0.989, 0.991, 0.983 (top, side, front); the lowest section 0.946; size within 2 %.
- **Look (approved, Q343).** Dark green plates, faint (tone 0.035) and nearly matt (`Sheen` coat 0.35, roughness 0.6), yellow bands on the three
  wings, a badge 0.8 m across, a dark groove round the nose.
- **Drive.** Gravitic, no nozzle and no plume (`main_plumes` false): a soft yellow light on the floor round the stern's dome, always on, twice as bright at full thrust
  (`engine_idle_glow` 0.5, so at rest it is as approved in Q343).
- **Hardpoints.** Two `muzzles` at (±0.724, 1.561, 0.153), bored 0.24 m deep, taking turns; a `weapons` mount `guns`; two `pods` for the drive, a braking jet
  each; the cosmetic `rcs` jets; nav lights; the eye at (0, 2.2, 2.4).
- **Cockpit.** The window is the canopy's own rim with a thin frame. Light green deck and ledges, dark green surrounds, the uniform screens and lamp row.
  Its lamp is a soft pale green one (`ShipSpec.cabin_lamp_color`): the usual red turned the greens brown. Every other cockpit keeps the default.
- **Break-up.** `hull`, `nose`, `wing_l`, `wing_r`, `fin`; `damage_layout` `delta`.
- **Budget (Q38).** 34 112 triangles of 40 000, one 2 048 px atlas with a 4 096 px normal map and a half-size low set; far mesh 1 200 triangles.
- **Mass and inertia** from the hull at the Starfury's areal density: 17.6 t, (293 000, 313 200, 119 600) kg m2.

## In the game

| | Falkosi | Starfury |
|---|---|---|
| main thrust | 33 m/s2 | 30 m/s2 |
| retro thrust | 19.8 m/s2 (60 % of main) | 30 m/s2 |
| sideways | 16.5 m/s2 | 15 m/s2 |
| turn-in (pitch, yaw, roll) | 1.73, 1.73, 3.45 rad/s2 | 1.57, 1.57, 3.14 rad/s2 |
| top rates | 66, 66, 99 deg/s | 60, 60, 90 deg/s |
| fuel | 11.6 t (ten minutes of mains) | 28.8 t |
| hull | 200 | 300 |
| gun | 10 a bolt, two barrels in turn every 0.1 s (100/s for a burst), 50/s sustained | 10 every 0.125 s (80/s), about 36/s sustained |

- **Gun.** `falkosi_bolt`: violet, the Avioki's bolt; 1 000 m/s, the barrels' lines cross at 800 m.
- **Pilot.** `brakiri_fighter`: skill 0.7, readier to evade (1.0), less aggressive (0.4), and it breaks off at 35 % of its hull.
- **Balance** (a little weaker than the Starfury, Q744: [T358](../../milestones/m10/T358.md); hull 200 since then, 220 before). As first built, `tests/fixtures/scenarios/falkosi_fight.json` at
  `Engine.time_scale` 1, 300 s, seeds 11 to 20: the Falkosis win 4 of 10 (12, 14, 17, 20), the Starfuries 6. At hull 180 and damage 7 they won none of five, at 240
  and 9 none of five: the punch counts for more than the hull.
- **The tier's term.** `tier_hit_scale` 1.8, fitted at time scale 1 with six against six Starfuries (seeds 101 to 106): in full the Falkosis win 2 of 6 on 695 hits
  to 516; the tier at 1.8 gives 3 of 6 on 386 to 280, at 2.3 4 of 6, at 2.8 5 of 6.
- **Sounds.** The small craft's shared placeholders, as the other fighters'.
- **Tests.** `tools/procgen/tests/test_brakiri_falkosi.py`, `tests/unit/test_brakiri_falkosi.gd`, the pilot in `test_ai_profile.gd`, the Falkosi's row in
  `tests/integration/test_faction_fights.gd`.
- **Sheets.** `references/screenshots/M10-T40 brakiri_falkosi/`.
