# The Drazi Warbird

`assets/generated/drazi_warbird`. Class `cruiser`. Generator `tools/procgen/assets/drazi_warbird.py`. Its hull is the Sunhawk's but for the
stern, so most of its code is shared: `parts/drazi_hawk_{source,hull}.py` serve both ships, `parts/drazi_warbird_*.py` hold what is its own.

## Reference

- badhaircut55's "Drazi Warbird", CC BY (https://www.thingiverse.com/thing:4287588), in `assets/source/drazi_warbird/` (Git LFS): 92 725
  triangles in 155 shells, 150 of them the Sunhawk's too. The hull is this mesh; what is built from it keeps the credit.
- Length 350 m (Q188, Q262). Axes `--right=+y --up=+z --aft=+x`. Ship's frame: x starboard, y up, z aft from the nose, m. Box 252.1 x 79.3 x 350.0.
- No picture of the ship is known. A game's painting of the same hull says where the red goes; the show's Sunhawk what the colors are.

## Parts

| Feature | Size and place |
|---|---|
| Fuselage, its axis at y 15.0 | cut at z 110 and 169 into the nose, the waist and the after body |
| Three barrels | muzzles (±19.0, 15.0, 27.3) and (0, -4.0, 27.3), radius 0.99: the beam |
| Two gun pods | barrels (±87.8, 9.4 and 20.6, 50.9), radius 1.25: the plasma guns |
| Twelve racks | round the waist, z 116 to 142, each launching straight out from the axis |
| Three pods | z 93 to 207, one a side and one low; two jets each, mouths at z 206.5, radius 1.75 |
| Cowl | z 249 to 350, half width 22.4, over the gravity drive; sixteen sunken windows in four rows, four strips along it |

- **Sections:** the Sunhawk's twelve, with its shares of the hull points. No bay, cradle, port, jump point or bridge view (Q237, Q253).
- **Changed in the model:** every shell is closed (`core/shell_close.py`; a gun pod's plate wound the wrong way is turned) and the dense ones are thinned; the cowl and the canopy keep every
  face, for the frames of their windows. The starboard pods and wing are mirrored to port.
- **The windows** (`drazi_warbird_hull.windows`, on `parts/panes.py`): the sixteen floors, 1.4 m deep in the cowl, are a module of their own in
  the `drive` material, so only they glow.

## Budgets

51 156 triangles (class 60 000) in one 4096 px atlas (0.153 m a texel), 66.7 MB of textures (26.7 MB in the low set), over the class's 56 and 16 MB: the crease band map takes 10.7 MB of either set. The far mesh has 1 800
triangles and takes over 2.8 km out. 143 collision shapes in 12 sections; they cover 99.0 % of the skin.

## Paint

- The Drazi gray and reds (`styles/drazi_plating.py`, shared with the Stormfalcon): shares read off the show's Sunhawk between spots in the
  same light. The patterns and all maps are ours (`parts/drazi_hawk_paint.py` for both cruisers, `parts/drazi_warbird_marks.py`,
  `styles/drazi_warbird.py`).
- **As the Sunhawk:** calm gray plating that leans to violet, red racks round the waist, red-brown bars on a yellow ring, pale unlit front ends
  on the three pods.
- **Its own:** a red nose cone that runs out in ragged fingers, one under each fin; red strips on the tops and undersides of the pods; a darker
  cowl with four lighter strips.
- **Shine:** polished plating (roughness 0.38, the reds and the pale ends 0.36), a little more or less from plate to plate (`SKIN.sheen`), with
  long white streaks along the curves, as the painting of the hull has them; no clear coat. `GLINT` lifts the highlight and roughens what is
  seen edge-on, so no plate flares against a low star.
- **The windows** glow in uneven orange cells in a red web, at a fifth of their light while the ship coasts and the whole under thrust
  ([engine light](../engine-light.md)). No other lamp; the canopy's two panes are dark glass.

## In the game

`assets/ships/drazi_warbird.tres`, catalog id the same. It stands in `ship_showcase`, and free flight offers it.

| | Warbird |
|---|---|
| Hull points | 8 000 |
| Beam | three barrels, one shot: 64 every 8 s, drawn from each (`more_tips`) |
| Plasma | four guns locked ahead, 5.2 a second each |
| Missiles | twelve racks, 5.36 a missile every 12 s, one after the other a second apart, and one a press for a pilot, five rounds a rack |
| Handling (`handling.json`) | the Sunhawk's: 40 deg/s, a half turn in 6.4 s; 14 m/s2 ahead |
| Mass | 6.78e7 kg; its inertia is the build's estimate |
| Drive | gravitic, no plume; six maneuvering jets with plumes |
| Jump | none of its own; it fits a jumpgate |

- **Damage:** its beam takes 1.2 times the Sunhawk's, its plasma cannons slightly more, its missiles 80 %: it scores 65 to the Sunhawk's 40.
- **`fights_bow_on`** is set: its beam and its plasma guns are locked ahead.
- The beam and the missiles have no sounds yet, as the Sunhawk's.
- **Tests:** `tools/procgen/tests/test_drazi_warbird.py`, `tests/integration/test_drazi_warbird.gd`; both share what they ask with the Sunhawk's.

## Checks

- `tools/refview/drazi_warbird_measure.py` (on `drazi_hawk_measure.py`) writes `parts/drazi_warbird_data/shells.json`: every shell, its box and its part, the barrels, the
  racks and the nozzles.
- `python -m tools.refview.drazi_hawk_score drazi_warbird`: outlines 0.994 (top), 0.998 (side) and 0.982 (front), sizes to 0.02 %, all
  thirteen sections at 0.97 or more, all seven regions pass.
