# The defense grid's deployable turrets (M10-T150)

Part of [Babylon 5 station assets](../assets-station.md). Four original models built from primitives after written notes on the
show's station guns (the stills are local references, not in the repo): each is a bay with a cover, a carriage that brings the gun
out of it, and a gun head that turns and lifts. The reference Babylon 5's 17 grid mounts wear them
(`data/station/grid_mounts.json`, Q164; [architecture §20.3](../architecture/station/defense-and-navigation.md)).

## The kit (`tools/procgen/parts/grid_turret_kit.py`)

- **Frame:** the mount's. +Y up (the head turns about it), barrels along -Z at rest, +X to the right, origin where the hull's skin
  meets the bay. A bay in a wall opens toward -Z with its floor at y = 0; a bay in a deck opens toward +Y and lies below y = 0.
- **Rig:** a `Rig` is a list of `Node`s (parents first), each with its meshes, its origin and a motion: `slide`, `hinge` or
  `scale`, each over a share `t` of the deployment, eased. Three names are the mount's own: `carriage`, `yaw` and `pitch` (its
  origin the trunnion). `build_rig` writes one textured mesh, one cut per node on the same maps, the fallback OBJ and the manifest,
  whose `turret` entry lists `rig` (the nodes), `heads`, `trunnion`, `pitch_muzzles` (in firing order), `volley`, `lenses`,
  `muzzle_radius_m`, `deploy_s`, `park_elevation_deg`, `unpark_at`, `traverse_deg`, `arc_deg` and each model's `bay`.
  `TurretRig` (`src/combat/turret_rig.gd`) reads it. `posed(rig, deploy, elevation, azimuth)` gives the meshes as the game
  poses them, for checks and sheets.
- **Size:** a generator's own numbers are its drawing's. Its `rig()` hands the finished rig to `sized`, which builds it
  `SIZE` = 2 times larger (meshes, places, travel, painted marks and panels alike), so every length below and in the manifest
  is the built turret's. The drawings read too small on the station beside a destroyer's batteries.
- **Maps:** one 2 048 px atlas a model (texel 0.11 to 0.12 m), the station's paint at the turret's own panel size
  (`fine_style`), hazard stripes and stencils from the kit's `hazard_stripes`, `hazard_frame` and `Marking`s.
- **"Left"** is as the stills show a turret from in front: the mount's +x.

## The four models

Span x height x depth is the whole mesh, deployed and at rest. Build: `python3 -m tools.procgen build <id> --out assets/generated`.

| Asset | Bay | Built size (m) | Moving nodes | Barrels | Deploys in |
|---|---|---|---|---|---|
| `grid_small_turret` | casemate, mouth in front, 44 x 18 x 26 inside | 48 x 29.2 x 42 | `shutter_1` to `_3` rise into the header; `carriage` (sled, two pedestals) slides 23 m, its heads 5 m clear of the mouth | two heads of four (2 x 2), reach 14 m; each head is its own gun (a split twin, Q168) and fires its left pair, then its right | 2.4 s |
| `grid_rapid_gun` | casemate behind the "H1" hatch, 32 x 21 x 52 inside, hull face at z 15 | 36 x 30.4 x 107 | `hatch_left`, `hatch_right` (flush with the skin) slide 15.8 m apart into pockets in the bay's side walls; `sled` (tongue and rails) slides 24.2 m and `carriage` 58 m out past the face; `fan` of armor plates flares behind the breech | four in a square on a 41 m gun, one a shot: top left, top right, bottom right, bottom left | 3.0 s |
| `grid_interceptor_turret` | deck bay, mouth on top, 30 x 33 x 22 inside | 42 x 52 x 34 (35 m of it below the deck) | `hatch_left`, `hatch_right` fold 90 degrees down into the bay; `carriage` (platform on a lattice) rises 22.2 m; the barrels stand parked straight up until 0.7 of the way | four emitters with a lens each, reach 12 m, one a shot: left top, left bottom, right top, right bottom | 2.0 s |
| `grid_heavy_turret` | deck bay, mouth on top, 29.2 x 50.6 x 18 inside | 68.4 x 74.4 x 46 (52.6 m below the deck) | `door_left`, `door_right` slide 15.2 m apart; `carriage` (elevator) rises 46.8 m; the cannon stands parked straight up until 0.78 of the way | one oval muzzle 18 x 8 m on a 30 m barrel; bore 20 m deep in dark gunmetal, nothing lit at rest | 2.6 s |

- Arcs (Q168): the small turret turns 90 degrees either way from its rest and the rapid gun 100, both pitching from 80 degrees
  below level to straight along their yaw axis (`arc_deg` 340); the two deck turrets turn all the way round. No cover stands up from
  the hull when open.
- The charge glow is the game's (`TurretRig`'s lens glows at the manifest's `lenses`): one on each interceptor emitter, one in
  the heavy gun's bore. The models carry no lit lens.
- Weapons: `assets/weapons/grid_small_turret.tres`, `grid_rapid_gun.tres`, `grid_interceptor_turret.tres`,
  `grid_heavy_turret.tres`; bolts `assets/materials/grid_small_bolt.tres`, `grid_rapid_bolt.tres`.

## The ramp's deck (`grid_ramp_deck`)

The season 1 grid has a rapid gun where the heavy turret stands today (architecture §20.3, "Layouts"). That bay is cut 68.4 x 32 m
and the rapid gun's casemate fills 36 x 25 m of it, so this fixed model, in the rapid gun's own frame, closes the rest: a plate
0.6 m thick over the hatch leaves' pockets with the casemate's mouth in it, warning stripes round the mouth, two hatches a side
and a curb that laps 1.2 m over the skin. It stands 0.9 m proud (1 m at its fittings), under Q167's 2 m. Its sizes come from
`station_ref_grid_bays.BAYS`. Test: `tools/procgen/tests/test_grid_ramp_deck.py`.

Tests: `tools/procgen/tests/test_grid_turrets.py` (the rigs, the firing orders, the stowed and deployed poses, `sized`, one
build), `tests/integration/test_station_grid_turrets.gd`.
