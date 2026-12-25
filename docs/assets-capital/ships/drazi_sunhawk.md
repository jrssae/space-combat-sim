# The Drazi Sunhawk

`assets/generated/drazi_sunhawk`. Class `cruiser`. Generator `tools/procgen/assets/drazi_sunhawk.py`, its parts `parts/drazi_sunhawk_{source,hull}.py` over
`parts/drazi_hawk_{source,hull}.py`, which the [Warbird](drazi_warbird.md) shares,
placeholder finish `styles/drazi_sunhawk.py`, measured table `parts/drazi_sunhawk_data/shells.json` (`tools/refview/drazi_sunhawk_measure.py`).

**Not in the game yet:** no catalog row, so nobody can pick or meet it, and `build all` leaves it out. **The look is not made.** The finish is one plain gray with a plain white drive; paint, lights, the drive's color and the look sheets are to come.

## Reference

- Badhaircut55's model, thing:4287565, CC BY-NC-SA, in `assets/source/drazi_sunhawk/` (Git LFS). The hull is the model's own faces, so the built
  asset keeps that license.
- Length 197 m (Q49). `chart-lengths.md` and Q188 say 350 m: the maintainer has to settle it. Every size comes from `LENGTH_M` in the measure script,
  so another length is that one number, a new table and a rebuild. Axes `--right=+y --up=+z --aft=+x`. Ship's frame: x starboard, y up, z aft from the nose, m.

## Parts

| Feature | Size and place |
|---|---|
| Fuselage, its axis at y 8.3 | cut at z 62 and 95 into the nose, the waist and the after body |
| Three barrels | muzzles (±10.7, 8.3, 15.4) and (0, -2.5, 15.4), radius 0.56: the beam |
| Two gun pods | barrels (±49.4, 5.1 and 11.4, 28.7), radius 0.70: the plasma guns |
| Twelve racks | round the waist, each launching straight out from the axis |
| Three pods | z 52 to 116, one a side and one low; two jets each, mouths at z 116.3, radius 0.99 |
| Stern bulb and five claws | z 140 to 197, half width 12.6: the gravity drive |

Sections: nose 0.16, bridge 0.08, waist 0.14 (magazine), after 0.18 (reactor), stern 0.16 (engine), low pod 0.06, side pods 0.04, wings 0.03 and gun
pods 0.04 each. No bay, cradle, port, jump point or bridge view (Q237, Q253).

## The import

`core/shell_close.py` closes the open ends of the model's shells with the corners they have, `core/decimate.py` thins the dense ones (134.8 k faces to
48.1 k; class 60 k), a starboard pod or wing is mirrored to port. Silhouettes against the model 0.992, 0.995, 0.989 (top, side, front). One 4096
atlas; walls inside where a section breaks off.

## In the game

| | Sunhawk |
|---|---|
| Hull points | 4 000 |
| Beam | three barrels, one shot: 80 every 8 s, drawn from each (`more_tips`) |
| Plasma | four guns locked ahead, 13 every 2 s each |
| Missiles | twelve racks, 6.7 a missile every 12 s: together what the planned two launchers of 40 did |
| Handling (`handling.json`) | 1.1 of the raider carrier's turning, 6 m/s2 ahead |
| Drive | gravitic, no plume; six maneuvering jets with plumes ([engine light](../engine-light.md), "Maneuvering jets") |
| Jump | none of its own; it fits a jumpgate |

- **`fights_bow_on`** is set: its beam and its plasma guns are locked ahead.
- **Tests:** `tools/procgen/tests/test_drazi_sunhawk.py`, `tests/integration/drazi_hawk_steps.gd` (the Warbird's test runs it), `tests/integration/test_fused_beam_and_jets.gd`.
