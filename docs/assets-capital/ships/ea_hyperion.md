# `ea_hyperion` (M10-T22)

`tools/procgen/assets/ea_hyperion.py` on `parts/ea_hyperion.py`, `parts/ea_hyperion_dims.py` and `parts/ea_hyperion_aft.py` (measured off the reference; `ea_hyperion_fidelity.py` holds the
numbers) and its own style `styles/ea_hyperion.py` (the show's light grey with royal-blue bands, plated in the fleet's mosaic),
on the Omega's machinery (`styles/ea_capital.capital_style`: lit red bays, blue-white engines). Earth Alliance and the renegades.
The shape is in `docs/design-references.md`, "EA Hyperion-class heavy cruiser".

### Measurements

| | |
|---|---|
| Reference | `EA Hyperion Class Heavy Cruiser.stl`, mapping `+x +z -y` (T01); the reference is lopsided by modelling slop, so the hull is built symmetric (the maintainer approved) |
| Length | **1 025.39 m** (T01) |
| Span, height | 249.4 m x 266.2 m (the STL 248.7 x 267.4) |
| Pieces | `hull`, one 4 096 px atlas |
| Triangles | 10 176 (capital budget 100 000) |
| Texture sets | 56.0 MB high, 16.0 MB low |

### Sections and hardpoints

Eleven sections: `bow`, `magazine`, `bridge` (the tower, blade, fin and pods), both `hangar` sponsons, `truss`, `reactor`,
`spine_aft`, both `fuel` tanks and `engines`. Mounts as `data/capitals/loadouts.json` (T03): 2 heavy plasma in the bow face,
2 particle cannons (deck and keel), 2 medium and 4 light plasma/pulse domes, 2 torpedo tubes, 4 interceptors, and in each
sponson a lit Starfury bay over a lit shuttle bay (6 Starfuries, 2 shuttles).

**Paint** (the maintainer, 2026-11-21): the royal-blue band is a continuous ring, as in the show's stills. Two rings round the
forward hull (172 to 192 m and 318 to 338 m), each painted across the roof, both flanks and the belly (the hull lengths,
the deck and the keel strake are cut at the band so it closes under the hull), and one round the tower. The old single stripe
along the roof's starboard edge is gone.

**Name and hull number**: the ship's whole name in the bands' blue across the forward roof and on each flank of the tower
(`mark_name_*`, `text: "name"`), and its hull number, the show's "21" (still 02), white outlined in black like the bow's name (Q65), on each flank of the forward
hull between the bow band and the flank dome turret (`mark_number_r` and `_l`, 26 m, `text: "number"`; each leans with the
widening flank so neither digit sinks into it). The number is data:
`data/ships/names.json` `hull_numbers` gives each Hyperion name its own (`Hyperion` 21, `Lexington` 34, ...); `ShipNames.hull_number_of`
reads it (a repeated name, "Hyperion 2", keeps its number) and `HullMarks.text_for` prints it. **Renegades**: red X marks on
both tower flanks and the roof (`only_faction` `renegades`).

**Nose, emblem and floods (M10-T22 refinement)**: the bow's face is hull grey with a blue ring just behind it (`nose_ring_lip`
and `nose_ring`, 50.3 to 58 m, behind a 0.3 m grey lip). Its centre is recessed 3.25 m (the V5c's 3.26 m) inside a 3 m lip
(`nose_recess`; the V5c's lip is 7 to 11.5 m, too wide for the first STL's outer rods), the floor grey (`nose_face`); the antenna
rods (lowered 2.5 m, `ARRAY_LOWER_M`), the torpedo tubes and the bow lamp all root in the floor. A forward dish hangs under the
crown's saucer as both STLs have it (`forward_dish`, the V5c's: a flat face 11.3 m in radius at 346.1 m, no tilt, a feed ahead
and a boom and post back to the saucer). The bow name and hull number are outlined in black; the emblem is a picture mark. The emblem and the tower's name sit on the smooth tower flank aft of the forward hull and
the sponson (`EMBLEM_Z`), the emblem lit by a lamp on a bracket directly below it shining up (`flood_emblem`); a lamp on a post
at the front of the roof lights the bow's name (`flood_name_roof`, on the axis); the crown floods as before. Each flood's pool
is baked onto every hull part it reaches (`Flood.parts`).

### Fidelity (Q10)

Against `references/EA-Hyperion-V5c.stl` (Q58): silhouettes top 0.944, side 0.918, front 0.963; width and height within 1 %,
length 4.3 % over (the old STL's antenna rods reach past the V5c's bow); 31 per-part sections (`parts/ea_hyperion_fidelity.py`,
`test_ea_hyperion.py`) all at 0.926 or over, no exemptions.

### In the game

`assets/ships/ea_hyperion.tres`, catalogue `ea_hyperion` (class `destroyer`), 17 000 hull points (T03), reaction drive, opens its
own jump points. `capital spawn ea_hyperion` names it from the list (`EAS Hyperion`, `EAS Lexington`, ...).

**Handling (Q200):** it comes about as the Nova does: pitch and yaw at up to 20 degrees a second on 1.225e12 and 1.215e12 N m
(3 degrees a second squared), a half turn from rest to rest in 18.4 s with its bow never past the heading
(`tests/integration/test_warship_turns.gd`). Roll, mass, mains and retros are T22's.

Look sheet (gitignored): `references/screenshots/M10-T22 Hyperion/look_sheet_final.png` (`model_sheet.sh` shots and the in-game
broadside with the painted name and number, `in_game/broadside_name_number.png`).

### Open for the human tester `(H)`

- The look against the stills: light grey, band widths, the white hull number's outline in shadow.
- At the player's flank view the number is easily hidden by a Starfury; it reads best from the capital's own side.
