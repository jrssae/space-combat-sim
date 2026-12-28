# `centauri_station` (M10-T291)

A civilian station, **530 m across and 861 m over its masts** (Q542), unarmed. A cruiser by its budget class. It has no engines and stays
where it is put: its loadout says `moored`, as the other stations' do (architecture §22.35).

| What | Where |
|---|---|
| Generator | `tools/procgen/assets/centauri_station.py` |
| The model turned, scaled (`ACROSS_M`), closed and sorted into parts | `tools/procgen/parts/centauri_station_source.py` |
| Sections, collision, windows, rails and small machinery | `tools/procgen/parts/centauri_station_hull.py` |
| Paint | `tools/procgen/styles/centauri_station.py` |
| Source model (Git LFS; credit in `docs/third-party.md`) | `assets/source/centauri_station/Centauri_Station.stl` |
| Tests | `tools/procgen/tests/test_centauri_station.py`, `tests/integration/test_centauri_station.gd` |

- **The import** closes 2,648 open edges, moves the file's middle to the origin, thins the 32 curved arms from 908 faces to about 350 and
  redraws the masts and antennas as closed 12-sided rods on their own lines. Faces shut in between the great slabs of the belt and the two
  cores are left out (`drawn()`).
- **Paint:** after the show's still, the same above and below: pale gray-pink plates in large, uneven, upright patches down to about 0.7 of the
  paint (`StationPlating.layers`), gray rails and corner strips, dark gray-green ribs and boxes over the belt, nearly black pipes and machinery
  with a little dark red, pale lilac boxes on the arms, a nearly black belt with cool white windows. The game's light is brighter than the show's,
  so some paints are darker than the colors measured on the still.
- **The project's own:** the windows' places, the belt's small blocks and pipes between them (`belt_fittings()`), the rails on the plates' edges,
  and in the eight channels between the plates the pipes' collars, ribs, conduits and boxes (`fittings()`). Their sizes are in meters.
- **Kept from flickering:** the source's belt strips lie many deep with 2,255 pairs of faces in one plane; `shells()` sets them apart
  (`coplanar.separate_pieces`, 18 rounds), so the flicker scan is empty. The far mesh draws its thin sheets from both sides (`FarCare.backs`).
- **Lights:** a red one on every mast's tip, and three running lamps on the belt.
- **Sections:** `bridge` (upper masts), `upper_fore`, `upper_aft`, `belt`, `reactor`, `lower_fore`, `lower_aft`, `lower_masts`.
- **Collision:** a hull a plate, platform and box, a capsule a mast and antenna, one box for the belt. Pipes, arms, fins, windows, rails
  and small machinery have none: shots pass through them to the plates.
- **Line-up:** in none yet (`NOT_PARKED` in `tests/unit/test_ship_line_up_layout.gd`), and not `finalized` until its look is approved.
- **Far mesh:** keeps the 12 masts as they are (`FarLevel.kept`): the thinning would leave 702 m of the 861.
- **Build:** about 14 minutes on a busy machine and 8.1 GB at the peak, so it is built alone (`BUILD_ALONE`). Its far grid is 236 cells (`FAR_CELLS`) along the
  length, which is 384 on its height: with 384 along the length the skin has 786 tunnels, more than the 750 allowed.
