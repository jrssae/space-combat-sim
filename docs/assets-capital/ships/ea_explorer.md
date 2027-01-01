# The EA Explorer

`assets/generated/ea_explorer`. Class `dreadnought`. Generator `tools/procgen/assets/ea_explorer.py`, its parts
`parts/ea_explorer_{source,hull,middle,marks,finish}.py`, colors `styles/ea_explorer.py`, measured table `parts/ea_explorer_data/shells.json`
(`tools/refview/ea_explorer_measure.py`).

## Reference

- badhaircut55's model, thing:4343445, CC BY-NC-SA, in `assets/source/ea_explorer/` (Git LFS). The hull is the model's own faces, closed and rounded,
  so the built asset keeps that license. The look is read off the show's frame (Q236).
- Length 6 103 m. Axes `--right=-x --up=+z --aft=+y`. Ship's frame: x starboard, y up, z aft from the bow, m.
- **Not the model's:** the middle, z 2 460 to 4 130. The show has a toothed wheel and two pairs of thin vanes there; the model a closed drum and a
  module with four broad vanes. `ea_explorer_middle.py` draws the show's parts at the model's sizes.
- The ship is lopsided, as the model: the two bays are to port, the two round tubes to starboard.

## Parts

| Feature | Size and place |
|---|---|
| Hall | an open eight-sided hall in the bow, 460 m deep, six ribs, black at the back |
| Dome | stepped, on the hall's roof, z 448, 413 m across; two lit bands and two rows of windows |
| Bays (`bay_top`, `bay_low`) | x -111, y -165 and -254, z 330 to 425; 148 x 62 m mouths, no doors, three lanes each |
| Tubes | two round ones to starboard, open in front, 59 m wide: the ship's braking engines (`retro_points`, Q740) |
| Corner tanks, arc panels | six tanks and four panels a side; the name on the first pair |
| Truss | open lattice z 1 700 to 5 250 with two main tubes |
| Wheel | z 3 168, 760 m across its 18 teeth, turns at 0.05 rad/s (19 m/s and a tenth of a g at the rim) on a fixed collar |
| Vanes | z 3 405 and 3 505, 2 526 m from tip to tip |
| Stern | three engine pods a side with orange grills in front, two main nozzles and six outer ones, four fins |

Sections: bow 0.18, dome 0.05 (bridge), bays 0.07 (hangar), tanks 0.05 each side (fuel), panels 0.05 each side, truss 0.14, wheel 0.10, vanes 0.05,
stern block 0.11 (reactor), engines 0.05 each side. No bridge view (Q253).

## Fidelity and budgets

Silhouettes 0.991, 0.998, 0.992 (top, side, front; the middle left out of both), the lowest section 0.944 (0.90 passes), every region passes
(`ea_explorer_score.py`; the regions are scored at a quarter size, so its 1.5 m and 1 m steps are 6 m and 4 m here;
the bow's one 1 200 m shell is judged by its cameras and sections, not by piece fill).

74.3 k triangles (class 150 k), a 4096 atlas for the hull (panels about 0.6 m a texel) and a 2048 one for the wheel; 83 MB, 33 on low.
Far meshes: 16.1 k triangles from 13.4 km and 9.2 k from 25.6 km. They are the hull's own parts, thinned (`FarCare.own_shells`): a skin round the open truss
kept only 0.78 to 0.90 of its outline.

## Paint

- Neutral gray plates; yellow panels striped in brick red (76 m a pair, straight on one half of each panel and bent on the other) under a black band
  that carries the name, in the light of a flood lamp 52 m out on an arm over it (`ea_explorer_marks.NAME_FLOOD`; `shared.md`, `marks[]`); red and white checks on the tanks, red and yellow ones in the bays, stripes in the hall; a gray dome.
- **Shine** (`ea_explorer_finish.py`, roughness and metal only, never a color). The bare structure is sooty worn metal in 13 to 16 m patches, dull beside
  polished; panels, hall and bays are mottled paint with small chips; the checked rings are a glossier enamel. It is a marking of kind `refinish`,
  which sets its part's roughness and metal in the ORM map.
- **Glint** (`GLINT` in the style, a surface key other ships leave out): `specular` is the material's specular, 0.5 where not named;
  `grazing_rough` is the roughness a face takes on edge-on, so no plate flares white against a low sun; for the same reason the hull
  has no clear coat (`COAT`). The far meshes take `specular` only.
- **Lights.** The dome's bands and windows, the bays' lamps and windows, a warm lamp under each panel's band, the name's lamp on each flank, white points on eight antenna tips.
- **Engines.** The nozzles are dark and unlit: the game draws eight orange plumes by the thrust. Coasting shows neither plume nor glow;
  `engine_idle_glow` stays 0 and can be set (Q252, [engine light](../engine-light.md)).

## In the game

| | Explorer |
|---|---|
| Hull points | 60 000 |
| Weapons | none, and no interceptors (Q236). Its defense is 24 Starfuries, twelve in each bay |
| Handling (`handling.json`) | 3 m/s2 ahead on eight mains, 1.8 back on the two tubes, 1.4 sideways, 6 deg/s, reached in 5.5 s: a half turn in 37 s |
| Mass | 7.6e9 kg; its inertia is a solid box's |
| Jump | its own point, opening one ship length ahead |

- **Bays:** a wing of twelve leaves both bays together and comes home the same way (`carrier_launch.hulls.ea_explorer`). The rings inside a bay have no
  collision of their own: one hull round such a ring would shut the bay.
- **Too tall for a gate** (its vanes), so it always leaves by its own point.
- **Tests:** `tools/procgen/tests/test_ea_explorer.py`, `tests/integration/test_ea_explorer.gd`; scores `tools/refview/ea_explorer_score.py`.
