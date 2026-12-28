# The transfer station at Io

`assets/generated/io_transfer_station`. Class `capital` (for its two atlases; it is 400 m across). Generator `tools/procgen/assets/io_transfer_station.py`, its
parts `parts/io_station_*.py`, its paint `styles/io_transfer_station.py`.

## Reference

- JH1984's model of the Io transfer point, CC BY-NC (https://www.thingiverse.com/thing:6750609/), in `assets/source/io_transfer_station/` (Git LFS). It gives
  the shape: `tools/refview/io_transfer_station_measure.py` writes the sections, places and angles to `parts/io_transfer_station_data/outline.json`; every
  face is drawn new.
- The show's stills lead where they differ from the model: a middle a tenth smaller, thin round spokes with small knobs, 40 openings along the ring's
  inner edge, all the colors.
- 400 m over the ring's rim, 422 over the thrusters. Origin at the ring's middle; x starboard, y up, the mouth ahead (-z).

## Parts

| Part | Where, m | How built |
|---|---|---|
| Ring | radius 160 to 200, 20.5 to either side | `io_station_ring.py`: the model's front face, mirrored for the back; 40 cells of openings, 20 towers a side |
| Spokes, collar | radius 40.5 to 160 | the collar runs in a slot 10.8 m wide between the hoops |
| Thrusters, 6 | radius 196 to 211, z -58 to 43 | at the model's angles; a white work light in each head |
| Hoops, wall, houses | radius 44 to 70, z -25 to 23 | `io_station_hub.py`; the top house is the control room |
| Tube, lock, way in, hall | mouth at z -74, door -58, hall -12 to 45 | `io_station_bay.py` |
| Door | two leaves, 5 s | `io_station_door.py`: a model of its own beside the hull's, `doors` in `hardpoints.json` |
| Back | dome to z 62, reactor 60 to 88, mast to 104 | `io_station_back.py`: no still and no model shows it; tanks, pipes, rails and frames in the open |

- **The turning piece** is `ring` (sections `ring_1` to `ring_4`), once round in 66 s. `io_station_ring.swept` is the room it needs; nothing still may stand in it.
- **Lights on a turning piece.** A tip light whose section is on a rotor hangs on that rotor and turns with it (`CapitalRotor.tip_lights`).
- **The hall's faces** lie on the layer the sun does not light: the framework's box over the way in, and `io_station_bay.indoors` for the wide hall.
- **Collision** is the parts' own shapes, never merged: a merge would shut the tube or bridge the hoops.
- **No render sections**: it is 178 m long.
- **The far mesh** takes over at 18 lengths (3.2 km), counted for its width.

## The docking bay

The hall takes a crew shuttle and a survey shuttle (47.5 m) side by side, on two level platforms along the bay's axis with the quay between them.
`bay_dock` carries what docking reads: each craft's place (`berth_across_m` 20 m to either side, `berth_run_m` back from the door, `berth_height_m`
over the mouth's middle), the opening's outline, and `visitors`. Docking is switched off by one word of data, `takes_craft: false` in
`carrier_launch.hulls` of `data/capitals/capitals.json`.

**The mission that builds docking here needs a sideways move.** The door is 30 m wide and the two craft (18.8 and 20 m) do not fit through side by
side, so a straight lane out of a berth clips the door. A craft comes in along the middle with its underside 2.4 m over the platforms' level
(`io_station_bay.CARRY_M`), moves sideways over its platform, and comes down; it leaves the same way. `test_io_transfer_station.py` flies this way.
Without the move, removing `takes_craft` alone gives craft that pass through the door's frame.

## In the game

`assets/ships/io_transfer_station.tres`, catalog role `station`, unarmed, civilian, moored (`docs/architecture/capital-ships/moored-stations.md`). It is not in the ship
line-up yet. `capital spawn io_transfer_station` puts one into any flight; `capital doors open` and `close` work its door.

**Tests:** `tests/integration/test_io_transfer_station.gd`, `tools/procgen/tests/test_io_transfer_station.py`.
