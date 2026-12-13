# Narn transport (70 m)

`Narn_Transport.stl` (an ASCII STL), 0.190 m per file unit at 70 m. This is the ship the fan wiki calls the Narn
freighter (Tal'Quith, Na'Tan): "a forward cockpit ... and a large aft cargo area", "based on the Frazi class (Narn
fighter) mesh with a different, up-scaled cockpit and a large cargo container on the rear". The wiki gives 70 m long,
33 m beam and 18.7 m draught, from the game "Babylon 5: Into the Fire".

Reading the frame: the crescent's prongs and the cockpit point to file -x and the box ends at +x, so file x, the
file's longest axis, is the length. The model is mirror-symmetric about file y = 0 and not about z, so file y is the
span and z the height. The draught of 18.7 m matches the 18.05 m the model has along file z at 70 m, and
"Tal'Quith.JPG" shows a flat ship whose length is about three times its visible height. File +z is up: the flank
towers and a small dorsal block are on that side, and the box hangs mostly below the crescent. Mapping
`--right=+y --up=+z --aft=+x`. Length 70.0 m, span 46.0 m across the crescent, height 18.05 m; y is measured from the
crescent's centre plane. The wiki's 33 m beam matches the 34.2 m across the two fins (x ±17.1), not the crescent's
prong tips.

| Part | Size and place |
|---|---|
| Crescent | a flat plate 46 m across, z 0 to 51.3, 7.8 m thick along the centre line and thinning towards the rim by about 0.14 m per metre on each face, then beveled to an edge over the last 1.9 m or so (about 1.9 m thick where the bevel starts and 2.2 m thick 3 m in from the rim, on the STL's sections at z 12 to 32; T14). The prongs are a thinner slab, about 2.1 m, that thins to the tips, and the plate steps up behind the notch's back. In plan two prongs reach forward to sharp tips at x ±10, z 0. Their outer edges sweep out to the full 46 m at z 27; their inner edges step out to x ±13.2 by z 9 and run straight back to z 15, so the notch between them is 26 m wide at its back. Behind z 27 the outline sweeps in to x ±13 at z 47, where the box covers it; the centre runs on under the box to z 51.3. |
| Cockpit | in the notch, a blunt hexagonal nose 17 m across at its widest and 4.9 m tall, z 2.8 to 15.8, with a framed canopy recess 12 x 7 m on top (z 6.2 to 13.3) |
| Dorsal block | 6.9 x 2.5 x 6.1 m on the crescent's top, z 20.3 to 26.5, with a rod 2.5 m across running aft to the box |
| Fins | two upright plates 0.5 m thick at x ±17.1, reaching 8.1 m above and 8.6 m below the centre plane, z 28.4 to 44.1. The leading edge is upright; the trailing edge sweeps forward from z 44 at the root to z 38 at the tips. |
| Flank towers | inboard of each fin (x ±13.1 to ±17.0), on top, rising to 9.0 m above the centre plane, z 35.25 to 43.9; the front slopes back from z 34.8 at the foot to z 39.0 at the top (y 7.93). Three vanes 0.67 m thick stand in front (x ±14.1, ±15.0, ±16.0): each rises from the crescent at z 34 leaning back, bends over at y 5.9 and runs aft into the tower's front. A slotted crown (x ±14.15 to ±15.54, z 40.36 to 43.07, up to y 9.0) with a U-shaped slot 0.47 m wide tops it. |
| Cargo box | 25.5 m wide and 14.0 m tall (9.0 m below to 5.0 m above the centre plane), z 31.2 to 70.0, chamfered edges. Its front stands against the crescent's rear edge, its aft lower edge is cut back from z 66 to 70, and two vent grilles of five slats sit on its top near the aft end. |

The model has no nozzle. The flank towers are the "engines on the flanks" of D59, so the generator puts the main
nozzles on the towers' aft faces (z 43.9; a 0.9 m bell, its exit at z 44.72).

| Where | sRGB | Read from |
|---|---|---|
| Crescent, cockpit, fins, towers | green #3A5A48, recesses #26392F (lit faces read #4F6E5A) | Tal'Quith.JPG, Tal'Quith's collision.JPG, Na'Tan.JPG |
| Red marking | a red band #A3241C on each side of the crescent, where Tal'Quith.JPG has the Narn emblem. The emblem is a franchise mark and is not reproduced. | Tal'Quith.JPG |
| Cargo box | light grey #B7BAB5, one green panel #4E7552 on each side, yellow and black hazard marks (#D2B032, #262626) at its corners | Tal'Quith's collision.JPG |
| Canopy | dark green glass #10201A | not readable in the captures; our choice |
| Engine glow | orange-white #FFB070 | not seen in the captures; our choice |

**Texture (M5-T27, the `narn` pack).** Tal'Quith.JPG and Na'Tan.JPG show the crescent as big plates with dark seams and a
mottled, uneven green; Tal'Quith's collision.JPG shows the cargo box's plates and its corner marks. The Narn ships read
hard-used: dark seams, a strong plate-to-plate tint, chipped edges with some bare metal, grime and long streaks aft, matte
paint, on the green and the grey box alike. The tower throats glow orange-white. No emblem (a franchise mark).

Turrets (2): the wiki gives the freighter "pulsed green bolts" from a "twin emplacement" ("And Now for a Word"). The
towers' slotted tops are the model's turret-like mounts: one turret on each tower top at (±14.85, +9.0, 41.7) (the
slotted crown, x 14.15 to 15.54, z 40.36 to 43.07), up +y, with an arc wide enough to fire down past the crescent's
edge. Below the crescent that covers only the space beyond its edge; turrets are dorsal only (Q19), so the belly has
none.

Sources, checked 2026-11-02: https://babylon5.fandom.com/wiki/Narn_freighter,
https://babylon5.fandom.com/wiki/File:Tal%27Quith.JPG, https://babylon5.fandom.com/wiki/File:Tal%27Quith%27s_collision.JPG,
https://babylon5.fandom.com/wiki/File:Na%27Tan.JPG, https://babylon5.fandom.com/wiki/File:Na%27TanvsMolios.JPG.
