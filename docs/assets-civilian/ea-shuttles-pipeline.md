# Earth Alliance shuttles: shared pipeline

The EA crew shuttle (`ea_shuttle`) and Kestrel (`ea_atmo_shuttle`) use `tools/procgen/assets/ea_shuttles.py`,
`tools/procgen/styles/ea_shuttle.py`, and the shared civilian builder in `tools/procgen/core/civilian.py`. Their hull-specific
parts live in `tools/procgen/parts/ea_shuttle.py` and `tools/procgen/parts/ea_atmo_shuttle.py`.

Both use the small-craft class budget: a 2,048 px atlas with the low texture set one mip level down. Neither carries a turret.
`hardpoints.json` adds `docking_ports[]` to the civilian contract. The crew shuttle has a stern-hatch port; the Kestrel has none.

## Length scaling (M10-T69, Q65)

`Craft.scale` scales assembled pieces, seams, plating, paint, buried volumes, collision and hardpoints together. This preserves
the authored proportions and fidelity measurements while changing length. The individual ship pages give authored and built
measurements, first-build history and current rebuilt hardpoints.

At Q65 lengths, the crew shuttle is 38 m, the Kestrel is 29 m and the construction tender is 8 m. Their T57/T51 authored
lengths were 18.64 m, 25.59 m and 50 m respectively; `Craft.scale` used factors 2.039, 1.133 and 0.16. The T69 game-stat
conversion scaled mass, thrust and fuel by length squared, inertia by the fourth power, torque by the cube, turn rates by the
inverse square root and hull points by length. The accelerations stay constant. Those original numbers are starting points to
tune when a mission flies each craft.

## Shared checks

Both shuttles are catalogue civilians of `earth_alliance` with `random_pool: false`: `ShipCatalog.is_civilian` holds, while
random traffic, encounters and `random_civilian` do not draw them. A mission places them by type, preserving seeded picks in older
scenarios. Callsigns are `SHUTTLE` and `KESTREL`; Kestrel is the atmospheric shuttle's TBP class name (Q50).

The shared fidelity method and hardpoint schema are in [civilian shared guidance](shared.md). Runtime traffic, docking,
combat and integration notes are in [the small-craft pipeline](small-craft-pipeline.md).
