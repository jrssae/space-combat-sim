# EA construction tender (ea_construction_tender)

Generator: tools/procgen/assets/ea_work_ships.py, with ship-specific parts and the shared civilian build_craft pipeline. Both work ships are unarmed (Q49, Q53). Its fire
button is a welder that repairs ships ([§15.18](../../architecture/combat/tender-welder.md)); the tool is the tip of the upper grab arm, (0, 0.79, -5.0) in the body frame.

## Design and build

The claws, shoulder blocks and landing gear are authored as LONE; the body origin is on the reference box centre plane (x = 0).
Class: small craft; one 2 048 px atlas. The low texture set is written one mip level down.
Fidelity passes the 90% rule. The three-blade claws were positioned by matching hub, axis and roll; the front view omits pipe runs and brackets inside the boom.
Engine glow: only the pods' aft bells are lit; the forward bells brake.
In game: 10 t, 50 hull points, and 70% of the Starfury Aurora in everything that moves it (Q725): two 105 kN pods, 21 m/s² ahead and to brake, 10.5 m/s² to the side, 42/42/63 deg/s, turned up in 1.10/1.10/2.20 rad/s², its assist and its top speed (3 500 m/s) too. `tests/integration/test_tender_rescue.gd` holds it to that. Callsign TENDER.

## Measurements

| Measure | Value |
| --- | --- |
| Size (L x W x H) | 8.00 x 11.15 x 3.84 m (T69, Q65; authored 50.00 x 69.70 x 24.01, its part numbers below are the authored ones, times 0.16 as built) |
| Triangles (budget) | 11 756 (30 000) |
| Texel, atlas fill | 1.0 cm (a fighter's), 0.66 |
| Texture memory, high / low set (budget) | 13.3 / 3.3 MB (16.0 / 6.0) |
| Video memory on the GPU, high / low set (RX 6950 XT, read off the sheet runs) | about 14 / 4 MB |
| Chunks | `body`, `stern`, `boom_l`, `boom_r`, `claws_l`, `claws_r` |
| Collision primitives | 92 |
| Sample spacing | 0.064 m (authored 0.4 m) |

## Parts

| Craft | Authored parts (x starboard, y up, z aft from bow) |
| --- | --- |
| ea_construction_tender | The **body**: a hexagonal prism (x ±5.7, y -5.9 to 7.1, z 14.8 to 36.5) with a glazed pyramid nose (tip at z 9.6) framed by thin bars (radius 0.09) from a hexagonal ring at z 11 back to the body, leaving one open front pane ahead of the ring for a Starfury-like forward view (M10-T97), a box and four tubes along its corners, housings at the bow corners with canted drums, shoulder blocks (z 26.9 to 32; the two sides differ in height, as the reference). Two **grab arms** on the centre line (y 7.1 and -5.6, z 0 to 15). The **stern** block (z 36.5 to 46.3) with a fan panel, two domes and two pointed tanks. A **boom** each side (x 4 to 27.2, z 38.5 to 43.3): four chords falling 0.035 a metre outboard, six leaning uprights fore and aft, cross bars, a zigzag of diagonals over and under, two tanks inside. A **pod** at each tip (x ±29.92, y 4.646, z 32.2 to 50): a drum between two collars, a bell at each end, three small thrusters. Four **claws**, each three sickle blades 16.6 m long at 120° round its own axis on an arm from a ball joint; the starboard pair points 24° outboard, the port pair 30°. The **landing gear**: a mount, four legs and feet, 0.95 m to port of the centre line. |

## Appearance

- **Construction tender: option A**, the still's work pods: yellow ochre all over (#C29A2C, panels #A5852A), grey
  machinery (#45464A), pale tanks, **yellow claws and grabs striped black**, four black bands round each pod, the after
  bells cold blue-white (#BFD8FF). Not chosen: B, fleet grey with yellow tools; C, worn orange with dark claws.

## Hardpoints

The civilian shuttle hardpoint contract has no turrets and uses docking_ports.

| Hardpoint | Location and notes |
| --- | --- |
| Thrust line and centre of mass | y 4.646 (the pods' axes), x 0 |
| `pods[]` main | `l`, `r`: the pods' after bells, (±29.92, 4.646, 48.6), radius 1.4 |
| `pods[]` retro | the pods' forward bells, (±29.92, 4.646, 33.5) |
| `rcs[]` | three thrusters round each pod, two on each bow housing (10) |
| `cockpit_camera`, `nav_lights.cabin` | behind the nose's glass, (0, 0.7, 13.6) |
| `nav_lights` port and starboard, top | the pods' outboard thrusters; the stern's domes |
| `docking_ports[]` | none |
| Collision | boxes and slabs for the hexagon's sides, a capsule per arm, leg and pod, three boxes along each blade's sickle (36 in all) |

## Collision check

Every visible surface sample lies inside a primitive grown by one sample spacing, and no primitive reaches more than 0.5 m past the hull's box (test_ea_work_ships.py).

## Compare command

.venv/bin/python3 -I tools/refview/compare.py references/EA_construction_tender.stl ea_construction_tender --length 8 --right=-x --up=+z --aft=+y

## Shared-guide records

### Fidelity scores from the shared guide

| Ship | Part | Top IoU | Side IoU | Front IoU | Length | Width | Height | Date |
|---|---|---|---|---|---|---|---|---|
| `ea_construction_tender` | whole craft at 8 m (no shift; M10-T55, re-run at T69's size) | 0.934 | 0.959 | 0.926 | 1.000 | 1.000 | 1.000 | 2026-11-23 |

## The cabin

`cockpit_interior.obj`, drawn by `tools/procgen/parts/ea_tender_cockpit.py` with the small Earth civilians' kit (`parts/ea_cockpit_kit.py`),
after the Starfury's cockpit. The hull is unchanged.
- **The view** is the glazed nose on every side: one open pane ahead, six round it. The beams run along the edges of the nose's own hexagons
  (`rings`), a little nearer the eye, so each covers the bar seen from outside. The game leaves the glass and the outer bars out of the
  cockpit view.
- **Inside:** rust beams with a gray strip, a cable and clamps, and a bolted plate over each joint; an octagonal radar between two screens
  with key columns beside it, a hazard band under them, a readout and switches outboard; low sills with the arms' levers and two sticks;
  a bulkhead behind the seat with a hatch and two lockers.
- The arms and their claws stand in sight beside and below the nose, as they do outside.
- `tools/procgen/tests/test_ea_cockpits.py` holds the cabin against the hull, the beams against its bars too.
