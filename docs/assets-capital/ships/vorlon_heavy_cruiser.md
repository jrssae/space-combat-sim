# The Vorlon heavy cruiser

`assets/generated/vorlon_heavy_cruiser`. 1 528 m long, 461 m across the claws, 302 m tall. Class `capital`. Generator
`tools/procgen/assets/vorlon_heavy_cruiser.py`; `parts/vorlon_heavy_cruiser_source.py` reads the model, `parts/vorlon_heavy_cruiser_hull.py` sorts it into sections,
`parts/vorlon_heavy_cruiser_paint.py` holds the marks and lights, `styles/vorlon_heavy_cruiser.py` the colors. What it shares with the
[transport](vorlon_destroyer.md) is in `parts/vorlon_ship.py` and `styles/vorlon_ship.py`: skin, emitters, main beam, far mesh. Game side:
`assets/ships/vorlon_heavy_cruiser.tres`, `assets/weapons/ancient_lance.tres`.

## Reference

- The hull **draws the fan model's own faces**: thing:4394203 by Badhaircut55, CC BY-NC-SA 4.0 (`docs/third-party.md`), one file in
  `assets/source/vorlon_heavy_cruiser/` (Git LFS). Without it the asset is left out of a build and its tests skip.
- The claws' tips are the bow (Q229). Frame: x starboard, y up, z aft from the tips, m; y 0 is the axis the claws stand round.
- The model is some 730 shells laid into each other: 44 large ones, told apart by where they lie (`SHELLS`), and the claws' teeth, told apart by their
  faces (`TEETH`). The large ones are coarse, so they are rounded; the port side is the starboard one mirrored; open tooth blocks and struts are closed. A shell that no part takes stops the build.
- One thing leaves the model: a side pod's nose is drawn in by up to 2.9 m, for it lies flush in its lobe's skin there and showed as a row of teeth.

## Parts

| Part | Where | What it is |
|---|---|---|
| Claws | z 0 to 860, at the four corners | sections `claw_*`; they never move; two rows of blue teeth down the inner side; each tip has an emitter |
| Inner body | z 584 to 1 196 | section `fore`: a tube, its mouth ahead, four lobes and eight thin tendrils round it |
| Claws' roots, their arms and struts, top and bottom lobes | z 662 to 1 481 | section `waist`, with the gray band |
| Side lobes | z 756 to 1 287 | sections `side_*`: a lobe with the fighters' opening, and a slim pod behind it |
| Bulb and stern | z 1 106 to 1 405, to 1 528 | sections `bulb` (reactor) and `stern` (drive: four scoops), four round pods with a small pale-blue light in their mouths |
| Crest | z 1 048 to 1 423, on top | section `crest`: the small body on its pylon, part of the ship |

It is drawn in three slices, cut at z 500 and 925. Its lobes are thin shells, so the walls at the cuts are held inside the hull (`walls_inside`).

## The openings

- One in the middle of each side lobe, 20 m wide. **Nothing shows at rest**: the door is the hull's own skin (`kind: skin`).
- When it opens (3 s), the hull's shader draws the skin back round the middle: every vertex within 24 m moves outward, the skin parted to nothing is not drawn,
  and its rim rolls inward to meet the hall (`skin_opening.gdshaderinc`; compiled into `hull_opening.gdshader`, which only this hull uses). The skin is
  the same one throughout, so its blotches stretch with it and come back as they were.
- `SkinDoorNode` is the door: it draws nothing and tells the hull how far each side stands open (`RenderPiece.set_skin_opening`). The manifest's
  surfaces carry the place and size (`opening`). While one is open the hull keeps its finest level of detail,
  or the skin would have too few corners to part from some 300 m on. The far mesh stays whole.
- Behind it lies a small round hall with three berths, near black at the back with a little blue light by the rim, so that the opening reads as deep. Skin covers it from
  outside, where it would show between the lobe and the inner body. A Vorlon fighter is 26 m across with its petals out and 16 m folded, so it leaves and comes home folded
  (`WingFoldNode`). Six in all, three a side; no shuttles, and nobody else docks.
- The collision hulls leave the opening free at all times, as with every bay door.

## Finish

- **Skin.** The transport's, with blotches of 6 m, softer and less dark: at this size its bold ones looked like camouflage.
- **What is no skin.** The gray band (z 976 to 1 080, pale edges) and its red mark, the teeth, and the gray lining of the claws have no metal in their paint, and
  the sheen layer leaves such paint alone (`skin_metal`): no blotches, no iridescence, and no red on red ships.
- **Dark bands** of the same plain kind: round the spine (the top and bottom lobes, z 840 to 920), round the crest (z 1 113 to 1 131) with two thin lines running aft from
  it, round the head (z 645 to 660), and a patch above and below on each side of the bulb (z 1 241 to 1 300).
- **Pale ribs** cross the claws' outer skin from the inner edge about to the middle, fainter on the roots' tails. They are skin: blotches lie over them, and a red ship tints them.
- **The mark** is our own design: a crescent over a seed, with two strokes and a dot under it.
- **Red ships.** About one in five by its name: `Ulkesh Naranek` is red, `Kosh Naranek` is not.
- **Drive.** Gravitic, no plume: the four scoops glow yellow inside, on a red ship in its own ember shade (`variant_light`), a fifth of it at rest and all of it at full thrust.

## Weapon and shield

- **The beam** (`ancient_lance`): 2 500 a pulse, every 8 s, 12 km, 12 m wide: twice the transport's damage. It starts midway between the claws' tips, where the four green beams
  meet (`meeting_point`), and swings any way its own hull leaves free, 45 degrees a second.
- **The green beams** are the transport's (`CapitalGather`), on the far model too: warning and shield, four fifths of every shot from within 45 degrees of the nose
  (`data/ships/bow_shields.json`). Flown, a tap of the trigger switches the beam and a hold raises the shield (Q442).

## Handling

It turns at up to 21.4 degrees a second, about as the Asimov liner (`share` 0.595 in `data/capitals/handling.json`), and gains 8 m/s² ahead.

## Jumps

It opens its own points and fits a gate, and goes through stern first (`jump_facing.reverse`).

## Scores

`.venv/bin/python3 -I tools/refview/vorlon_heavy_cruiser_score.py`: silhouettes top, side, front 0.990, 0.986, 0.990. All 13 sections
0.91 or better, measured with the model's open blocks closed as the build closes them, and without the halls and their covers, which the model does not have. 99 434 triangles of the class's 100 000.

## Tests

`tools/procgen/tests/test_vorlon_heavy_cruiser.py`; `tests/integration/test_vorlon_heavy_cruiser.gd` and `test_vorlon_heavy_cruiser_wing.gd` (six fighters out, home,
and out again, none scratched); `tests/unit/test_skin_door.gd`.
