# `ea_earthforce_one` (M10-T294)

Earthforce One, the ship of the Earth Alliance's president, **410 m** long and 443 m across her wings, her saucer 247 m wide. Class `cruiser`. Unarmed, gate
only, no fighters of her own. Nothing on her turns, and her red lights burn steadily.

| What | Where |
|---|---|
| Generator | `tools/procgen/assets/ea_earthforce_one.py` (`GENERATOR_VERSION` 1, no options of its own) |
| Source model and its machinery | `tools/procgen/parts/ea_earthforce_one_source.py` |
| Saucer, discs, columns, wings, forward body | `tools/procgen/parts/ea_earthforce_one.py` |
| Seal, wedges, strips, wing cells, lights | `tools/procgen/parts/ea_earthforce_one_marks.py`; the seal's picture in `tools/procgen/core/hull_decals.py` |
| Colors | `tools/procgen/styles/ea_earthforce_one.py` |
| Its death's fire | `breakup.burns` in `data/capitals/capitals.json`, `src/capital/breakup_fire.gd`, `src/rendering/hull_burn.gd` |
| Tests | `tools/procgen/tests/test_ea_earthforce_one.py`, `tests/integration/test_ea_earthforce_one.gd` |

## Reference

- Badhaircut55's model, thing:4341517, CC BY-NC-SA, in `assets/source/ea_earthforce_one/` (Git LFS). The machinery is the model's own faces, so the built
  asset keeps that license. Its bow is the file's -y, up is +z, port is +x.
- The television ship's proportions differ along the ship: `stretched` moves the columns and wings 27 units aft, the boom and its disc 35 ahead, and
  the disc is 1.2 and the dish 1.75 times as large. Across the ship the two agree, which the test of the outline from ahead uses.

## Parts

- **Drawn anew from outlines** (`lathe`): the saucer, the disc behind it, the columns, the forward disc and the dish. The wings are plates.
- **The model's own shells, thinned one by one:** struts, links, gear, bells, claws, boom. One quarter is thinned and turned four times. Round bars and
  clamp plates are drawn anew (`bar`, `plate`), since thinning twists them. Shells that lie in each other stand some centimeters apart, so nothing
  flickers. The model's fine ribs are left out.
- **Windows:** fifteen blocks of eight by three round the saucer's rim, each pane its own face.
- **Hub:** eight spokes to a dark ring, a lighter floor, one dark machine in each field.
- **Forward gear:** twelve arms below the forward disc.
- **Blue** lies on the port sides of the upright wings and on both sides of the level ones.
- **The seal** is a mark of its own on the saucer's face, in the light of a flood lamp at the end of the top spoke. No name.

## Sections and budgets

Saucer 0.28 (reactor), back disc 0.1, forward body 0.1 (bridge), four columns 0.09 each (one engine each), four wings 0.04 each.
About 57,800 triangles (class 60,000), one 4,096 px atlas, 53 MB of textures (13 MB the low set). A build takes about 200 s and 5 GB.

## Death

About ten seconds, wherever the killing hit lands: pink-white fire at the columns' aft end, holes through columns and wings from the roots outward while
the fire runs forward between the columns and her windows go dark (3 to 6 s), the columns gone, bits sprayed from the saucer's back edge and a fire
through the hub (6 to 8 s), the wings, the forward body, and last the saucer with the reactor (9.4 s). `kill target` in the console starts it.
