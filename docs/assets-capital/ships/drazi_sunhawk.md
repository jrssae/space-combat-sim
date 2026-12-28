# The Drazi Sunhawk

`assets/generated/drazi_sunhawk`. Class `cruiser`. Generator `tools/procgen/assets/drazi_sunhawk.py`. Its hull is the [Warbird](drazi_warbird.md)'s but for the
stern: `parts/drazi_hawk_{source,hull}.py` serve both ships, `parts/drazi_sunhawk_*.py` hold what is its own.

## Reference

- badhaircut55's model, CC BY-NC-SA (https://www.thingiverse.com/thing:4287565), in `assets/source/drazi_sunhawk/` (Git LFS): 134 812 triangles in 160
  shells. The hull is this mesh, so the built asset keeps that license.
- Length 350 m (Q188, Q262). Axes `--right=+y --up=+z --aft=+x`. Ship's frame: x starboard, y up, z aft from the nose, m. Box 252.1 x 79.9 x 350.0.

## Parts

| Feature | Size and place |
|---|---|
| Fuselage, its axis at y 14.7 | cut at z 110 and 169 into the nose, the waist and the after body |
| Three barrels | muzzles (±19.0, 14.7, 27.3) and (0, -4.4, 27.3), radius 0.99: the beam |
| Two gun pods | barrels (±87.8, 9.1 and 20.3, 50.9), radius 1.25: the plasma guns |
| Twelve racks | round the waist, z 116 to 142, each launching straight out from the axis |
| Three pods | z 93 to 207, one a side and one low; two jets each, mouths at z 206.5, radius 1.75 |
| Stern bulb and four claws | z 249 to 350, half width 22.4: the gravity drive |

Sections: nose 0.16, bridge 0.08, waist 0.14 (magazine), after 0.18 (reactor), stern 0.16 (engine), low pod 0.06, side pods 0.04, wings 0.03 and gun
pods 0.04 each. No bay, cradle, port, jump point or bridge view (Q237, Q253).

## The import

`core/shell_close.py` closes the open ends of the model's shells with the corners they have, `core/decimate.py` thins the dense ones to 48 100
triangles (class 60 000), a starboard pod or wing is mirrored to port. One 4096 px atlas, 53.3 MB of textures (14.7 MB in the low set; class 56 and 16): the shape is all in the faces, so
the normal map is all but empty and goes at half size, as the crease band's distances do, and the full set's color map has the better compression
(`hull_piece` in `tools/procgen/assets/drazi_sunhawk.py`, the Warbird's too). `--option full_maps=true` builds every map at 4096 px, 66.7 and 26.7 MB. Walls inside where a
section breaks off. Collision covers 99.1 % of the skin.

## Paint

- The Drazi gray (`styles/drazi_plating.py`, shared by the three Drazi ships) with this ship's reds, yellow, and shine: shares read off the show's
  two stills. The patterns and all maps are ours (`parts/drazi_hawk_paint.py`, `parts/drazi_sunhawk_marks.py`, `styles/drazi_sunhawk.py`).
- **Waist:** a yellow band under the twelve racks, which are its dark red-brown bars. The model laid over the still puts the show's band there, not
  on the thin fins aft of the waist, where the Warbird has its ring; those are gray here.
- **Prow:** red to z 44, its after edge torn into short teeth. **Pods:** pale noses, and a red panel along the outer face (the wing pods' top, the
  low pod's underside).
- **The bulb** glows in long uneven orange cells with round corners in a red web, about half of it cells: at a fifth of its light while the ship coasts and the
  whole under thrust ([engine light](../engine-light.md)).
- **Lamps:** one at the after end of each pod's red panel, and the canopy's two windows, dimly lit. All go out with the ship's lights.
- **Shine:** satin (`ROUGHNESS`, the colors `ENAMEL`), a little more or less from plate to plate (`SKIN.sheen`): broad white highlights with
  soft edges, as on the still's after body. No clear coat. `GLINT` roughens what is seen edge-on, so no plate flares against a low star.

## In the game

| | Sunhawk |
|---|---|
| Hull points | 5 000 |
| Beam | three barrels, one shot: 80 every 8 s, drawn from each (`more_tips`) |
| Plasma | four guns locked ahead, 6.5 a second each |
| Missiles | twelve racks, 6.7 a missile every 12 s, one after the other a second apart (`apart_s`), and one a press for a pilot, five rounds a rack: together what the planned two launchers of 40 did |
| Mass | 6.78e7 kg, the Warbird's; its inertia is the build's estimate |
| Handling (`handling.json`) | 40 deg/s, a half turn in 6.4 s; 14 m/s2 ahead, 7 back, 5.1 to the side |
| Drive | gravitic, no plume; six maneuvering jets with plumes ([engine light](../engine-light.md), "Maneuvering jets") |
| Jump | none of its own; it fits a jumpgate |

- **`fights_bow_on`** is set: its beam and its plasma guns are locked ahead.
- **Tests:** `tools/procgen/tests/test_drazi_sunhawk.py`, `tests/integration/test_drazi_sunhawk.gd` (what both hawks are held to: `drazi_hawk_steps.gd`), `tests/integration/test_fused_beam_and_jets.gd`.
