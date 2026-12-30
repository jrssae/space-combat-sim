# Station assets: Interior and docking

## Interior: the menu's backdrop (Q182)

One of the main menu's views (the other, the station flyby, needs no asset of its own) is the reference station's own Cobra hall under the top arm (`babylon5_station_ref`'s drum props,
`tools/procgen/parts/station_ref_cobra_hall.py`), with Alpha wing's twelve real `starfury_aurora` hung from its launch carriages,
shown by `src/frontend/hangar_backdrop.gd` with the camera's loop in `hangar_camera.gd` (architecture §20.8). M7's separate
hangar asset (`b5_interior` with its `cobra_bay` parts and style, and its look sheet script) was removed when the menu
moved to the new hall; the Starfury's pod envelope it defined lives on as `starfury_aurora_spec.FURY_POD`. Its approved look and
references are in the git history before the removal and in `references/screenshots/M7-T09 interior/`.

## Hardpoints

`parts/station_ref_points.py`, the manifest's `hardpoints`; Godot reads them with `StationHardpoints` (`src/world/`). Each entry in
its `body`'s frame: `drum` (the drum node, on its axis at the pivot, turning with it) or `frame` (the asset's frame); no axis flips.
The bays as built are in architecture §20.2.

| Section | Count | Fields |
|---|---|---|
| `cobra_bays` | 24: `cobra_bay_alpha_1` to `_6` (top arm, door 1 at the bow), then `beta` (starboard), `delta` (bottom), `zeta` (port) | `wing`, `arm`, `door_number`, `door`, `door_half_m`, `normal` (radially out), `across`, `leaves` (each leaf's `slide` direction, `travel_m`, `reach_m`), `rail_start` (where the fighter hangs), `rail_end` (the door), `release`, `release_direction`, `surface_velocity` (w x r), `forward` (bow), `up` (toward the axis), `staging` (the second wave's slot), `staging_path`, `conveyor` |
| `cobra_arm` | 1 | the doors' layout on an arm standing on top: radii, half sizes, pitch, `centres`, `hall`, `section`, the launch arm's bearing and jaws, and `arms` (each `name`, `wing`, `angle_deg`, `bow_view_deg`, `bays`) |
| `main_docking_bay` | 1 (drum) | `main_docking_bay_approach` (1 500 and 300 m ahead), `_path`, `_mouth`, `_doors`, `_doors_open_m`, `_airlock` (the lane's end), `_clear_half_m`, `_opening` (the mouth's clear outline), `_void_half_m`; `up` and `across` (the opening's, turned 45 degrees); `spin_axis`, `spin_rad_s`, `pivot` (a ship flying in matches the drum's roll) |
| `cargo_bay` | 1 (frame) | `cargo_bay_approach`, `_hold` (700 m ahead of the bow tip), `_hold_forward`, `_release`, `_path`, `_entry`, `_clear_min`, `_clear_max`, `_doors`, `_doors_open_m`, `_doors_across` |
| `launch_clearance` | 1 | `blocked_sectors_deg`, `clear_distance_m`, `margin_deg` 10, `ship_clearance_m` 2, `angle` (how an arm's angle and the drum's turn give a door's angle): the arm angles at which a Starfury dropping out of a door would pass within 2 m of the frame, widened by 1.2 s of the drum's turn each side |
| `lights` | those of `parts/station_carried.py`, then `parts/station_ref_lights.py`'s | `position`, `colour`; a drawn light `marker` (`radius_m`, `rgb`); a flood `direction`, `outer_deg`, `inner_deg`, `range_m`, `rgb`, `energy` |
| `tour_points` | 8: bow, main_docking_bay, cargo_bay, cobra_arm (drum), grid_tower, drum, vanes, reactor | `position`, `look_at`, `direction` |
| `damage_sections` | 11 | `sections` (the render sections, each once), `aabb_min`, `aabb_max` |

The defense grid's mounts are game data (`data/station/grid_mounts.json`), not the manifest's.

**Wings** (the maintainer, 2026-11-13), seen from the bow: Alpha top (0 degrees), Beta starboard (90), Delta bottom (180), Zeta
port (270); each arm is one wing and launches in two waves of six.

How the removed 8 km station's bays were built: [history](../history/assets-station-8km.md).
