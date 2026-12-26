# `ea_mining_transport` (M10-T56)

`tools/procgen/assets/ea_mining_transport.py`, the liner's sister ship that opens over the rock it mines. It is drawn from its own fan
model (`assets/source/ea_mining_transport/`, CC BY-SA; `docs/third-party.md`) and shares the liner's code, never a part of the liner's model:
`parts/ea_mining_transport_source.py` reads the model and names its shells, `ea_mining_transport_hull.py` makes the bow, the engines and the
gears of them with their paint and collision, `ea_mining_transport.py` builds what is the game's own at the model's measures (the
sphere's two halves, the hold, the pins, the face with its shut mouth, the collars), and `ea_mining_transport_fidelity.py` holds the planes it is judged at. Its
style is `styles/ea_mining_transport.py`, its wear `parts/ea_mining_transport_wear.py`. Unarmed.

| | |
|---|---|
| Source model | `EA_Mining_Transport_600m.stl`, mapping `-x +z +y` |
| Length | **632 m** closed, **716 m** open; 347 m across |
| Pieces | `hull` (the aft half with the engines) and `bow` (all ahead of the parting), a 4 096 px atlas each; `pins` 512 px; five gears, the ring 1 024 px, the others 512 px |
| Triangles | 97 075 (hull 42 507, bow 37 688, pins 1 440, gears 15 440; capital budget 100 000) |
| Far meshes | about 5 000 in all, from 5.0 km |
| Texture sets | 116.8 MB high, 31.2 MB low (capital budget 122.7 and 42.7) |

## How it opens

- The `bow` slides 83.9 m forward in 40 s and the `pins`, the 20 rods the halves run on, 37.6 m, so they stand as deep in either rim
  (`PieceSpec.open_m`, `move_s`: modeled closed). The parting is at 332 m, 0.3 m wide while shut.
- The gears (`gear_sun`, `gear_ring`, `gear_1` to `gear_3`) turn only while the ship stands open (`runs_open`): a planet 0.10 rad/s, the sun
  the other way at 0.20, the ring 0.04, so teeth that meet run at one speed. A planet and the small gears inside it are one piece.
- The hold is on the interior layer (`CapitalSpec.indoors`): the sun does not light it through the shell. Three work lamps (role `hold`) light
  it, the gears and the rock while it stands open; 24 fixtures on each rim are their picture.
- A rock 180 m across lies clear of the gears and the face; the pins stand 40 m apart or more, except in pairs.
  `poses.holds` in `capitals.json` gives missions that room (a ball of 90 m radius) and the widest rock that comes in between the pins, 75 m;
  a mission's rocks are at most 60 m.
- In play: `CapitalPoses.order_open`, its pilot's fire button or HOLD in the comms menu, console `capital parts open` ([posed parts](../../architecture/capital-ships/posed-parts.md)).

## Bow to stern

The saucer with its lit front windows, ports and mast; the neck and the machinery on the spine; the collar's teeth round the face, whose hexagonal
mouth has a shut, slatted door; four docking collars on the lower teeth, facing forward (`docking_ports`, as the liner's); the sphere, a dark
sunken band in each half under twelve clamps, the forward one with the liner's window groups; the engine frame and six nacelles, the outer
four the engines, their bores open, and the middle pair dark. No bay.

**Left out of the model:** the second command section that lies loose in its hold, the insides of its hollow printed walls, two pins that stand double.
**Changed:** the gears stand on the axis (the model's 2 m off it); the pins stand 8 m farther in, since the model's come out through its own skin.

## Sections, lights, collision

`bridge`, `spine`, `face`, `sphere_fore` (on the bow), `sphere_aft`, `reactor` (blast), `engine_r`, `engine_l`, `pins` and one a gear. Running lights as
the liner's. Collision: up to 96 shapes a section, the hold hollow and the bores open; all the skin within 4.5 m of a shape (the bow's machinery is finer
than its shapes), the shell within 3.5 m.

## Fidelity

`test_ea_mining_transport.py` holds these against the model, closed and slid apart:

| State | Top | Side | Front | Length, width, height |
|---|---|---|---|---|
| closed | 0.991 | 0.991 | 0.994 | 1.000 |
| open | 0.942 | 0.933 | 0.994 | 1.000 |

Sections: saucer, spine, collar, engine frame and engines 0.999 to 1.000; the sphere 0.975 to 0.999; the gears 0.992 to 0.995; the open ship cut
lengthwise 0.952. The hold's wall lies within 2.2 m of the model's stepped one.

## Paint

No picture of the ship exists. The liner's grays (`hull_panel` for the bow, the collar and the engines, `hull_dark` for decks, bands and the frame), a dusty gray-white
sphere (`hull`), an orange ring round the face with no bars aft of it (`stripe`), and warning stripes, 96 cells of 8 m in yellow and black, along
both edges of the parting. The hold and the gears are plain worn steel, light enough to read under the work lamps.

## Wear

`parts/ea_mining_transport_wear.py`, coats over the paint by module (`CapitalSpec.markings`), each with a reason and a place. `WEAR` in the generator
picks the strength: `HEAVY` (built, Q450) or `MEDIUM`.

- **Rubbed by rock:** bare steel in ragged bites along the doors' lips with dark primer round it, scratches near the doors, a scraped hold, gears bright where they mesh.
- **Used:** stripes and ring partly worn through to the hull's own coat, a pitted leading edge on the saucer, small chips on the machinery, rods with dull smears.
- **Dirt:** rock dust on what faces up or aft and in fans from the doors, dark streaks aft of the parting and the sunken bands, soot at the engines' mouths; the bores stay black.
- **Mended:** twelve places a half (seven when medium) with one or two replaced plates in fresh gray, primer or plain steel.
- **Finish:** chalky paint (roughness 0.9, no clear coat, `glint` 0.3); only the steel is metal (0.4) and smoother (by 0.38). A near tile of fine chips
  (`PatchTile`, 16 m, 1 024 px); every paint is lifted by what it darkens.
- No noise is finer than about a texel (0.28 m) and edges fade over 0.5 m: finer comes out as steps. Test: `MiningTransportWearTests`.

## In the game

`assets/ships/ea_mining_transport.tres`, catalogue `ea_mining_transport` (class `cruiser`, civilian, `random_pool` false): 9 000 hull points, no jump
engine, turns at up to 20 deg/s, 5 m/s2 ahead (`data/capitals/handling.json`). Named from the Earth civilian list without a prefix.
