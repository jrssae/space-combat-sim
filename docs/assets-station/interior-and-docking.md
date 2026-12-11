# Station assets: Interior and docking

## Interior (M7-T09, refitted in M7-T20 to T05's doors and T21's arm)

The front end's backdrop (D77, Q7): the inside of Alpha wing's Cobra-bay arm (the top one), `tools/procgen/assets/b5_interior.py`
(shapes in `parts/cobra_bay.py`, paint in `styles/cobra_bay.py`), shown by `src/frontend/hangar_backdrop.gd` with the camera in
`hangar_camera.gd`. Sheet: `references/screenshots/M7-T09 interior/M7-T09_interior_look_sheet.png` (`scripts/interior_sheet.sh <out dir>`).
T09's look was approved 2026-11-13 (a darker grey deck, Alpha's livery, overhead clamps, no cradle); T20 keeps it.

**Read from the station, not hard-coded (T20).** Everything comes from the station's `hardpoints.cobra_arm`
(`station_hardpoints.cobra_arm_layout`): the six doors (20 by 14 m, the leaves from `station_props.LEAF_OUTER`, `LEAF_HALF` and `seam_line`) and their 23 m pitch, the
upper hall over them (x ±20, r 219 to the doors' plane at 236.5) and the lower hall above it (x ±40, r 206.5 to 219), where a fighter
hangs (r 227.5) and is released (r 244.5), and where the second row is staged (x -28, r 214). Hall frame: +y up toward the drum's
axis, z along the arm with the head (bow) at -z, origin on the floor in the middle of the upper hall; `to_arm` turns it half a turn
about z onto the arm (x flips: the second row, at arm x -28, is at hall x +28). Without a `lower_hall` the hangar is one level.
T04's seven-door names (`COBRA_DOORS`, `DOOR_HALF`, `DOOR_ROW`, `door_centres`) are gone from `parts/station.py`.

**What drove each choice** (references in `references/`, inspiration only, never traced):

| Choice | Reference |
|---|---|
| Dark, grimy, low-key hall; red and white lamps among the gantries; a dark grey floor, the red kept on the lamps and machinery | 1, the show's Cobra-bay capture (most weight); the maintainer |
| Every fighter held from above by its own clamp: the racked six by clamp arms off the upper hall's walls gripping their upper pods from outboard (the rack's middle open, T21); the second row each on a crane trolley under a bridge across the lower hall, which carries it across and down onto its rack | 1 (overhead machinery and clamp arms holding the fighters); 2 (red and white clamp cranes); T05/T21's hardpoints (the second row's path) |
| Hazard striping on the door coamings, the bays' sills, the ledges' edges; a hazard band along each door's sawtooth seam | 1; 2; T05's door faces |
| Orange canisters with yellow and dark bands on the ledges | 1 |
| A red portal with cut corners round both halls at each launch position; big red bay numbers 1 to 6 on the lower hall's walls | 2 (a suggestion) |
| Yellow railings on the catwalks and along the ledges, ladders, yellow lattice on the columns under the ledges | 2 (a suggestion) |
| "01" to "06" plates on the cranes' bridges | 3, the fan diorama's "01" (a suggestion); its cradle is left out, the show holds them from above |
| Machinery walls with pink-lit panels; the bay's warm orange glow round the closed leaves | `references/docking bay references/`, `cobra bay doors lit show capture.jpg` |
| Pressure doors with toothed leaves at both ends, a lit launch-control booth over each | `docking bay references/6 inner airlock toothed doors.png` |

**The fighters** (`fighters` in the manifest, for T08's launch steps and M8's squadron launch): twelve real `starfury_aurora`
instances in Alpha wing's livery, numbered 1 to 12. Wave 1: one over each door (hall x 0, y 9). Wave 2: the second row in the lower
hall (x 28, y 22.5), launching 10 s later. Each has an `id` (`alpha_<door>_<wave>`), `wing`, `door` (1 at the arm's head), `wave`,
`bay` (`cobra_bay_alpha_<door>`), `number`, where it hangs (nose to -z, back to the axis) and its `release` 8 m below its door;
wave 2 also its `staging_path` (across at its height, then down onto the rack). All points also in the arm's frame (`*_arm`);
the tests check them against T05's `cobra_bay_alpha_*` hardpoints. `launch` gives the wing, doors, waves, gap and the rows' places.

**Pieces and budgets.** `bay` (one launch position, about 3 600 triangles, drawn six times), `ends` (both end walls and the hall's
ends between them and the row, about 1 200), `signs` (288): about 5 000 triangles in the asset, about 23 000 drawn. Faces nobody
inside can see are dropped before packing. Atlases: bay 2 048 px, ends 2 048 px, signs 1 024 px, plus the station's detail tile
(8 m, 1 024 px). The bake takes about 50 s and 2.5 GB.

**Paint: metal, not plastic** (D72; `metal_finish` as the station and the raider), unchanged since T09's approval:

| Role | Capture sRGB | Metallic | Roughness | Where |
|---|---|---|---|---|
| deck | #48484A | 0.70 | 0.48 | floors, ledges, catwalks, the leaves' inner faces |
| wall | #6E6A66 | 0.55 | 0.42 | walls, cabinets, the number panels |
| frame | #9A9998 | 0.50 | 0.40 | columns, beams, the bridges, the booths, clamp links |
| recess | #2E2D2B | 0.50 | 0.66 | wells, the ceiling, vents |
| trim | #915555 | 0.45 | 0.46 | the portals, trolleys, clamp arms and heads, a red pipe run |
| hatch | #CAA75F | 0.45 | 0.50 | coamings, sills, ledge edges, railings, ladders, lattice |
| door | #7A4A3A | 0.55 | 0.44 | the leaves' slats, the end doors |
| canister | #C2662E | 0.45 | 0.48 | the canisters |
| machinery (bare steel #8E8B87) | #5A5856 | 0.90 | 0.30 | pipes, rails, the doors' slide rails and drives, lamp stalks |
| rubber | #1E1E1E | 0.00 | 0.85 | the clamps' pads |

Glows: bay light (#FFA860, 3.0), red lamp (#FF3A2A, 3.0), work light (#FFE2B8, 6.0), pink panel (#FF8C9A, 1.4), the booths' windows
(warm, 2.0).

**Lights** (8-light budget, `LightPicker`): six white work lamps (#FFE2B8, energy 9, range 30 m), one per bay, each hung from the
ceiling between the racked fighter and the second row (hall x 9.8, y 20.5), 9.5 m along the hall from its door so the second row's
crossing misses it, so it lights both rows; six emitters for the rig's seven omni slots, none ever swaps. The key light is a faint,
slightly red fill from above (colour 1.0, 0.66, 0.6, energy 0.1). Everything else is emissive.

**The camera**: a dolly in the upper hall beside the racks on the far side from the second row (x -12.65, y 7.5), looking toward
the arm's head, from the root end (z 69) to 14 m short of rack 1 (z -43.5) and back in 240 s (under 1.5 m/s), with a 0.6 m bob and a
3 degree sway; the racks and the second row sit right of the menu. The look sheets' fixed views are in the manifest
(`camera.views`): `wide` (from high at the root end), `close` (rack 3), `rack` (the six racks from the catwalks' height), `second`
(the second row, from beside it); `backdrop <view>` shows them.

**Cost on the RX 6950 XT** (1920x1080, Forward+, sheet run): 19 to 21 draw calls with the menu, 6 to 8 without; 85 000 to 263 000
triangles drawn (the twelve Starfuries are most of it); steady 640 to 1 460 fps uncapped; the card's VRAM +234 MB with the front
end and its hangar loaded (Godot's own count 372 MB).

## Near field and hardpoints (M7-T05)

Phase A (the main docking bay, the grid's plinths and the hardpoints) approved by the maintainer on 2026-11-13; phase B added the
cargo bay (zero-gravity), the six-door launch strips with their halls, the command section's detail and the toned-down red.
Generator version 3.

### The main docking bay (in the drum)

Superseded by M7-T25 (below, "The main docking bay to the STL"): T05's build, kept here for the record.

`parts/station_detail.py` (`main_docking_bay`, the drum's `aperture` shape: it turns with the drum; the outer toothed ring is frame).
References in `references/docking bay references/`, inspiration only. Station frame, z aft from the bow tip:
- A plate across the sphere's front opening at z 478 (r 126) with 24 sawtooth teeth round its rim (r 112 to 124, 5 m proud; none
  under the housing or the bar).
- The cross housing: arms x 70 to 128, y ±30, front z 460, ribbed; the bar up (x ±16 to y 124, z 466) and down (x ±28 to y -122,
  z 462) carrying the lower hatch.
- The central block (x ±70, y ±56, front z 450, olive grey `bay_frame` #8A8770): slatted grilles above, below and beside the mouth,
  four marked panels at its corners.
- The mouth: a stepped cross (half sizes 58 x 28, 40 x 36, 26 x 44), three frames each stepping in 3 m and back 6 m (red lamps on
  their steps, pink panels at the outer sides); the tunnel from z 468 to the inner airlock at z 640, ringed by six frames (z 490 to
  610, 2 m in, 3 m deep) with machinery between them.
- The inner airlock at z 640: two doors closed on a trapezoid sawtooth (10 m teeth every 22 m, a 2.4 m gap), ribbed, a dark wall
  at z 646 through the seam.
- **Toned down (phase B):** every surface dark machinery (`bay_wall`, no glow); red only on a 0.8 m strip round each frame's inner
  edge, the frames' inner faces, the lamps and the airlock's seam, brightest at the mouth (`bay_red_0` 1.6) and dimmer inward
  (`bay_red_5` 0.65); the pink panels 0.8; the doors' faces 0.08. T18 adds the real red lights and keeps the sun out of the tunnel
  (no light casts shadows, so a sun ahead lights the tunnel's depths; the sheet's inside views light from astern).
- Clear passage: **94 x 34 m** about the axis (the cross's middle 30 m wide is 66 m tall): the small civilians; the Saturns stay out.

### The cargo bay (zero-gravity, on the spine between the forks)

Q8 as refined: Saturn freighters never enter; their pods fly in by themselves (no loader ships). Read off the STL (a stepped
square recess at the forks' root, facing down the slot) and the Mallacore render (a lit machinery compartment there); the look from
the maintainer's show capture (`references/zero g cargo bay references/`; its arms, toothed rings and canisters belong to a loader
ship and are not built). An open box cut into the spine's front where the slot ends, open ahead (down the slot) and above:
- Inside x ±30, floor y 322, from z 420 to 490 (70 m deep: a whole pod, 43 m, with room); the spine starts again at its back.
- A thick rim (`bay_frame`, 8 m wide, 4 m over the spine's top) round the open sides, with greebles along its beams; stepped
  machinery on the floor (dark blocks in tiers to 4 m, a red strip on each block's front edge, pink and red lamps), ribs up the walls
  with red edges, red lamps on the back wall.
- Sized to the Saturn pods (31.1 x 17.2 x 43.0 m, `parts/saturn.py`): 60 m across the inside, a pod square-on clears 14 m a side;
  the room over the machinery is 56 x 42 m to the spine's top and open above. The slot (x ±45 to ±50) takes it all.

### The Cobra bays: six launch doors an arm

The maintainer's untextured arm model: six doors in a framed strip on the root section, each one Starfury. `parts/station.py`
(`LAUNCH_*`, `launch_deck`):
- **Doors:** 20 m across the arm by 14 m along it (a Starfury, 15.4 m across its claws and 9.8 m long, its span across, clears
  2.3 m and 2.1 m), sunk 4 m into the deck at r 239, at a 19 m pitch from z 1 016 to 1 130 (just aft of the ribbed neck), their
  middles at x 18 on the top arm (the strip toward its starboard edge, as the model has it). A darker framed strip round the
  row, a red border round each door, a lit strip along each door's edges, a clamp beside each.
- **The launch hall** under the strip: x -16 to 34, z 1 010 to 1 136, from the doors' plane (r 239) in to its ceiling (r 209),
  dark inside. Over each door a gantry (near-only prop): a beam across the hall, the rack's drop arm and red clamp head 11 to 13 m
  in from the doors, work lamps, and a staging clamp over the **second row**: twelve Starfuries an arm, six on the racks and six
  staged 22 m to port of them under the deck (no open door shows them), each crossing onto its rack once the first wave has dropped.
- **The doors are props:** two leaves a door (`door_leaf_<n>_<r|l>`, one kind each so each carries its half of the number), each
  its own instance so a launch slides it back under the deck (M8-T02, below; M7 swung it on a hinge); drawn as far as the hull (30 km), since the hull has no
  painted door under them now. Their faces on the prop atlas at 3.1 cm a texel (slats, the bay's light between them, rivets, the
  hazard band, the number). The sheet's `open_door` view slides door 3's leaves open (`_open_door` in `scripts/station_sheet_node.gd`).
- **M7-T09's hangar** read T04's seven 64 x 28 m doors until **T20** refitted it to these doors from `hardpoints.cobra_arm`
  and dropped the old names (`COBRA_DOORS`, `DOOR_HALF`, `DOOR_ROW`, `door_centres`).
- **Sawtooth doors (M8-T02, roadmap M7-4).** The maintainer chose option B from the look sheet
  (`references/screenshots/M8-T02 sawtooth doors/M8-T02_sawtooth_doors_sheet.png` and `..._ripple_sheet.png`; `SHEET_VIEWS=t02`):
  the two leaves meet on a seam of trapezoid teeth along the arm, as the main docking bay's inner doors do (`station_props.seam_line`:
  `TOOTH_PERIOD` 4.4 m, `TOOTH_DEPTH` 2.2 m, flat tips 1.2 m; three teeth on the starboard leaf, two and two halves on the other),
  and slide apart across the arm, `LEAF_TRAVEL` 11.3 m each, under the deck beside the well (the upper hall is 20 m to each side),
  so an open door shows no leaf: the teeth end 0.2 m inside the well's wall. Each leaf is a toothed plate 0.5 m thick from the seam
  to x 9.6; its face (the prop atlas's cell) has the six grated slats, the lit edge and the hazard band following the teeth, the
  number across both. The leaves have no collision (they never had): the well's walls and the hall are the hull's. Inside
  (`b5_interior`, `parts/cobra_bay.py`): the same seam with a lit gap, the hazard band along it, and in place of M7's hinge pipes
  and rams two slide rails across each leaf with a drive where each runs into the well's side. Tests: `test_station_sealed` (the
  leaves cover the door once, no line of sight out of a hall when shut, out of the well when open), `test_station_hardpoints`,
  `test_b5_interior`.
- **Wings** (the maintainer, 2026-11-13), seen from the bow: Alpha top (0 degrees), Beta starboard (90), Delta bottom (180), Zeta
  port (270); each arm is one wing and launches in two waves of six.

### The command section (Q2: from 50 m)

- **Windows:** crisp panels (`window_panel`, a frame prop on `spine_sphere`, the frame's own small atlas at 3.1 cm a texel) over the
  spine's flanks where the hull paints its windows, seven runs a side between z 700 and 1 300: panes 5.6 x 3 m with frames and
  mullions, 62 % lit warm. Near only; the hull's painted rows beyond.
- **Compartments:** three open machinery compartments on the bow spine's top (z 610, 780, 905): a rim round a dark floor, tanks,
  a coil housing, a red lamp.
- **Serrated forks:** sawtooth teeth (5 m) every 14 m along each fork's outer lower edge.

### The defense grid's plinths

D75's 23 positions exactly. Each gets a 16-sided plinth along its up (light turret r 5 m, heavy cannon 9, interceptor 6.5), its face
0.4 m over the pivot, reaching 6 m below. Where the T04 hull buried a mount it was flattened under it (kept, the maintainer): the
arm's head lowered at the fork (L1 to L8 on the prongs), the bow spine flat at y 375 from z 500 to 530 (H1, H2), a spine row at z
2 650 at y 537 (L10, I7), the spine over the hub at y 472 (L12, I9).

### Hardpoints

`parts/station_hardpoints.py`, the manifest's `hardpoints`; Godot reads them with `StationHardpoints` (`src/world/`). Each entry in
its `body`'s frame: `drum` (the drum node, on its axis at the pivot, turning with it) or `frame` (the asset's frame); no axis flips.

| Section | Count | Fields |
|---|---|---|
| `cobra_bays` | 24: `cobra_bay_alpha_1` to `_6` (top arm, door 1 at the bow), then `beta` (starboard), `delta` (bottom), `zeta` (port) | `wing`, `arm`, `door_number`, `door` (r 239), `door_half_m` [10, 7], `normal` (radially out), `across`, `leaves` (each leaf's `slide` direction, `travel_m` 11.3 and `reach_m` 1.1: M8-T02), `rail_start` (where the fighter hangs, r 230), `rail_end` (the door), `release` (r 247), `release_direction`, `surface_velocity` (w x r, 36.6 m/s), `forward` (bow), `up` (toward the axis), `staging` (the second row's fighter), `staging_path` (up 3 m, across, down onto the rack) |
| `cobra_arm` | 1 | the doors' layout on an arm standing on top (for T20): `door_floor_r`, `door_depth_m`, `door_half_m`, `pitch_m` 19, `row_z`, `strip_x`, `centres`, `hall`, `hang_r`, `release_r`, `staging_x`, `arms` (each `name`, `wing`, `angle_deg`, `bow_view_deg`, `bays`) |
| `main_docking_bay` | 1 (drum) | `main_docking_bay_approach` (1 500 and 300 m ahead), `_path` (to the mouth and the void's back wall), `_mouth` (z 480.4), `_doors` (z 552.4), `_doors_open_m` 21, `_airlock` (the black void's back wall, z 740), `_clear_half_m` [36.6, 15.0], `_opening` (the mouth's clear outline), `_void_half_m` [42, 22]; `spin_axis`, `spin_rad_s` 0.148, `pivot` (a ship flying in matches the drum's roll; the same as `pieces.drum`). M7-T25 |
| `cargo_bay` | 1 (frame) | `cargo_bay_approach` (to the hold), `_hold` (z -700, y 346: on the slot's line, 346 m off the main bay's axis), `_hold_forward`, `_release` (z -640), `_path` (down the slot into the bay), `_entry` (45 m in), `_clear_min`, `_clear_max` |
| `grid_mounts` | 23 (L1 to L12, H1, H2, I1 to I9) | `kind`, `position` (pivot), `up` (D75's, normalised) |
| `launch_clearance` | 1 | `blocked_sectors_deg` [[56.5, 124]], `clear_distance_m` 240 (M7-T22), `margin_deg` 10, `ship_clearance_m` 2, `angle` (how an arm's angle and the drum's turn give a door's angle) |
| `lights` | 187 (M7-T18): 15 `beacon` (`blink`, `blink_period_s`, `blink_on_s`), 60 `nav`, 24 `bay`, 8 `main_docking_bay` (2 down the mouth, lit in the game by `BayLights`; 6 entrance lamps round it on the block's face, M7-T25), 6 `cargo_bay` (2 in the compartment, 4 at its mouth), 74 `flood` | `position`, `colour`; a drawn light `marker` (`radius_m`, `rgb`); a flood `direction`, `outer_deg`, `inner_deg`, `range_m`, `rgb`, `energy` |
| `tour_points` | 8: bow, main_docking_bay, cargo_bay, cobra_arm (drum), grid_tower, drum, vanes, reactor | `position`, `look_at`, `direction` |
| `damage_sections` | 11 | `sections` (T19's render sections, each once), `aabb_min`, `aabb_max` |

### Launch clearance (M7-T08's rule)

A Starfury does not launch while its arm points at the stationary frame. `launch_clearance` gives the arm angles (its outward
normal about the drum's axis, from +x toward +y in the frame's coordinates: the arm's `cobra_arm.arms[].angle_deg` plus the drum's
turn) at which a Starfury's box (15.4 x 9.8 m, its span across the arm) dropping radially out of any of the six doors would pass
within 2 m of the frame's collision shapes within 250 m: **68.5 to 116.5 degrees**, widened by 10 degrees each side to
**58.5 to 126.5** (one sector: the dorsal spine and its hanging box over the drum; nothing else of the frame stands over the strip's
z). The top arm at rest (90 degrees) is blocked; with the drum turning at 0.148 rad/s (8.5 degrees a second) an arm spends 8 s of
its 42 s turn in the sector.
- **The clear distance, 250 m:** the frame's farthest part over the door strip (the spine's top and the observation dome, r 462 to
  465) is 226 m out from the doors' plane, so a drop path clear for 250 m is clear for good; nothing of the frame reaches farther
  out at those z.
- **The margin, 10 degrees:** 1.2 s of the drum's turn, the time from the rack through the release point while the arm keeps turning.

### Collision

Budget raised to **192 shapes a piece** (T03's default 128): the bays' openings take pieces round each one that a merge would close
(`station_collision.KEEP` never merges them). Drum 179, frame 134, no merge.
- Main docking bay: the sphere from the plate to the airlock as four pieces about the clear passage, the block round the mouth the
  same way, the housing and the bar as boxes. Tested: nothing within 0.3 m of the passage from 60 m ahead to the airlock.
- Cobra arms: the hatch round the hall (floor, the solid round it, the deck in pieces between the doors, the taper). Tested: a
  Starfury's box drops from its rack out through its door, and the second row crosses onto the racks, without a contact.
- Cargo bay: the spine's front round the open box (under the floor and machinery, beside it, the rim's posts and sill). Tested: a
  pod square-on flies from the release point down the slot to the entry point without a contact, in collision and on the hull.

### Cost and sheets

Measured on the RX 6950 XT (Forward+, X11, fullscreen 6 144 x 3 456, 150 frames settled; see the Done notes for each view). Sheets
(H), `references/screenshots/M7-T05 near field/`: `M7-T05_main_docking_bay_sheet.png` (beside the six references),
`M7-T05_cargo_bay_sheet.png` (beside the show capture), `M7-T05_detail_strip_50m.png` (the new door strip beside the arm model, a
door swung open onto its hall, the windows, a compartment, both bays at 50 m), `M7-T05_hardpoint_markers_sheet.png` (every hardpoint
as a ball by kind). View sets `t05`, `cargo`, `strip` and `markers` in `scripts/station_sheet_views.gd`.

## The main docking bay to the STL (M7-T25)

The maintainer (2026-11-14): the T05 bay "doesn't look close enough to the show"; shape from the STL, look from the show, the
entrance "about 80 m wide". Phase 1 measured the STL's bay (`references/screenshots/M7-T25 docking bay/M7-T25_phase1_sheet.png`):
its mouth is 45 x 20 m and 40.5 m deep at the 8 km scale, in a frame block 95 x 51 m. **The maintainer chose (2026-11-14) an 80 m
mouth: the frame block and the mouth, and what stands on the block, scaled by 80/45 (1.778) about the axis and the block's face;
the toothed ring and the cross housing at the STL's size.** Why: T10's inbound civilians must fit (the STL's mouth takes none of
them). `parts/station_detail.py` (`main_docking_bay`, turning with the drum), `parts/station.py` (the ring, the disc, the pylon):

- **Frame block:** the STL's octagon scaled, 168.9 x 90.7 m (corners at x 84.4, y 23.8 and x 55.6, y 45.3), its face at z 480.4
  flush with the housing's, a raised rim (2.8 m, 0.9 m proud), olive `bay_frame`. On it, scaled from the STL: twelve slats over and
  under the mouth, three short grilles each side of it, four marked panels at its corners, a notch with a red lamp at its top and
  bottom, six red entrance lamps round the mouth (T18 lights them: the `main_docking_bay_entrance_*` hardpoints).
- **Mouth:** the STL's clear outline scaled: a band 73.2 x 16.7 m (its ends pointed) across a core 45.5 x 30.0 m (its sides
  sloping in to 39.8 m at the top). Straight back 72 m to the inner doors at z 552.4: a 3 m lip on the outline, then walls set back
  2 m with two ribs round them between each pair of frames, five frames standing in to the outline (2.5 m deep, every 12.5 m from
  z 492.4), machinery on the set-back roof and floor.
- **The show's look (the maintainer, 2026-11-14): metallic grey lit red.** Everything in the mouth is `bay_tunnel` (#A8AAAE taken as
  the metal's own colour, metallic 0.7, roughness 0.32, panelled, a faint red tint 0.04 for range); nothing glows but its small
  lamps (no red strips, no lit frames, no pink bands: "the red comes from lighting falling on the grey metal"). The red is two
  lamps down the mouth (`BayLights`: the `main_docking_bay_red_1` and `_2` lights, z 499.9 and 537.4 on the axis, red, energy 3.5,
  range 55 m) entering `LightRig`'s competition for its 7 omni slots like any emitter, so they cost no draw call of their own.
- **Fans:** the STL's two fan-shaped grille housings beside the block, scaled: lofted through four sections from x 65.8 (13 m half
  high, front z 471.5) to x 102.5 (8.9 m, z 424), their sloping faces striped with dark slats; two rails from the mouth's side.
- **Cross housing (STL size):** the bar across, y +-13.25, face z 480.4, to x 102.5; the bars up and down from the block's top,
  36.6 m wide there to 29.2 m at their ends (y +-102.3), their faces sloping back from z 488.5 to 492, boxes along their sides; the
  lower hatch on the bar below. Posts beside the bar across near its ends.
- **Toothed ring (frame, STL size):** section (z, r) 108.5 at the back to 114 at the face (z 474.8), the face to r 122.5, the outer
  bevel to r 138 at z 497.6, back face z 513; 30 teeth (2.4 degrees, r 118 to 127.7) standing to z 469. The pylon holding it is
  the STL's slim fin (x +-4.25, z 506 to 515).
- **Disc and sphere front (drum):** the bowl round the block at z 513.2 (r 44 to 59.5), the cone to r 103.4 (z 504.9 to 510.5),
  then behind the ring a flat face at z 520.9 out to the neck (r 157), flaring into the sphere (r 178 at z 586). The ring's bore and
  the drum's front (everything ahead of the ring's back reaches at most r 103.4: `station.DRUM_FRONT_R`) are 5 m apart, the
  station's turning clearance (the STL's ring and disc meet; its housing reaches the ring: built 5 m short).
- **Inner doors** (`station_props.airlock_leaf`, two prop instances in the `aperture` section, interior): leaves of the tunnel's
  grey metal across the doorway (the prop atlas's last cell, `_plating_cell`, painted as the walls' atlas paints `bay_tunnel`, with
  the piece's detail tile laid over them as over the walls: `PropKind.world_detail`), closed on a sawtooth seam (teeth 10 m high
  every 20.5 m, a 0.3 m gap), sliding up and down 21 m into the slab between the mouth's back wall and the void's front wall. The
  game opens them (`StationAirlock`).
- **The shared detail tile** (`core/detail_layer.py`, the whole station's and the hangar's near plating): the Earth Alliance ships'
  mosaic, varied in both directions (the tile cut up to 12 times, each piece across its longer side at 30 to 70 %, down to plates of
  0.8 to 3.2 m), replacing the 4 m fields split twice that read as brickwork (the maintainer, 2026-11-14).
- **Black void:** behind the doors' slab (z 554.4), x +-42, y +-22, back wall z 740: unlit `bay_void` (#020202, no glow, no lights),
  sealed, interior layer. The longest tunnel hull lies wholly behind the doors at the lane's end (145 m short of the back wall), with
  40 m and more before the wall for a hull that brakes late.
- **In play:** a docking ship asks the doors open when its nose is 400 m out (`data/station/airlock.json`: open 3 s, close 2 s),
  flies the inner leg at 20 m/s from the approach's far point, lets them go once its tail is 3 m past their plane, and leaves the
  world once they have shut; undocking is the same backwards (it waits in the void until they stand open). Console `airlock`.
- **Fit (tests):** every tunnel hull's collision shapes seen from ahead, lying square (the lane aligns its top to the drum's),
  clear the mouth's outline by at least 2 m: Skylark 6.0 m, Narn transport 4.5 m, Brezebel 2.0 m (its fins); docked in flight
  within 0.1 m of the axis, no contact.
- **The check** (`parts/station_fidelity.py`, `tools/refview/sections.py`): the STL's bow is overlapping shells with mixed winding
  (the nonzero fill calls its mouth solid), so the bay is compared as the bow sees it (**relief** planes: solid where the first
  surface looking aft lies before the plane), against the STL **locally scaled** as the maintainer signed (`scaled_reference`:
  triangles cut at the scaled region's edges, the block and mouth to behind the STL's door, and the fans and rails in front of the
  housing, scaled; the rest as it is). No exemption.

| Plane (relief) | Window | T05 build | M7-T25 |
|---|---|---|---|
| z 455 / 472 / 478 (fans, teeth, ring face) | x, y +-140 | 0.00, 0.09, 0.24 | **0.925, 0.929, 0.907** |
| z 483 / 494 / 508 (block, housing, bars, ring, disc) | x, y +-140 | 0.42, 0.42, 0.62 | **0.926, 0.919, 0.931** |
| mouth z 500 / 530 / 550 | x +-90, y +-50 | 0.63, 0.77, 0.77 | **0.981, 0.993, 0.992** |

- **Collision:** the block round the mouth as ten pieces to the doors' slab (those beside the mouth reaching over the housing), the
  disc and sphere round the void as four pieces in two runs to its back wall, the bars and fans riding them: drum 188 shapes (no
  merge; budget 192), frame unchanged in count. Tested: nothing within 0.3 m of the mouth's outline from 60 m ahead to the void's
  back wall, nor of the void, the wall closed behind.
- **Cost of the look** (RX 6950 XT, Forward+, X11 fullscreen 6 144 x 3 456, before and after; `SHEET_VIEWS=t25tunnel`): draw calls
  unchanged (239, 242, 245, 245, 201 for the mouth outside, the approach, mid-tunnel, the doors, looking out); triangles +7 k (the
  ribs); Godot's VRAM 1 891.7 to 1 891.9 MB; GPU 6.77 to 7.05, 6.26 to 6.43, 6.05 to 5.98, 5.48 to 6.37, 4.20 to 4.28 ms. Sheet:
  `references/screenshots/T25 red-lit tunnel/T25_red_lit_tunnel_sheet.png`.
- **Generator 4.** Sheet (H): `references/screenshots/M7-T25 docking bay/M7-T25_final_sheet.png` (each plane's overlay with its
  IoU before and after, the GPU views beside the six show captures, the docking and undocking sequence on the GPU); views
  `SHEET_VIEWS=t25` and `t25seq` (live) in `scripts/station_sheet_views.gd`. GPU, RX 6950 XT, Forward+, X11 fullscreen 6 144 x 3 456: the bay bow on
  229 draw calls, 343 k triangles, 3.0 ms GPU; the mouth close 188 draw calls, 4.6 ms.

## The cargo bay in red-lit grey metal (M7-T32)

The maintainer, after approving T25's tunnel: the same surfaces on the cargo bay. Its shape is T21's (above), unchanged.
- **Lining:** `station_detail.lined` gives the spine's faces inside the bay (the faces the game draws out of the sun,
  `station_layouts.frame_interior`: the throat's and the compartment's walls, roof and floor, and the back wall) T25's `bay_tunnel`
  (grey metal, metallic 0.7, roughness 0.32, panelled, a faint red tint 0.04), the shared mosaic tile over it; the spine outside keeps
  its paint. The throat has no doors (open for the pods).
- **Dressing:** the floor's machinery blocks and the ribs up the walls in `bay_tunnel` and `machinery`; the red strips on them and
  the pink lamps removed (no self-lit strips or bands); the small red lamps on the back wall and under the roof kept; the frame
  round the throat's mouth stays `bay_frame`.
- **Lamps:** `BayLights` lights the `cargo_bay_red_1` and `_2` lights (z 452 and 478, on the pods' path) as well as the docking bay's
  two, all four through `LightRig`'s slots; the bays are about 340 m apart, so only the near bay's pair win slots.
- **Sections** unchanged: z 430 0.959, z 465 0.956, top 1.000 (side exempt, T21). **Cost:** draw calls unchanged (236, 254, 196),
  triangles -4.5 k, Godot's VRAM 1 891.9 to 1 891.8 MB; GPU 6.95 to 4.38, 6.20 to 4.47, 5.42 to 4.41 ms (within run-to-run noise).
- **Sheet (H):** `references/screenshots/T32 cargo bay red-lit/T32_cargo_bay_red_lit_sheet.png` (`SHEET_VIEWS=t32`).
