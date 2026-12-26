# `ea_asimov` (M10-T53)

`tools/procgen/assets/ea_asimov.py`, drawn from its fan model (`assets/source/ea_asimov/`, Q284; `docs/third-party.md`):
`parts/ea_asimov_source.py` reads the model and names its shells, `parts/ea_asimov_hull.py` turns them into the ship's parts with
their paint and collision, and `parts/ea_asimov.py` makes what is the game's own at the model's measures: the sphere's skin with the
turning band, the bowl, the shuttle bay, the collars, and the windows (`ea_asimov_fidelity.py` holds the planes the build is judged at).
Its style is `styles/ea_asimov.py`, on the Omega's machinery (`styles/ea_capital.capital_style`; its nozzles are painted dark, and the game
lights them under thrust). An unarmed Earth Alliance liner (Q84). Option `variant`: only `liner`; the band is built
in two halves split at the equator. Its sister, the [mining transport](ea_mining_transport.md), is a generator of its own that shares this one's code.

### Measurements

| | |
|---|---|
| Source model | `assets/source/ea_asimov/EA_Asimov_liner_600m.stl`, mapping `-x +z +y`, 3.47 m a file unit (T01) |
| Length | **600 m** |
| Span, height | 347.4 m x 347.4 m (the sphere, 173.7 m in radius, centre 331.5 m aft) |
| Pieces | `hull` and `band` (the turning habitat band, 226 to 428 m, with the skin ahead of it from the ring's aft edge at 202 m; a `CapitalRotor` at 0.05 rad/s), a 4 096 px atlas each |
| Triangles | 86 234 drawn (hull 78 074, 5 268 of them the backs of its thin sheets, band 8 160; capital budget 100 000) |
| Far meshes | 3 855 from 4.7 km (hull 2 980, band 875). The band and the core's bowl are one-sided skins with nothing behind them, so they are given a back first (`far_backing.with_backs`), and what the thinning still tears open is drawn on both sides (`FarCare.backs`) |
| Texture sets | 109.3 MB high, 29.3 MB low (two 4 096 px atlases) |

Bow to stern, all of it the model's but where it says so: the saucer with its dome and ports (each face split in four on the curve its
normals tell of, `_rounded`, so its rim shows no corners), a lit front window set in the slot the
model leaves for it; the keel under it; the spine with its machinery (a skirt broadening to the face, a column with a crest, tanks, pipes,
thrusters, a pod each side), run on into the bowl by roots of the game's own; the forward face: the sphere cut flat, the collar's
teeth, and inside them the **bowl** (Q95, the show's deep cavity, not the model's shallow disc): terraces down to a floor at 214 m, ribs
down its walls and lit ports low on them, and in its floor the **hexagonal mouth** below the spine (45 x 27 m, centre y -21.5 m, a
frame 2 m deep; the shuttle bay's hall lies behind it, inside the fixed core the band turns round); the sphere with a **dark band sunk
in the skin** at each end of the turning part, under the model's clamps, the forward one with the lit windows on its floor (Q284: 12
groups of 4 by 3 panes, midway between the clamps); the flat stern with its dish; the engine frame (a cross of radiator bars) and six
nacelles in two rows of three: the outer four the engines (oval bells, their bores open), the middle pair the reactors.

No two walls share a plane (`test_no_two_walls_share_a_plane`): every recess, pane, and fitting stands 3 cm or more off its neighbor.

### Sections and hardpoints

Sections: `bridge`, `spine`, `face`, `habitat` (on the band), `sphere_aft`, `reactor` (blast) and `engine_r`, `engine_l`. No weapons or
interceptors; one bay, the shuttle bay, for the loadout's two shuttles (one crew shuttle, one Kestrel: T03, Q84) and a visitor; four engines; running lights red and green on the ring's flanks, white on
the saucer, red-orange beacons at the keel and on the stern. Collision budget 100 shapes a section (the face 98: the collar and the
bowl's three terraces in 16 sectors each, their walls a metre in so the ribs are inside, the mouth's frame and the block round the
bay's hall, none across the bowl, the mouth or the hall; the band 89, its forward half a ring of sectors round the fixed core; the
engines 36 a side, their bores open); coverage 1.0 within 1 m, every shape within 2.5 m of the skin.

### Fidelity (Q10)

```
.venv/bin/python3 -I tools/refview/compare.py assets/source/ea_asimov/EA_Asimov_liner_600m.stl ea_asimov --length 600 --right=-x --up=+z --aft=+y
```

| View | IoU | | Dimension | Mesh / STL |
|---|---|---|---|---|
| top | 0.996 | | length | 1.000 |
| side | 0.996 | | width | 1.000 |
| front | 0.996 | | height | 1.000 |

**Per-part sections** (`parts/ea_asimov_fidelity.py`; `test_ea_asimov.py` holds them): the saucer, the spine, the engine frame and the
engines 0.98 to 1.00, the sphere 0.956 to 0.998, the sunken bands 0.97 and 0.99, the mouth in the bowl's floor 0.984. **Exempt (Q95, the face
only):** `face_collar_z178` (0.932), `face_rim_z182` (0.814), `face_mouth_z200` (0.875) and `mouth_z190` (0.221), where the build has the
show's bowl and the model a shallow recessed disc (`EXEMPT` in the fidelity file, each with the reason; a test holds that nothing else
is exempt).

### Surface: the patch skin, the liveries and the bars (Q86, Q87, Q95)

No panel mosaic and no seam lines (Q87): `PatchSkin` plates the whole hull in the Agamemnon model's manner, made in code (the
Agamemnon files are a style reference only): big plates wandering a few per cent in tone, darker patches at three sizes (14, 5 and
1.8 m fields) overlapping, a few low plates standing proud, and fine scratches; no near tile. One look (Q95: option B's denser,
darker patches; Q284: its white a little cooler), matt, with a quarter of the hulls' clear coat (`COAT`), as the usual one put hard spots on
every plate facing the star: white sphere (`hull`), grey spine, face and engines (`hull_panel`), dark sunken bands and machinery decks (`hull_dark`), the band colour (`stripe`) in the show's green, the windows blue in the forward sunken band alone (`window`) and
cyan at the saucer's front (`window_front`), both faint enough to keep their color as in the stills.

**The show's layout** (Q95): a band-coloured **ring** round the forward face, about as wide as a bar (187 to 202 m along the
axis, 24.5 m over the sphere; narrowed by the maintainer on 2026-11-25 from the whole forward cap), behind a thin white rim
(183 to 187 m) outside the grey collar, and **bars** 25 m wide running aft from the ring to the aft groove, white between them.
So that the bars meet the ring whole while the band turns, the skin from the ring's aft edge to the forward groove
(`band_lead`, 202 to 226 m) is the band piece's and turns with it, the forward clamps on it; the forward cap's structure and
collision under it stay the hull's (a hit there is the `face` section's), and the running lights stand on the ring.
A ship has **six or eight bars** (the *Asimov* six, as the stills). The bars are in no atlas:
the band piece is baked white and its surface entries carry `band_bars` (the sphere's radius, the span along the axis, `gap_m`, the sunken
window band the bars skip, half a bar's width, in the band's own frame; `CapitalSpec.piece_surface` adds keys to one piece's entries), and the shader draws the ship's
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
mains (120 m/s, the traffic's cruise, in 30 s), retros at half a main, 1.2 m/s2 sideways and up, 21.4 deg/s, a half turn in 10.1 s
(59.5 % of the raider carrier's, `data/capitals/handling.json`, Q414), 9 000 hull points (T03), no jump engine. `capital spawn ea_asimov` names it from the list.

**Stage 2, the docking collars (Q84).** Four collars stand on the tips of the collar's lower teeth, at 34.5 and 70.5 degrees
below the horizontal each side (`parts/ea_asimov.docking_collars`, `COLLAR_TEETH_DEG`): a lock 2.6 m in radius with a lit rim,
ahead of its tooth, facing forward. Each is a `dock` hardpoint (a new kind of `parts/capital.py`), written to
`hardpoints.json` as `docking_ports` in the small craft's form (`name`, `section`, `position`, `out`, `up`, `radius_m`):
`collar_upper_r`, `collar_upper_l`, `collar_lower_r`, `collar_lower_l`, all in the `face` section, so none turns with the band.
A hull without collars writes no `docking_ports` (its files are unchanged). They are below the spine (which stands above the
axis), so a crew shuttle backed onto one by its stern hatch lies clear: swept from its mated place out along the lane, its
collision is **29.4 m** from the rest of the hull and its stern flaps **1.8 m** from the lock's rim, 28.3 m and 0.7 m when it
is off by 0.75 m and 2 degrees of roll; shuttles on neighbouring collars are over 8 m apart (`test_ea_asimov.py`, as M10-T70
sweeps Babylon 5's bay). The game side is `ShipDock` (`docs/architecture.md` §22.12): `shipdock`, the `liner_dock` scene.

**Stage 2, the shuttle bay (Q84, Q96).** The first plan, a hall spread sideways inside the fixed forward section, could
not hold either craft: the mouth is 45 x 27 m, there were 20 m between the bowl's floor and the turning band, the crew shuttle
is 38.0 x 18.8 x 10.7 m and the Kestrel with folded wings 29.0 x 22.9 x 19.4 m. The maintainer chose **option A** (Q96): the
band's collision is a ring round a fixed core, and the hall runs straight back inside that core. Nothing changes to look at
from outside.

| | |
|---|---|
| Mouth | the hexagon in the bowl's floor, 45 x 27 m, now a frame 2 m deep (214 to 216 m) with a sill under the deck |
| Hall | 216 to 321 m (105 m deep), 110 m wide, 23.2 m high (y -31.2 to -8.0 m; Q284, first 70 x 70 m); `parts/ea_asimov.shuttle_bay`, `BAY_*` |
| Lining | the fleet's grey bay metal lit white by the bay's own lamp (no red bay lamps on a liner, Q253; `capital_bays.launch_bay(metal=True, housing=False)`), a plain dark deck (`bay_deck`: metal there mirrored the sky into the shut hall), small lamps on the roof's edges, a wall round the mouth, the visitors' cradle arm on the back wall; all on the interior layer (Q68, `capital_bays.hall_of`): `ea_asimov_interior.glb` |
| Door | a roll-up shutter 45.4 x 27.1 m across the mouth, inside its frame (`doors`: `bay_shuttle_door`); shut unless a craft passes; the lamp lights as it opens |
| Berths | three: `bay_shuttle_0` the crew shuttle's, to starboard; `bay_shuttle_1` the Kestrel's, to port; `bay_shuttle_2` the visitors', on the middle line |
| Fixed core | 68 m in radius, 226 to 331.5 m (the sphere's middle, where the band's halves meet); the band's forward half is a ring of sectors round it, the aft half solid |

**The lanes fan.** Each craft is about half the mouth wide, so two cannot pass it side by side. The ship's own two berths each have a
straight lane through the middle of the mouth's sill, the crew shuttle's 26 degrees to starboard, the Kestrel's 22 to port
(`berth_fan_deg`; `berth_run_m` 80 and 90 m from the mouth's plane back to the craft's middle). A craft backs down its lane tail first
and rests nose out. The deck stands 3.8 m above the mouth's lower edge: there the folded Kestrel, which is 19.4 m tall in a 27 m mouth,
has the same room above and below. `mouth_m` in the `bay` hardpoint is the hall's own section (the interior layer and the game's hall
volume read it); `aperture_m` and `aperture_outline` are the mouth's.

**The third berth is for visitors** (Q284; `berth_use` `visitor`): any craft that fits the mouth (the game's `BayMouthFit`) flies straight in on
the middle line at the height where the mouth's frame is farthest from it and hangs on a cradle arm, its stern 3 m off the back wall.
Every fighter and shuttle fits, from the Starfury (9 m clear) to the Sentri (3.4 m) and the folded Centauri shuttle (2.9 m); the Skylark, the Narn
transport, the Brezebel and the freighters are refused for their size. The liner's own shuttles do not reserve it.

**The band is a habitat ring.** Its collision from the forward sunken band to 331.5 m is sixteen sectors a step whose flat inner faces are
the core's sides. The hall's far corners stay over 3 m inside the ring whichever way it has turned, and its back wall is 10.5 m ahead
of the band's solid part. The core is the hull's and does not turn.

**Clearances** (`test_ea_asimov.py`; each craft's hit volumes, wings folded, swept down its lane against every collision shape of the
liner but the deck it stands on; `tools/procgen/tests/convex_gap.py` gives a lower bound of the gap, so a pass is clear by at least that
much). The tests ask for 2.5 m on an own craft's lane and 1.0 m with it 0.75 m and 2 degrees of roll off, 2.0 and 0.8 m for a
visitor, and 2 m or more between a visitor and the ship's own craft, whichever of them moves.

**In the game.** The bay is the liner's hangar (`CapitalHangar`, T17): the loadout gives it one crew shuttle and one Kestrel,
launched and recovered through the mouth as the Hyperion's are (`data/capitals/capitals.json`, `carrier_launch.hulls.ea_asimov`:
taken in 250 m out, ahead of the nose, and let go 90 m past the mouth, clear of the collar's teeth). Craft that are not the
liner's berth there through `ShipDock` (`docs/architecture.md` §22.12): the bay's hardpoint says `visitors`; the third berth is theirs, and
one of the other two is free for one only when the liner's own craft leave it room.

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
  shuttle mated and one backing in. Fly it: the New game list's "Liner docking" (`--scenario=liner_dock`), target the shuttle
  bay, hold X; hold X again to leave.
- The rework's sheets (`references/screenshots/M10-T53 ea_asimov/`): the hull beside the stills, the sunken window band, the hall.
