# `ea_asimov` (M10-T53)

`tools/procgen/assets/ea_asimov.py` on `parts/ea_asimov.py` (measured off the reference; `ea_asimov_fidelity.py` holds the planes)
and its own style `styles/ea_asimov.py`, on the Omega's machinery (`styles/ea_capital.capital_style`; its nozzles are painted dark, and the game lights them under thrust). An
unarmed Earth Alliance liner (Q84). The shape is in `docs/design-references.md`, "EA Asimov liner and mining transport". Option
`variant`: only `liner` (T56 adds the mining transport; the band is built in two halves split at the equator, where its sphere parts).

### Measurements

| | |
|---|---|
| Reference | `EA Asimov liner 600m.stl`, mapping `-x +z +y`, 3.47 m a file unit (T01) |
| Length | **600 m** (built 599.5: the saucer's nose) |
| Span, height | 347.4 m x 347.4 m (the sphere, 173.7 m in radius, centre 331.5 m aft) |
| Pieces | `hull` and `band` (the turning habitat band, 236 to 428 m, with the skin ahead of it from the ring's aft edge at 202 m; a `CapitalRotor` at 0.05 rad/s), a 4 096 px atlas each |
| Triangles | 19 358 drawn (hull 12 494 with the collars and the shuttle bay, band 6 864; capital budget 100 000) |
| Far meshes | 3 186 from 4.7 km (hull 2 122, outline 0.967 / 0.962 / 0.990 top, side and front; band 1 064, 0.995 / 0.994 / 0.971). The band and the core's bowl are one-sided skins with nothing behind them, so they are given a back first (`far_backing.with_backs`) |
| Texture sets | 109.3 MB high, 29.3 MB low (two 4 096 px atlases) |

Bow to stern: the saucer bridge (a lens 93 m across at 0 to 94 m) with its ridge, the keel under it; the spine lofted through six
measured stations (a skirt broadening to the face and a column with a crest above it) and a hexagonal pod each side; the forward
face: the sphere cut flat at 183 m, a collar ring (174 m, 60 to 75 m out, its outside sloping back to the face's edge) with
eleven teeth, and inside it the **bowl** (Q95, the show's deep cavity, not the reference's shallow disc): three terraces
narrowing from 60 m to 42 m in radius down to a floor at 214 m (40 m below the collar's face), ribs down its walls and lit ports
low on them, the skirt and the column running down into it, and in its floor the **hexagonal mouth** below the spine (45 x 27 m,
centre y -21.5 m, a frame 2 m deep; the shuttle bay's hall lies behind it, inside the fixed core the band turns round);
the band with a groove each side; the aft cap with the dark window band (429.5 to 441.5 m); the engine frame (a cross of radiator bars, 465
to 511 m) and six nacelles in two rows of three: the outer four the engines (oval drums, oval open bells), the middle pair the
reactors with square exhausts.

### Sections and hardpoints

Sections: `bridge`, `spine`, `face`, `habitat` (on the band), `sphere_aft`, `reactor` (blast) and `engine_r`, `engine_l`. No weapons or
interceptors; one bay, the shuttle bay, for the loadout's two shuttles (one crew shuttle, one Kestrel: T03, Q84); four engines; running lights red and green on the ring's flanks, white on
the saucer, red-orange beacons at the ring's keel and on the dorsal radiator bar. Collision budget 96 shapes a section (the face
93: the collar and the bowl's three terraces in 16 sectors each, their walls a metre in so the ribs are inside, six shapes
round the mouth's frame and nine round the bay's hall, none across the bowl, the mouth or the hall; the band 59, its forward
62 m a ring of 32 sectors round the fixed core); coverage 1.0 within 1 m (worst gap 0.93 m), every shape within 2.5 m
of the skin (worst 0.87 m).

### Fidelity (Q10)

```
.venv/bin/python3 -I tools/refview/compare.py "references/EA Asimov liner 600m.stl" ea_asimov --length 600 --right=-x --up=+z --aft=+y
```

| View | IoU | | Dimension | Mesh / STL |
|---|---|---|---|---|
| top | 0.971 | | length | 0.999 |
| side | 0.974 | | width | 1.000 |
| front | 0.996 | | height | 1.000 |

**Per-part sections** (`parts/ea_asimov_fidelity.py`; `test_ea_asimov.py` holds them): the saucer (3 planes), the spine (4, and
one along the centre line), the forward face (the collar and teeth by relief at 178 m: a plain cut there leaks stripes across the
recessed disc from the reference's open shells; the rim; the disc with the mouth), the mouth (2), the sphere (6), the grooves
(2), the engine frame (2, by outline: the reference's nacelles are inside-out where they run into the sphere) and the engines (4
across, the bells' thin walls judged along their length): 28 planes. **Exempt (Q95, the face only):** `face_collar_z178` (0.838),
`face_rim_z182` (0.811), `face_mouth_z200` (0.877) and `mouth_z190` (0.222), where the build has the show's bowl and the
reference a shallow recessed disc (`EXEMPT` in the fidelity file, each with the reason; a test holds that nothing else is
exempt). The other 24 are at 0.901 or over (lowest the engines at 520 m, 0.901, and at 575 m, 0.903; the spine 0.905 to 0.914);
the mouth itself holds in the bowl's floor (`mouth_z215`, 0.984).

### Surface: the patch skin, the liveries and the bars (Q86, Q87, Q95)

No panel mosaic and no seam lines (Q87): `PatchSkin` plates the whole hull in the Agamemnon model's manner, made in code (the
Agamemnon files are a style reference only): big plates wandering a few per cent in tone, darker patches at three sizes (14, 5 and
1.8 m fields) overlapping, a few low plates standing proud, and fine scratches; no near tile. One look (Q95: option B's warmer
white and denser, darker patches with option C's window rows on the band; A and C are gone): white sphere (`hull`), grey spine,
face and engines (`hull_panel`), dark window band (`hull_dark`), the band colour (`stripe`) in the show's green, the windows a pale
blue glow (groups of four every 15 degrees: one row on the aft cap's dark band, two on each half of the turning band).

**The show's layout** (Q95): a band-coloured **ring** round the forward face, about as wide as a bar (187 to 202 m along the
axis, 24.5 m over the sphere; narrowed by the maintainer on 2026-11-25 from the whole forward cap), behind a thin white rim
(183 to 187 m) outside the grey collar, and **bars** 25 m wide running aft from the ring to the aft groove, white between them.
So that the bars meet the ring whole while the band turns, the skin from the ring's aft edge to the forward groove
(`band_lead`, 202 to 236 m) is the band piece's and turns with it, the forward clamps on it; the forward cap's structure and
collision under it stay the hull's (a hit there is the `face` section's), and the running lights stand on the ring.
A ship has **six or eight bars** (the *Asimov* six, as the stills). The bars are in no atlas:
the band piece is baked white and its surface entries carry `band_bars` (the sphere's radius, the span along the axis, half a bar's
width, in the band's own frame; `CapitalSpec.piece_surface` adds keys to one piece's entries), and the shader draws the ship's
count on fragments of that sphere, in the livery's colour at the white's own shade (patches and wear show through). Both counts
stand at multiples of 15 degrees, between the window groups.

**Liveries** (Q86): one atlas for all. The bands are baked green; every opaque surface entry carries `band_tint` (the baked green,
the liveries' colours, the names list); `BandTintMaterial` (`assets/shaders/hull_band_tint.gdshader`) repaints the texels whose
hue is the band's in the ship's livery, keeping their shade (patches and wear survive), so video memory stays one ship's. The
livery and the bar count are the ship's `skin_variant` (`BandTintMaterial.variant`: the livery's index plus 8 times the bar
count's place in `bar_counts`; `HullSheenMaterial.variant_of_mesh` hands it on): both by its name's place in
`data/ships/names.json` `ea_asimov` (science-fiction authors and, second, the show's *Callisto*, Q88), the livery going round the
five colours (green, deep blue, maroon, amber, teal) and the count round 6 and 8, so ten names give every pairing: `EAS Asimov`
green 6, `EAS Callisto` blue 8, `EAS Heinlein` maroon 6, `EAS Clarke` amber 8, `EAS Bradbury` teal 6, `EAS Le Guin` green 8; a
name off the list stable ones from its letters.

Break-up chunks: nothing in the game draws a capital's chunks loose yet (`CapitalShip.chunk_mesh` is read by tests only; a
broken capital keeps its pieces, which wear the livery). A chunk shares its piece's material, so whoever spawns one sets the
ship's `skin_variant` on it (`HullSheenMaterial.set_variant`) for the ring's colour; the band's bars need more, since a chunk's
mesh is in its own frame and the shader finds the bars from the piece's (a per-node offset, when chunks are drawn).

### In the game

`assets/ships/ea_asimov.tres`, catalogue `ea_asimov` (class `cruiser`, `random_pool` false, not finalized until the look is
approved): 2.4e8 kg (the skin's area at 260 kg/m2, the Omega's rule), inertia a solid box of that mass, 4 m/s2 on its four
mains (120 m/s, the traffic's cruise, in 30 s), retros at half a main, 1.7 m/s2 sideways and up, 30.6 deg/s, a half turn in 7.6 s
(85 % of the raider carrier's, `data/capitals/handling.json`, Q320), 9 000 hull points (T03), no jump engine. `capital spawn ea_asimov` names it from the list.

**Stage 2, the docking collars (Q84).** Four collars stand on the tips of the collar's lower teeth, at 34.5 and 70.5 degrees
below the horizontal each side (`parts/ea_asimov.docking_collars`, `COLLAR_TEETH_DEG`): a lock 2.6 m in radius with a lit rim,
2.6 m ahead of its tooth, facing forward. Each is a `dock` hardpoint (a new kind of `parts/capital.py`), written to
`hardpoints.json` as `docking_ports` in the small craft's form (`name`, `section`, `position`, `out`, `up`, `radius_m`):
`collar_upper_r`, `collar_upper_l`, `collar_lower_r`, `collar_lower_l`, all in the `face` section, so none turns with the band.
A hull without collars writes no `docking_ports` (its files are unchanged). They are below the spine (which stands above the
axis), so a crew shuttle backed onto one by its stern hatch lies clear: swept from its mated place out along the lane, its
collision is **29.4 m** from the rest of the hull and its stern flaps **1.8 m** from the lock's rim, 28.3 m and 0.7 m when it
is off by 0.75 m and 2 degrees of roll; shuttles on neighbouring collars are over 8 m apart (`test_ea_asimov.py`, as M10-T70
sweeps Babylon 5's bay). The game side is `ShipDock` (`docs/architecture.md` §22.12): `shipdock`, the `liner_dock` scene.
The collars add 448 triangles (19 296 in all) and 8 collision shapes (the face 86 of its budget's 96).

**Stage 2, the shuttle bay (Q84, Q96).** The first plan, a hall spread sideways inside the fixed forward section, could
not hold either craft: the mouth is 45 x 27 m, there were 20 m between the bowl's floor and the turning band, the crew shuttle
is 38.0 x 18.8 x 10.7 m and the Kestrel with folded wings 29.0 x 22.9 x 19.4 m. The maintainer chose **option A** (Q96): the
band's collision is a ring round a fixed core, and the hall runs straight back inside that core. Nothing changes to look at
from outside.

| | |
|---|---|
| Mouth | the hexagon in the bowl's floor, 45 x 27 m, now a frame 2 m deep (214 to 216 m) with a sill under the deck |
| Hall | 216 to 286 m (70 m deep), 70 m wide, 23.2 m high (y -31.2 to -8.0 m); `parts/ea_asimov.shuttle_bay`, `BAY_*` |
| Lining | Babylon 5's grey bay metal lit red by the bay's own lamp (`capital_bays.launch_bay(metal=True, housing=False)`), small lamps on the roof's edges, a wall round the mouth; all on the interior layer (Q68, `capital_bays.hall_of`): 64 triangles in `ea_asimov_interior.glb` |
| Door | a roll-up shutter 45.4 x 27.1 m across the mouth, inside its frame (`doors`: `bay_shuttle_door`); shut unless a craft passes; the lamp lights as it opens |
| Berths | two, side by side: `bay_shuttle_0` the crew shuttle's, to starboard; `bay_shuttle_1` the Kestrel's, to port |
| Fixed core | 52 m in radius, 236 to 298 m; the band's collision is a ring of 32 sectors round it there (two steps of 16), solid aft of 298 m |

**The lanes fan.** Each craft is about half the mouth wide, so two cannot pass it side by side, and a hall 70 m deep has no
room to step sideways behind it. Each berth has its own straight lane through the middle of the mouth's sill, 20 degrees to
its side of the ship's axis (`berth_fan_deg` -20 and 20, the way out turned to starboard of the bay's; `berth_run_m` 49.1 and
54.0 m from the mouth's plane back to the craft's middle, its stern 3 m off the back wall). A craft backs down its lane tail
first and rests nose out; in the hall the two lie in a V, 13.5 m apart. The deck stands 3.8 m above the mouth's lower edge:
there the folded Kestrel, which is 19.4 m tall in a 27 m mouth, has the same room above and below. `mouth_m` in the `bay`
hardpoint is the hall's own section (the interior layer and the game's hall volume read it); `aperture_m` is the mouth's.

**The band is a habitat ring.** Its collision from the forward groove to 298 m is sixteen sectors a step whose flat inner
faces are the core's sides (as built they lie face to face; turned, the ring's faces come no nearer the axis than 51.0 m).
The hall's far corners are 46.9 m from the axis, 4.1 m inside the ring whichever way it has turned, and its back wall is 12 m
ahead of the band's solid part. The core (the block behind the mouth's frame, the core round the hall and its solid end,
nine shapes, all the `face` section's) is the hull's and does not turn.

**Clearances** (`test_ea_asimov.py`; each craft's hit volumes, the Kestrel's wings folded, swept down its lane from 150 m out
to its berth against every collision shape of the liner but the deck it stands on; `tools/procgen/tests/convex_gap.py` gives a lower bound
of the gap, so a pass is clear by at least that much):

| | on its lane | off by 0.75 m and 2 degrees of roll | past the other craft in its berth | past a shuttle on a collar |
|---|---|---|---|---|
| crew shuttle | 2.96 m (its stern flaps to the hall's side wall, berthed) | 2.20 m | 11.8 m | 8.7 m |
| Kestrel, folded | 2.76 m (a wing root to the mouth's lower side) | 1.82 m | 2.9 m (its body past the crew shuttle's bow) | 9.1 m |

**In the game.** The bay is the liner's hangar (`CapitalHangar`, T17): the loadout gives it one crew shuttle and one Kestrel,
launched and recovered through the mouth as the Hyperion's are (`data/capitals/capitals.json`, `carrier_launch.hulls.ea_asimov`:
taken in 250 m out, ahead of the nose, and let go 90 m past the mouth, clear of the collar's teeth). Craft that are not the
liner's berth there through `ShipDock` (`docs/architecture.md` §22.12): the bay's hardpoint says `visitors`, and a berth is
free for one only when the liner's own craft leave it room.

Look sheets (gitignored): `references/screenshots/M10-T53 Asimov liner/look_sheet_r3.png` (the narrowed ring: the first still
beside the build at its angle, the port side, an eight-bar ship) and `look_sheet_r2.png` (the ring still over the whole cap:
the show's two stills beside the build at their angles, the bowl close, the five first names lit and in shadow; `scripts/model_sheet.sh`, whose `turn:<yaw>:<pitch>`
view matches a still's angle; Forward+ on the RX 6950 XT). The first round's `option_sheet.png` and `livery_sheet.png` are beside
it. Video memory there: one liner 107 MB over the empty scene (870 to 977 MB, both 4 096 px sets); the five liveries and both
bar counts one after another add nothing (one atlas, one material a piece).

### Open for the human tester `(H)`

- The look sheet (`look_sheet_r3.png`): the ring, the rim and the bars' width against the stills; the bowl's depth and the structure on its walls; the
  liveries' colours against the white and in shadow.
- Stage 2: the docking sheet (`stage2_docks.png` beside the look sheets): the collars' size and place on the teeth, a crew
  shuttle mated and one backing in. Fly it: the New game list's "Liner docking" (`--scenario=liner_dock`), target the docking
  collars, hold X; hold X again to leave.
- Stage 2: the shuttle bay's geometry (above: A, B, C or D).
