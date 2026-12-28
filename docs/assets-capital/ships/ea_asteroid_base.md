# `ea_asteroid_base` and `ea_asteroid_colony` (M10-T292)

Earth's asteroid base, one rock in two forms: a military base with five fighter bays, and a mining colony whose fighter bays were never dug. Both are
[moored stations](../../architecture/capital-ships/moored-stations.md) of the capital framework. Neither is from the show.

| | `ea_asteroid_base` | `ea_asteroid_colony` |
|---|---|---|
| Size | 185 m wide, 168 m high, 157 m long | the same rock, 136 m long (no tower ahead) |
| Fighter bays | five, open at both ends | shut by the rock itself |
| Shuttle bay | aft, open | the same |
| Paint | Babylon 5's grays, plates and windows, light wear, dark red in thin accents | the mining transport's gray-white and orange, warning stripes, heavy wear |
| Guns | six small turrets of the Omega's make | four light turrets, the freighters' own |
| Pieces | `hull` (buildings and bays, 2 048 px), `rock` (2 048 px) | the same and `plugs` (512 px) |

Generators `tools/procgen/assets/ea_asteroid_base.py` and `ea_asteroid_colony.py`; both put together in `parts/ea_asteroid_base.py`, painted by
`styles/ea_asteroid_base.py` (one style, two forms). Build the base first: the colony uses its rock maps.

## Source

JH1984's print model (thing:6528463, CC BY-SA; [third-party.md](../../third-party.md)). `tools/refview/ea_asteroid_base_prepare.py` made the two small
files in `assets/source/ea_asteroid_base/` from the download: `rock.stl`, one closed skin with the bay mouths filled, and `buildings.stl`, the
towers and dishes. `parts/ea_asteroid_base_source.py` reads them, thins the rock to 27 000 triangles and cuts the bays into it.
`parts/ea_asteroid_base_works.py` builds what the model has only as rough shapes, at its measures: the bays' walls, ribs, lips and lamps, the shuttle
bay's doors, hinges, lock and control room. Where a building or a bay's lip is seen from behind it is drawn from both sides (`PieceSpec.backs`).

**Changed:** the guns stand up to 9 m from the model's places, so that they turn clear of each other and of the tower's edge, and both forms have
two more under the keel, where the model has none. The hinge of the shuttle bay's upper door
stands 3 m into the floor of the middle bay's aft end, as on the model.

## The bays

`bay_1` to `bay_5` are hexagons 31.6 m wide and 12.6 m high through the whole rock, along z. A Starfury (15.4 by 7.5 m) flies in at either end and out at
the other; no collision shape stands in the way. They are listed as `bays` with `through`. Nothing launches from them yet.

## Collision

The rock is 104 convex hulls (84 with the bays shut), fitted once and kept in `parts/ea_asteroid_base_data/collision.json`, since the search takes a
minute: `python -m tools.procgen.parts.ea_asteroid_base_shapes` makes them again after a change to the source or the bays. All the skin lies within
1.5 m of a shape. Cover is measured on one skin sample every 3 m (`cover_spacing`).

## Sections

`command` (the bridge, top tower), `tower_aft`, `shuttle_bay`, `rock_keel`, `rock_middle`, `rock_crown`; the base also `tower_fore` and `fighter_bays`, the
colony `face`. There is no reactor: a rock this size does not blow up. Without its command tower, or below a tenth of its hull, the station goes dark.

## Maps and memory

- The rock's shape at 1 m and finer is in its normal map, taken from the unthinned skin (`CapitalSpec.fine_meshes`); under it lies a stone tile
  of its own (`piece_tiles`, 18 m, 1 024 px).
- The colony names the base's rock and stone files (`core/shared_maps.py`), so the card holds them once. The plugs are drawn from the same skin and coat as
  the rock round them, so no patch shows.
- What a second form adds is its buildings' set: 8 MB high, 2 MB low, loaded when that form is first used.
- The halls have a faint glow of their own, since the rig lights few lamps at a time; one lamp a bay.

## Guns

`parts/ea_asteroid_base_guns.py`: the seats, and each form's turret as a model of its own that turns (`ea_asteroid_base_turret`,
`ea_asteroid_colony_turret`).

- **Base:** the Omega's turret at 0.27 of its size, `ea_pulse_medium`; two on the command tower's roof, two on the fore tower's face, two under the keel.
- **Colony:** the Saturn's and Skylark's light turret at one and a half times its size, `civil_turret_light`; two on the roof, two under the keel.
- Each turns all the way round and tilts from 5 degrees under its deck to 80 over it. The roof and keel pairs see all round between them; no shot goes
  through the station's own rock. The keel's plinths are tall, since the rock under them is uneven.

Their numbers are in `data/capitals/loadouts.json`, which also makes both `moored`: they never fire first.
