# `isa_victory` (M10-T34)

The Interstellar Alliance's Victory-class destroyer at **2 990 m**, drawn from its source model's own shape
(`docs/research/stl-as-the-model.md`). The forward pod is its bow, the one wing its top. A dreadnought by its budget class.

| What | Where |
|---|---|
| Generator: sections, slices, jump point | `tools/procgen/assets/isa_victory.py` |
| The model in the ship frame, thinned, its windows' panes | `tools/procgen/parts/isa_victory_source.py` |
| Damage sections, engines, collision | `tools/procgen/parts/isa_victory_hull.py` |
| The hangar: its places, lanes, door and lamps | `tools/procgen/parts/isa_victory_bay.py` |
| What it is lined with; the lining as a model, its light painted on; the door's leaves | `tools/procgen/parts/isa_victory_hall.py`, `isa_victory_fittings.py`, `isa_victory_door.py` |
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
| Hangar `bay_fore`: its deck | 27 m between its rows of lamps, at y -310, z 1 117 to 1 395, under the neck, open ahead | every lane free of the drawn hull, the lining, the parked craft and the collision |
| Its door, two leaves in the source's hole | 57 x 34 at z 1 394; 27 m wide at the floor | sheet: shut, half open, open; open, the leaves cover none of the way through |
| Its hall | 61 x 36, 186 deep | sheet; beside the stills |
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
Some of its model's shells are inside out and its sleeves stand open: `parts/isa_victory_guns.py` turns the first and draws the second from both sides.
The first muzzle is the beam's, the other two the interceptors'.
A dome's turning axis leans 2.6 degrees from dead ahead, so that "ahead" has a meaning in the plane its gun turns in.

### Metal

The stills show satin metal, brushed round the pods and along the wings' span, bright silver to nearly black over one curved face, with
faint plate joints and a few rust smudges, and no hexagons and no shimmer of color. So the hull has no hexagon tile and no iridescence;
its sheen layer is `brush_*` alone (`docs/assets-capital/shared.md` "Sheen layer"). The paint is bluer than the hull looks, for the
game's sun is warm. The wings and their pods are rougher and less metal than the forward pod.

### The hangar

The source model has a bay under the neck, and it is used at its own size: a flat deck under the boom's ten tubes, a wall with a shaped
hole between the blade and the neck, two leaves in it that meet in a seam, and a hall behind. `isa_victory_bay.py` holds how it works,
`isa_victory_hall.py` what it is lined with, `isa_victory_fittings.py` writes the lining. The nine slats astern are a vent, shut, as in the source.

- **Outer section** (`porch`, z 1 318 to 1 392, open ahead): a lane of ribbed plates between two rows of lamps, slanted frames with a rail and red
  lamps, olive walls. The source has only the tubes over it; the roof under them, with its ribs and its line of lamps, is ours.
- **Inner section** (`hall`, z 1 395 to 1 581): eight-sided frames with strips of light, wall bays with ladders of lamps and dark openings, a pale
  floor, a back wall in three panels. The source's bare walls and floor there are left out.
- **The lane** runs on over the deck to z 1 120, in the sun.
- **Paint and light** are one table (`HANGAR`, `HANGAR_LIGHTS`, `GLOW`, `FILL` in the style). The look follows three stills of the show; nothing
  of them is copied. The lining is a second model (`isa_victory_hangar`, one 2 048 atlas, 0.22 m a texel, about 3 000 triangles), drawn within
  6 km (`HangarFittings`). Its lamps, some 300 of them, glow; the light they throw is painted on (`light_at`), but for two real lamps that light craft: the
  hall's and the porch's.
- **The door:** the upper leaf goes up into the neck and the lower one down into the blade, in 3.5 s. The model's hole is what the show's open door
  looks like: narrow at the top and the floor, wide at the height of the rails. The leaves are the hull's own faces while it is shut and
  a model of their own (`isa_victory_door`) once they move.
- **Twelve Starfuries** wait in sight in the outer section: three rows, each with one on the deck and one hanging from the roof on both sides of the lane
  (`berth_stands`). One that launches comes over into the lane; one that comes home goes back beside it. They need no door.
- **The Kestrels and a visitor** use the hall, one at a time, through the whole door. A folded Kestrel is 23.3 m wide and 19.5 m high; the way between
  the parked fighters and under the roof is 27.4 by 24.7 m, 29.4 m wide halfway up. The widest fighter that gets in is the Sentri
  (25.3 m); the Centauri shuttle (35.7 m) and the raiders' fighter (34.7 m) are turned away.
- **The way out:** level along the deck to z 1 080, then 12.5 degrees down over the chin (a round of 600 m), under the forward pod. It
  passes more than 100 m under the forward beams and the big gun, and nobody goes in or out while the big gun charges, fires, or leaves
  the ship without power (`HangarBays.held_back`).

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
- **Tests:** `tests/integration/test_isa_victory.gd`, the hangar `test_victory_hangar.gd`; as built `tools/procgen/tests/test_isa_victory.py`, before that
  `test_isa_victory_layout.py`; its turn in `test_warship_turns.gd`; the fight in `test_victory_sharlin_duel.gd` (`GUT_BALANCE`).
