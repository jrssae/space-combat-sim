# Survey shuttle (`ea_survey_shuttle`, M10-T295)

After the show's Skydancer. The hull and the box under it are the faces of a licensed fan model (`assets/source/ea_skydancer/`, Git LFS;
[third-party](../../third-party.md)): read and thinned by `tools/procgen/parts/ea_survey_shuttle_source.py` from the table
`tools/refview/ea_survey_shuttle_measure.py` writes. Everything else is built from that model's measured places in
`tools/procgen/parts/ea_survey_shuttle.py`; cockpit in `ea_survey_cockpit.py` beside it, look in `tools/procgen/styles/ea_survey_shuttle.py`,
builder in `tools/procgen/assets/ea_survey_shuttle.py` through [the EA shuttles pipeline](../ea-shuttles-pipeline.md).

| Measure | Value |
|---|---|
| Size (L x W x H) | 47.5 x 27.3 x 22.5 m, 17.2 m high with poles and wires in; the hull inside is the crew shuttle's 38 m |
| Triangles (30,000 budget) | 24,243 (hull and box from the model 13,769; 1,079 are backs of faces that stand open) |
| Texture memory, high / low | 13.3 / 3.3 MB |
| Chunks | `bow`, `middle`, `stern`, `drum_l`, `drum_r`, `rack`, `poles`, `pole_tips`, `wires`, `wire_tips` |

**Where the show and the model differ, the show is followed:** the drums 0.86 as long and 0.89 as thick with flatter caps, bigger end stars, solid
spools as their mounts, 0.91 as far apart, and front dishes that face down. The model leaves out the four poles and seven wires with lamps, the
lamps at the rails' ends, and the green canister: built from the stills. The red on the nose is a light bar over the front window, on gray paint.

**Look.** Gray hull (#C8CBD6, #9CA2AD, #999B9F), orange drums (#DC6818) with gray middles, sunk rings, pale caps and slanted yellow-green
and black end stripes, tan mounts, mauve-gray rails, yellow lines on the nose. Seven amber lamps and the two red ones at the rails' ends go
out with the running lights; the light strips in the rails and the bar do not.

**Gear.** Poles and wires are chunks in two lengths that slide straight up (`data/ships/wing_folds.json`, `slide` in m, 5 s): the poles into the domed
mounts between the rails, the wires into the instrument block and the box.

**Braking jets.** A small nozzle on each side of the nose's middle block (`BRAKE`), on a narrow neck that passes the round lamp's ring.

**Docking.** Bays only, poles and wires in (`station_bay`); no docking port: the rails reach behind the stern hatch.

**Cockpit.** The window is the crew shuttle's to a few centimeters, so the cabin is that shuttle's, a wall of survey instruments where that one
opens on the hold.

**Flight.** 400 t on the crew shuttle's two engines: 7.5 m/s², 20 degrees a second; hull 400.

**Game.** Catalogue civilian of `earth_alliance`, `random_pool: false`, unarmed, named from the `earth_civilian` pool. The name Skydancer is
in no list: a mission gives it to its own ship.
