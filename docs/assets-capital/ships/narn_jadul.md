# The Narn Jadul station

`assets/generated/narn_jadul`, with its guns' turret `narn_jadul_turret`. Class `capital`. Generator `tools/procgen/assets/narn_jadul.py`, its parts
`parts/narn_jadul_*.py` and `parts/narn_station_solids.py`, its paint `styles/narn_jadul.py` on the Narn stations' shared `styles/narn_station.py`.

## Reference

- Badhaircut55's Narn Jadul station, CC BY (https://www.thingiverse.com/thing:4333199), in `assets/source/narn_jadul/` (Git LFS). It was made for a
  miniatures game: plain boxes under plain decks. The outline is the model's (`tools/refview/narn_jadul_measure.py` writes
  `parts/narn_jadul_data/outline.json`); every solid is drawn new.
- The show's stills lead where they differ: the pale saucer under the dome, dark and even slabs, few windows.
- 3 100 m from arm tip to arm tip. Origin on the upright axis at the decks' lower edge; x right, y up, one arm ahead (-z), two at 120 degrees.

## Parts

| Part | Where, m | How built |
|---|---|---|
| Dome, cap, masts, horns | to y 264; the tallest mast 353 | `narn_jadul_middle.py`: ribs over dark glass, 15 horns |
| Collar, saucer | radius 327 at y -36 to 126; radius 292 at y -112 to -168 | turned profiles, the saucer's lit blocks |
| Core, corner towers, rods | down to y -1 505 | closed solids |
| Arm: deck with two ribbed pits | out to 1 671, half width 196 | `narn_jadul_arm.py`; one arm, turned twice |
| Arm: city | under the deck, to the model's depth | three nested stepped masses with upright plates in the G'Quan's manner |
| Gun pods | 1 478 to 1 636 along each arm, 233 to either side | `narn_jadul_guns.py` |

- **Closed solids.** Every body is a closed convex or stepped solid. A face wholly inside another body is not drawn (`shut_in`), which saves a third
  of the triangles; `CapitalSpec.shells` hands the whole bodies to the cut walls, so no cut shows an open side.
- **Collision** is the parts' own hulls, 85 at most a section, never merged: a merge would bridge the open air between two slabs.
- **Render sections** are cut at z -893, -331.5 and 331.5.
- **Cover** is measured on one skin sample every 12 m (`cover_spacing`): the hull has about 50 square km of it.

## Lights

- A slow red beacon on the tallest mast; red and white navigation lights round each arm's end, on the towers' feet, round the core's foot and on the
  four longest rods (`narn_jadul_marks.py`). All come from the shared station style.
- Windows are few and in short rows; the lit band under each deck has two rows of lamps.

## In the game

`assets/ships/narn_jadul.tres`, catalog role `station` (no fleet, encounter or list of ships to fly has one). It is not in
the ship line-up yet; `capital spawn narn_jadul` puts one into any flight. How it is moored, when it fires and how its berths work:
`docs/architecture/capital-ships/moored-stations.md`.

| | Jadul |
|---|---|
| Hull points | 160 000; its guns hit at 3.0 times the weapons' own damage |
| Heavy laser, 12 | two a pod, on its upper and lower outer slope; each sees half the sky; 8 000 m |
| Twin particle cannon, 12 | a turret on each pod's roof and one under its floor, all round, -8 to 85 degrees; 4 000 m |
| Berths | one at each arm's end: 1 264 m long, 800 wide, 240 high, for a G'Quan bow on; no shot crosses one while a ship is docked or docking there |

- **Cover:** any place round the station has at least three mounts on it, two of them lasers, past the station's own hull (`test_narn_jadul.py`). Only a
  berth with a ship in it hides some: a thin layer against its sides, and a pocket behind its far end, up to 900 m long, on the arm's own line.
- **Balance:** fight `S1` (`tests/balance/fights.json`): alone against six Vorchans coming from another bearing and height each seed.
  It must win four of five with 20 to 80 % of its hull left in most. An attack level with the decks is the hardest: only two to four lasers bear, against
  four to six from above or below.
- **Tests:** `tests/integration/test_narn_jadul.gd`, `tools/procgen/tests/test_narn_jadul.py`.
