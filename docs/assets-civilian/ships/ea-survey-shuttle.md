# Survey shuttle (`ea_survey_shuttle`, M10-T295)

An original design of this project with no reference model: parts in `tools/procgen/parts/ea_survey_shuttle.py`, cockpit in
`tools/procgen/parts/ea_survey_cockpit.py`, look in `tools/procgen/styles/ea_survey_shuttle.py`, builder in
`tools/procgen/assets/ea_survey_shuttle.py` through [the EA shuttles pipeline](../ea-shuttles-pipeline.md).

| Measure | Value |
|---|---|
| Size (L x W x H) | 47.5 x 45.6 x 18.3 m, the gear out; about 20 m wide with it folded |
| Triangles (30,000 budget) | 4,756 |
| Texture memory, high / low | 13.3 / 3.3 MB |
| Chunks | `bow`, `middle`, `stern`, `boom_l`, `boom_r`, `mast` |

**Shape.** A low six-sided hull with a glazed brow, a sensor keel under its fore body, and an engine nacelle on a stub either side of the
stern. A boom on each flank ends in a flat antenna panel; a ladder mast stands on the roof.

**Look.** Warm white (#D6D0C0) over a sand-gray keel (#A79F8D), slate machinery (#3A4450), ochre bands (#C9862B), pale green-white throats.

**Gear.** The booms and the mast are chunks that fold about their joints (`data/ships/wing_folds.json`, `parts`, 5 s): the booms swing aft
along the hull, the mast lies down aft on the roof. Folded they clear the nacelles and the roof's duct (`test_ea_survey_shuttle.py`).

**Docking.** Bays only, the gear folded (`station_bay`); no docking port, so it mates with no collar. At 47.5 m it is too long for the
Asimov's berth.

**Game.** Catalogue civilian of `earth_alliance`, `random_pool: false`, unarmed, named from the `earth_civilian` pool. The name Skydancer is
in no list: a mission gives it to its own ship.
