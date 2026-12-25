# `isa_victory` (M10-T34)

The Interstellar Alliance's Victory-class destroyer at **2 990 m**, drawn from its source model's own shape
(`docs/research/stl-as-the-model.md`). The forward pod is its bow, the one wing its top. A dreadnought by its budget class.

| What | Where |
|---|---|
| Generator: sections, slices, jump point | `tools/procgen/assets/isa_victory.py` |
| The model in the ship frame, thinned, its windows' panes | `tools/procgen/parts/isa_victory_source.py` |
| Damage sections, engines, collision | `tools/procgen/parts/isa_victory_hull.py` |
| The hangar: its hall, lamp and door | `tools/procgen/parts/isa_victory_bay.py` |
| Beams, the big gun's places, the folding turret and its 15 places | `tools/procgen/parts/isa_victory_guns.py` |
| Paint by part, windows, leading-edge light | `tools/procgen/parts/isa_victory_paint.py` |
| Colors, metals, the brushed sheen | `tools/procgen/styles/isa_victory.py` |
| The forward pod closed for the far mesh | `tools/procgen/parts/isa_victory_far.py` |
| Which faces show, which are windows, and their script | `tools/procgen/parts/isa_victory_data/faces.json`, `tools/refview/isa_victory_measure.py` |
| Source models (Git LFS; credit in `docs/third-party.md`) | `assets/source/isa_victory/` |

Frame: x starboard, y up from the box's middle, z aft from the forward pod's nose, meters. The hull's own line lies at y -250.

### Features

| Feature | Size and place | How it is checked |
|---|---|---|
| Whole ship | 1 577.1 x 1 474.5 x 2 990 | size within 2 %; outline in 3 views and 14 sections, 0.90 or more |
| Forward pod: four shells round a core, slits between | z 0 to 716, 161 wide, 191 high | sections at z 150, 350, 600; the beams' line through the slits |
| Neck, its rail, six ring bands | z 716 to 1 330 | sections at z 950, 1 250 |
| Ventral blade; dorsal housing over fixed barrels | z 873 to 2 054; z 1 326 to 1 889 | sections at z 1 250, 1 500, 1 750 |
| Lower hull with two stern prongs and ribbed troughs | z 1 697 to 2 990 | sections at z 1 950 to 2 800 |
| Upper body with the bridge disc and its ring of lights | z 1 867 to 2 956 | section on the middle line; close-up |
| Rib plates, 12 above and 12 below | z 2 047 to 2 555, every 45 m | close-up |
| Three wings, each with a pod, two fins and louvers | tips at y 634 and (±692, -642) | outline; section across a pod |
| Windows, 830 or so, the model's own places; a round pocket is a gun's bore, never a window | 7 x 4 m on the wings, 4 x 2.5 m elsewhere | close-up; count |
| Dim light in the wings' leading edges | the channel's floor, 5 m wide | close-up |
| Beams ahead: `beam_slit`, `beam_low` | (±51.4, -257.8, 231), (±17.5, -280.7, 255) | `crossing` against the drawn hull |
| Beams astern: `beam_stern_high`, `beam_stern_low` | (±34.5, -191.5), (±38.7, -206) at z 2 598 | each swings 10 degrees round its rest, the high pair's 4 down and the low pair's 2 up; clear 6 up and 14 down, 14 up and 10 down, 30 aside |
| Big gun: `big_gun`, and its arcs' seats `big_gun_pod_*` | barrel (0, -251, 72); noses (0, 672, 1 693), (±724, -613, 1 563) | sheet with the arcs to (0, -251, -150) |
| 15 folding turrets, 51 m, `isa_victory_turret` | ten blisters, five wing domes | stood on the drawn skin by ray; sheet, folded and raised |
| Hangar `bay_aft`, its opening | 68 x 106, an egg, at z 2 608 to 2 634, facing aft | close-up |
| Its door, nine slats (the source's bars, on plates) | z 2 617, 71 x 106 | sheet: shut, half open, open |
| Its hall | 74 x 109, 120 deep | no collision hull reaches into it; craft clear the open door |
| Engines: the panel in each pod's aft face | 126 x 37 at z 2 492 and 2 365 | dark in the maps; the game's light on and off |

Never fire: the housing's three barrels (they face the ship's own bow pod) and the three big tubes.

### Scores against the source

| Check | Result |
|---|---|
| Outline from the top, the side and the front (IoU) | 0.997, 0.997, 0.998 |
| Fourteen sections (IoU) | 0.985 on the middle line, 0.996 or more in the rest |
| Length, width, height | within 0.01 % |
| Skin the source shows and the build lacks, 48 directions at 2 m | 0.003 % |
| Flickering faces, faces seen from behind | none, none |

`one_hull` names the housing's canopy as loose: it passes through the housing's skin in the source, as here.

### The turret

Foot, short links, long links, pin and gun (`grid_turret_kit`'s rig). The foot turns; `short_link`, `long_link` and `pin` are hinges over
the whole deployment, so the gun rises 33 m and stays level; it tilts 10 degrees down to 70 up.
The first muzzle is the beam's, the other two the interceptors'.
A dome's turning axis leans 2.6 degrees from dead ahead, so that "ahead" has a meaning in the plane its gun turns in.

### Metal

The stills show satin metal, brushed round the pods and along the wings' span, bright silver to nearly black over one curved face, with
faint plate joints and a few rust smudges, and no hexagons and no shimmer of color. So the hull has no hexagon tile and no iridescence;
its sheen layer is `brush_*` alone (`docs/assets-capital/shared.md` "Sheen layer"). The paint is bluer than the hull looks, for the
game's sun is warm. The wings and their pods are rougher and less metal than the forward pod.

### The hangar's door

A `blind` (`BayDoors.blind_halves`): each slat parts in the middle and turns edge-on, then its halves swing in on their outer ends and lie
flat along the hall's walls, in 5 s. Open, 58 m of the 71 stay free, for the Kestrel's 52 with its wings out. The hall's lamp comes up as the door opens; shut, the hall is dark.
The source has a wall 45 m behind the slats, the ribs' inner faces and the lower hull's keel in the hall's room: cut out, exactly at its walls.

### Engine light

`square` on an engine's `throat` makes its light a rectangle, as in the stills.

`mouth_up` on an engine's hardpoint leans its light with the pod (`CapitalPlumes.seat_basis`); without it a mouth stands upright.

### In the game

`assets/ships/isa_victory.tres`, catalog id the same, capital class `dreadnought`. It stands behind the White Star in the ISA row of
`ship_showcase`, and free flight offers it. It dies and its interceptors fire with the other
capitals' sounds; its beams have none yet. How its weapons work:
[§22.33](../../architecture/capital-ships/big-gun-and-folding-turrets.md).

| | Victory |
|---|---|
| Hull points | 75 000; its beams do 1.56 times their listed damage (`damage_scale`), all but the big gun |
| Main beams (`isa_fusion_beam`, role `ac`) | 8: 4 ahead, crossing at the target's range, and 4 astern that swing 10 degrees. Each 250 a second for 5 s (1 950 a shot with the scale) every 24 s to 12 km, green; each four fire in turn, one every 6 s. A White Star's one beam does 823 a shot and 137 a second, a Sharlin's 232 and 29, one of these 1 950 and 81 |
| Turrets | 15, folded until a fight: a beam (`isa_turret_beam`, role `af`: 8 every 1.4 s to 3 km, yellow) and two interceptor barrels (`isa_interceptor`), which have the aim first |
| Big gun (`isa_main_gun`) | 100 000 to the whole hull it strikes, to 12 km, after a charge of 4 s; then 60 s without power. Its pilot holds the trigger 0.6 s to set it off, and cannot call it back. Only the 2 000 m battlecrab (140 000) and the Vorlon heavy cruiser (120 000) outlive it |
| Missiles, mines | none |
| Craft | 12 Starfuries in two wings of six and 2 Kestrels; any craft that fits whose side is not hostile may put down (`data/capitals/ship_docks.json`) |
| Jump | its own point, 3 500 m ahead of the bow; it stands taller than a jumpgate's mouth |
| Mass | 2.84e9 kg and its inertia: the build's estimate. It turns about its real middle, 209 m under the middle of its box (`CapitalSpec.mass_off_axis`), which its engines push through |
| Drive | gravitic (`gravitic_fraction` 0.5): 8 m/s2 ahead, 4 back, 1.7 sideways and up (`data/capitals/handling.json`) |
| Turn build-up: pitch, yaw, roll; top rate; a half turn | 39.7, 25.2, 49.4 deg/s2; 30.6 deg/s; about 7 s |

- **Its AI** keeps the bow on its target (`fights_bow_on`), for the four beams there.
- **Flown:** the trigger has two modes, the four beams ahead and the big gun; the rear beams and the turrets fire by themselves.
- **Fight B6 (against a Sharlin, 8 km apart):** the Victory wins 5 of 5 with 94 % of its hull or more, after 66 to 70 s. The Sharlin's
  stealth holds off the lock until 6 km; then the first shot of the big gun destroys it. The bar's 240 to 480 s cannot hold beside
  a gun that destroys a Sharlin with one shot, so the test asserts the wins and reports the time.
- **Tests:** `tests/integration/test_isa_victory.gd`; as built `tools/procgen/tests/test_isa_victory.py`, before that
  `test_isa_victory_layout.py`; its turn in `test_warship_turns.gd`; the fight in `test_victory_sharlin_duel.gd` (`GUT_BALANCE`).
