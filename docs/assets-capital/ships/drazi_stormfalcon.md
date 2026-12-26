# The Drazi Stormfalcon

`assets/generated/drazi_stormfalcon`. Class `capital`. Generator `tools/procgen/assets/drazi_stormfalcon.py`, its parts
`parts/drazi_stormfalcon_*.py`.

## Reference

- badhaircut55's Stormfalcon, CC BY-NC-SA (https://www.thingiverse.com/thing:4287601), in `assets/source/drazi_stormfalcon/` (Git LFS):
  358 283 triangles in shells that pass through each other. The hull is this mesh; what is built from it keeps its license.
- Length 820 m (`chart-lengths.md`). Ship's frame here: x starboard, y up, z aft from the nose, m. Box 706.0 x 200.2 x 820.0.
- Where the model and the one picture differ, the model's shape stands. The picture says where the red goes, the show's Sunhawk what the
  colors are.

## Parts

| Part | Where (starboard) | How built |
|---|---|---|
| Fore hull, ribbed band | z 0 to 504, band z 357 to 458 | the model's one shell, cut open under the bow for the bay |
| Solar cannon | muzzle (0, 90.5, 191.0), on the spine | the model's barrel, open 63 m deep; the lens 5 m inside it is ours |
| Plasma guns, four | muzzles (61.2, 42.7, 90.6) and (40.6, 5.5, 63.0) in the blisters on the bow | the model's |
| Heavy particle guns, four | muzzles (128.2, 51.2, 235.2) and (128.2, 30.6, 244.4) on the inner pods | the model's |
| Interceptor | the ball under the waist (0, -19.6, 470.4) | the model's ball |
| Bay | mouth under the bow, 58 x 15 m, 66 m deep, z 154 | ours; see below |
| Waist, well, conduit, keel | z 458 to 664 | the model's; the well over the waist is the solar cannon's machinery |
| Bulb and its cage | z 612 to 820 | the model's; the bulb is a closed shell inside an open cage |
| Engines, eight | two at the end of each inner pod (z 598) and each outer pod (z 600) | the model's outlets; all are mains |
| Collar discs | round the outer pods' noses, z 372 | the model's; twelve maneuvering jets (`jets[]`), each straight out of its collar, with short plumes as the ship turns |

- **Changed in the model:** every shell is closed (`core/shell_close.py`) and thinned. First the hairline cracks in from its rims are shut;
  a rim that bends out of a plane is closed 3 m inside the part it stands in, since a filling flush with the skin draws dark teeth there.
  The spine fins' open foot is drawn down into the hull first (`drazi_stormfalcon_source._footed`), or its filling would lie in the open.
  The inner wings' ends are drawn 0.35 m into the pods and the cage's front 0.1 m aft, each out of the plane of a wall it touched.
- **The bay** (`parts/drazi_stormfalcon_bay.py`): the model has none. The hall slants up into the bow at 25 degrees from the belly, so a
  craft leaves down and ahead, under the nose. The hull's shell is cut at the hall's four sides and the hall's walls are sewn to the cut, so
  hull and hall stay one closed shell. Three lanes, each with rails and a door at the back that leads to the hangar.
- **Not cut into render sections:** the hull fits the budget whole.
- **Charts** (`parts/drazi_stormfalcon_charts.py`): long curved shells are parted into cells and each chart is turned to lie snug in its box.
  The same atlas then holds a texel of 0.43 m.

## Budgets

98 811 triangles in one 4096 px atlas (0.43 m a texel), 66.7 MB of textures (26.7 MB in the low set); the files take 45 MB on disk. The far
mesh has 3 020 triangles and takes over 6.5 km out, where the outline matches to 0.985 or better. 185 collision shapes in 12 sections, 28 at
most in one; they cover 99.8 % of the skin.

## Paint

- The gray, the reds and the bulb are measured off the show's Sunhawk, as ratios between spots in the same light; the picture of the ship
  says where the red goes. The pattern and all maps are ours (`parts/drazi_stormfalcon_marks.py`,
  `styles/drazi_stormfalcon.py`, on the Drazi ships' shared `styles/drazi_plating.py` and `parts/drazi_cells.py`).
- Calm gray plating that leans to violet, with a few dark joints round the bow. Red: the gun blisters, the ribbed band, the panels round the
  bulb's front, the spine's tip. White: the spine and its fins. Dark: the grooves between the ribs, the guns, the outlets.
- **Shine:** satin (roughness 0.50, the reds and the white 0.45), a little more or less from plate to plate (`SKIN.sheen`), so a soft streak runs
  along the curves as on the show's Sunhawk; no clear coat. `GLINT` roughens what is seen edge-on, so no plate flares.
- The picture's green, yellow, pink and blue are left out.
- **Lamps:** the bay's, and rows of dim windows on the three blocks in the bow's frame. No other.
- **The bulb** glows orange and red through the 28 openings of its cage at all times; the bars between them are plating. The panes are on a
  `drive` surface whose manifest entry says `lit_by` "beam", so `BeamChargeLight` shows them at 0.55 of their light and raises them to the
  whole while the solar cannon charges and fires. It is no engine's light: it goes out with the ship's lights and dies with a disabled ship.

## In the game

`assets/ships/drazi_stormfalcon.tres`, catalog id the same. It stands in `ship_showcase`, and free flight offers it.

| | Stormfalcon |
|---|---|
| Hull points | 16 000 |
| Solar cannon | a beam of 3 s every 25 s, 300 a second, locked ahead |
| Heavy particle gun, four | locked ahead, 52.5 a shot |
| Plasma gun, four | locked ahead, at twice the weapon's damage |
| Interceptor | one, the ball |
| Fighters | 13 Sky Serpents in wings of 7 and 6 |
| Jump | its own point |
| Mass | 2.61e8 kg; its inertia is the build's estimate |
| Drive | reaction, retros at half the mains (stand-ins at the mains' places); no plume and no glow while it coasts |

- **Damage:** the planned hull had two solar cannons, six heavy guns and four plasma guns; the model carries one, four and four. So
  `loadouts.json` gives each gun more (`damage_scale`, `weapon_damage`), and the ship keeps its planned strength.
- **Guns ahead:** all nine meet on the middle line at the target's range, no nearer than 504 m; `fights_bow_on` is set.
- **Launch:** a craft breaks off downward as soon as it is clear of the mouth (`break_up` -1), so it stays under the beam. A returning one is
  taken in from 220 m out (`capitals.json`, `carrier_launch`).
- **Docking:** none for other ships.
- **Balance** is M10-T90's. **Sounds:** the solar cannon has none of its own yet.
- **Tests:** `tests/integration/test_drazi_stormfalcon.gd`, `tools/procgen/tests/test_drazi_stormfalcon.py`; its turn in
  `test_warship_turns.gd`.

## Checks

- `tools/refview/drazi_stormfalcon_measure.py` writes `parts/drazi_stormfalcon_data/shells.json`: every shell, its box and its part, the
  barrels and the nozzles.
- `tools/refview/drazi_stormfalcon_score.py shapes|sections|regions`: outlines 0.996 (top), 0.997 (side) and 0.992 (front), sizes to
  0.03 %, all sections at 0.90 or more, all eight regions pass.
