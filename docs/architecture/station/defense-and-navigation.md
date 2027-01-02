# Architecture: Babylon 5 station, defense and navigation

Part of [Babylon 5 station](../station.md): the defense grid and navigation targets (§20.3, §20.5).

### §20.3 The defense grid (D75, T07)

```
native/src/grid_kernels.rs       the grid's kinds on the turret rows: the latch, the guns' pick through the brains' broad phase,
                                 the interceptors' incoming fire and choice, the batteries' barrels and muzzles, the pulses'
                                 sweep (M7-T41), the big hulls' line of fire; engine-free (guard test)
native/src/turret_rows.rs        + add_grid_mount, set_grid_free, grid_free_sides, grid_readouts, turret_kind, set_turret_out,
                                 turret_out, grid_points, set_battery_barrels, set_turret_lift, set_turret_burst; step_turrets
                                 runs the batteries; note_attackers sets the latch
native/src/surface.rs            + enters_from_outside: a line entering a volume its start is not inside
src/world/station_grid.gd        StationGrid: the 17 mounts of data/station/grid_mounts.json (Q164), their turrets, flashes,
                                 provider and command `grid`
src/world/station_grid_layouts.gd StationGridLayouts: the grid's layouts by name, each what it changes of those mounts
src/world/station_skin_openings.gd StationSkinOpenings: the skin left out over a turret wider than its bay
src/world/station_alert.gd       StationAlert (M10-T160, Q172): a hostile within 40 km (data/station/alert.json) raises it,
                                 the cargo pods' quiet clears it; polled once a second; provider and command `alert`
src/world/station_grid_lights.gd StationGridLights (M7-T57): a flood emitter ahead of and above S3-H, S1-I and S2-I; provider
                                 `grid_lights`
src/combat/turret_mount.gd       + host (the body a mount binds to), grid_kind, the intercepted signal, knocked_out
src/world/grid_mount_health.gd   GridMountHealth: each mount's own health, worn down by hits near it (pure)
assets/weapons/grid_*.tres       the twin turret, the rapid gun, the heavy turret and the interceptor turret (and the older
                                 light pulse, heavy cannon and battery, no longer mounted)
```

The batteries' model (incoming fire, choice, barrels, cover, the pulse sweep) is shared with the capitals' interceptors since
M10-T13 (`intercept_kernels.rs`, §22.8); `grid_kernels` wraps it with the grid's relations and guarded set, and the grid takes
the shots' toughness (Q81: a heavy bolt two pulses, a torpedo three).

- **Layouts.** `data/station/grid_layouts.json` names the grid's layouts, each only what it changes of `grid_mounts.json`: a mount
  given there takes the place of the one with its name. `season_2` (the default) changes nothing; `season_1`, for the season 1
  missions, has only twin turrets (15) and the two interceptors: twins stand in the places of the four rapid guns and the heavy
  cannon. The places keep their names (`S2-Rs`, `S3-H`), so the tour, the floods and the console find them. Every twin is the same
  model at the same size; only its seat differs. The heavy cannon's bay is bigger than the twin's housing, so that mount brings a
  `deck` (`grid_ramp_deck`) that closes the rest. The rapid guns' bays are smaller, so those mounts say `open_skin`:
  `StationSkinOpenings` draws the two hull sections there with `station_hull_opened.gdshader`, which leaves the skin out over the
  twin's housing; the mesh and today's shader stay as they are. A scenario picks a layout with `station.defense_grid` (checked by
  `ScenarioLoader`);
  `station_season_1` is the test scenario. A layout may replace the tour's captions. Tests: `test_station_grid_layout`,
  `test_station_grid_season_1`, `test_grid_ramp_deck`.
- **Kinds on the turret rows.** `Mounts.kind` (and `PickMount.kind`) is `grid_kernels::MOUNT_*`: 0 a ship's turret (§18.10,
  unchanged), 1 light pulse, 2 heavy cannon, 3 interceptor battery. `add_turret` mounts kind 0; `add_grid_mount(..., kind)` the
  grid's. A grid mount binds to a big hull's body (the station's frame or drum row: a live hull, not a rigid body); its shot
  inherits the row's velocity plus the turning skin's speed under the pivot (`surface_velocity`), and its lead takes the same.
- **The latch (never first).** `TurretState.latch` holds `(grid faction, enemy faction)` pairs, written only on the main thread:
  by `note_attackers` in the sweep's order (a hit by a hostile ship on a big hull friendly to the grid, or on a friend within a
  grid gun's range of its mount) and by the batteries (a hostile shot within a battery's reach whose path meets the hull), and
  by `set_grid_free` (the console). Nothing clears it but `set_grid_free(grid, side, false)` (`grid hold`), which also drops the
  grid guns' targets. The launch copies it into the job with the surfaces' body ids; `turret_digest` hashes it.
- **The guns' pick** (in the AI job, `pick_all` now takes the brains' `Grid`): for a gun whose people are weapons free, the
  rows within its reach (1.25 times its range) from `contact::contacts_into` on the job's broad phase; candidates
  (`target_row`) are live ships that fly (a rigid body: not a station's hull, not a capital's turning section) of a hostile side
  the latch frees, in play; a capital also as a far row of the low-attention tier. A real capital has a surface of its own, as
  the station does, so having one rules nothing out. A light pulse turret ranks fighters (radius up to 50 m and not of kind
  capital) ahead of capitals, a heavy cannon capitals ahead of fighters: each takes the other class only when none of its own is
  in reach (maintainer, after T07), and a disabled hull or a hulk only when nothing live is. Inside the arc before outside it,
  nearest first; the would-be winner's line from the trunnion is tested against every big hull's surface (`line_blocked`,
  `enters_from_outside`: a volume the line starts in does not count) but the target's own hull and turning sections, so an allied
  or neutral capital in between holds the shot. Work: one broad-phase query per gun and a line test per improving candidate.
  Interceptors are not in the job.
- **Aim at a big hull** (`aim_on`): the step aims at the skin the line to its middle meets first (`far_aim`, as the far
  capitals' guns), so the range is its near side's, and opens the gate only when the barrel's miss is within `aim_allowance`
  (a tenth of the hull's radius), not its bounding sphere: a long hull is thin. A capital's own interceptors stop the guns'
  pulses like any other's, so a low Omega takes far fewer hits than one passing over the cannon. The heavy cannon's bolt takes two interceptor
  pulses to stop, as a capital's heavy bolts do (`WeaponSpec.toughness`, `set_turret_toughness`).
- **The batteries** (main thread, in `step_turrets` after the guns): per battery, the core's bolt rows that are missiles or
  pulse bolts (never beams or mines), not spent, of a side hostile to it, within its reach, whose straight path over their
  life (at most 6 s), relative to each big hull, meets a surface (`time_to_hull`, swept once per bolt a tick and shared by
  the batteries). A hull hostile to the grid is not guarded (`guarded_rows`): a hostile capital's shots leave past its own
  hull, and must not free the grid. Each shot sets the latch, shootable or not; a ready battery picks one it can shoot
  (inside its arc, its line from the trunnion clear of every big hull, tested only for the would-be winner; M7-T40): a
  missile before any bolt, then the soonest to hit, among equals the earlier row, one a tick per battery and none picked
  twice.
- **Pulses, not kills at the trigger** (M7-T41, the maintainer after the show's clip). A battery's shot is a pulse: an owned
  bolt row of kind `KIND_INTERCEPT` (9), drawn by `BoltMesh` with the interceptor's look, damage 0. `grid_kernels::Battery` (one
  per battery slot, `set_battery_barrels` from `StationGrid.muzzles_for`, the model's `turret.pitch_muzzles`) holds the
  trunnion, up to four muzzles in the pitch frame and each barrel's recharge (1 s): the barrels fire in turn, the gun's interval
  (0.25 s) apart, so four pulses a second at most. A battery with no barrels set fires one down its axis, recharging as its
  interval. The pulse leaves the firing barrel's muzzle (`muzzle_point`: the mount turned as `TurretMount`'s Yaw and Pitch
  nodes) on the brains' lead (`solve`), led to where the target will be when the pulse starts to move (a row does not move on
  its launch tick), thrown off by `tk::spread` hashed from the battery's id, its shot count and the tick (no shared RNG).
  The muzzle is placed from the angles the mount shows (M8-T10), so the pulse and its flash start at the drawn barrel's tip at
  any range (placed from the trunnion lead's angles it started about 2 m beside the tip at 30 m): `lay_on` gives the azimuth
  and elevation that put the firing barrel's line through a point (a barrel 3.9 m beside the trunnion and 1.4 m over it needs
  a little more or less turn and lift than the trunnion's line), and `battery_shot` lays it through the meeting the lead gives,
  leads again from that muzzle and lays again until the muzzle settles (under 1 mm, at most 6 passes). The pulse's line is
  always the lead from its own start. No turn brings a barrel onto a point nearer the mount's axis than the barrel stands
  beside it (a projectile right overhead): there the mount keeps its azimuth and the pulse leaves the tip a little off the
  barrel's line (under half a degree at 900 m).
  Pick filter beside the arc and the hull line: a target already covered by a pulse that meets it before it reaches the hull is
  skipped until that pulse's lead time plus `COVER_SLACK_S` (0.1 s) passes (then it missed); a target the pulse cannot catch
  within its life, or before it hits, is skipped. Numbers (`grid_interceptor.tres`): 2 000 m/s, 1 s life (2 km: the 1.5 km reach plus the target's
  own approach), hit radius 2.5 m, spread 0.22 degrees (a pulse at 1 km scatters over 3.8 m, so it misses a bolt about half the
  time there and seldom inside 600 m).
- **The pulse sweep** (`grid_kernels::pulse_hits`, first thing in the batteries' tick): the live missiles and pulse bolts are
  placed in the hit broad phase's cells (`sweep_cells::CellGrid`, each the sphere round its last move), and each live pulse in
  row order looks up only those near its own last move and takes the first of a side hostile to it that its swept sphere
  touches (`first_touch`, both moving over the tick; among equals the lower row), each projectile once. Both are spent; a pulse
  never meets a pulse, a beam or a mine. `hit_bolts` drops every pulse, so a pulse never lands on a hull or a ship (nor stops on
  the station as a friendly bolt), and the capitals' interceptors never shoot at one. The sweep uses the moves of
  the tick before, so a projectile that reached the hull on that move is already spent. `step_turrets` returns the pulses with
  the guns' shots (slots, muzzles, ids, and each shot's barrel, -1 for a gun) and four more arrays (the battery whose pulse met a
  projectile, the projectile's id, where they met, its colour); `TurretRows.step` spends each (`SimCore.spend_bolt` for an
  owned row, `Projectile.spend` for a node) and calls `TurretMount.on_intercepted(point, colour)`. `grid_readouts` gains the
  pulses fired. `turret_digest` hashes each battery's barrels (a battery adds words, other mounts none).
- **Heavy cannons** (M7-T43). Two optional settings on any gun's slot, each a no-op at its default so every other mount is as
  it was: `set_turret_lift(slot, m)` (`Mounts.lift_m`): the trunnion stands that far up the base's axis, and the line of fire
  (the pick's and the gate's, `Mounts::line_lift`, never under `LINE_LIFT_M`) and the shot start there (the heavy cannon's
  9.5 m over its recess floor, so the recess never stops its fire while the deck round it still does: the spine's collision
  leaves the recesses open); and `set_turret_burst(slot, shots, spacing_s)` (`burst_shots`, `burst_spacing_s`, with the burst
  in progress): `turret_kernels::next_ready` spaces a burst's shots `spacing_s` apart and starts the next `interval_s` after the
  last began. `WeaponSpec.burst_shots` and `burst_spacing_s` carry them (`TurretRows.register_grid`); `turret_digest` hashes
  a burst in progress only. `grid_heavy_cannon.tres`: 3 shots 0.35 s apart, a 12 s cycle, 300 a shot; a 40 m by 1.6 m green
  bolt (`heavy_pulse.tres`) and a green flash nine times the usual size (the flash pool's per-flash size).
- **Friendly bolts stop on the station.** `Damageable.stops_friendly_bolts` (the station's two hulls): `HitResolver` keeps a
  big hull's surface pair for a bolt that cannot hurt it, and such a bolt is spent with its flash and nothing else (no damage,
  no attacker note, no `hit_resolved`; `HitResolver.friendly_stops` counts them). Other friendly hulls still let bolts through.
- **Visuals and sound.** Each mount wears its kind's deployable turret (`StationGrid.TURRETS`, the rig below; until M10-T150
  the Saturns' turret, the oval heavy gun and the battery model), hung from the frame's visual piece or the drum's visual pivot (so the far dress shrinks them with the station and the drum's
  turn carries them); a gun's shot flashes its barrel through the World's `MuzzleFlashPool`. A battery's pulse glows blue-white
  at the muzzle of the barrel that fired (`TurretMount.last_barrel`, the flash pool's per-flash tint), and where a pulse meets a
  projectile a small `ImpactFlash` and a scatter of sparks (`FxSpecs.INTERCEPT`, whose emitters own their process material,
  coloured by `FxPool.tint`) both take the projectile's own colour (M7-T41). `AudioDirector.watch_grid` plays `turret_fire`
  pitched and levelled per kind, for every shot and every meeting. The light pulse turrets fire orange teardrops (`light_battery_bolt.tres`, M7-T52). The
  chase view's bolt enlargement never draws a bolt longer than 40 m (`BoltMesh.drawn_scale`), so the heavy pulse leaves its barrel
  and ends at its target, and a hit's flash grows with its damage past 40 (`ImpactFlash.size_for`, at most 9 times; M7-T51,
  `test_heavy_cannon`). The bow faces away from the sun, so `StationGridLights` (always on) hangs a warm `LightEmitter` 24 m ahead
  of and 16 m above S3-H, S1-I and S2-I in the `LightRig`'s competition, as the bays' lamps are (M7-T57, `test_station_grid_lights`).
- **Knocked-out mounts** (maintainer, after T07). Each mount has its own health (`GridMountHealth`: twin 300, rapid 300,
  heavy 4 000, interceptor 200). `StationHits.route` passes every hit to `StationDamage.hit` (the grid's mounts) beside the section's share: a
  mount on the hit body within its radius of the hit (twin 30, heavy 45, interceptor 25, rapid 45 m) loses the hit's damage. At zero `TurretMount.knocked_out`
  sets `Mounts.out` in the core (`set_turret_out`, which also drops its target): the pick job, the gun step and the batteries
  skip the slot, so it neither picks nor fires; its model goes dark (every mesh but the lens glows); `mount_knocked_out` fires once. Only
  `StationGrid.repair(name | "all")` (a mission, or `grid repair`) brings it back (`mount_repaired`). The wear is per hit, so
  it is GDScript; the per-tick skip is native, and `turret_digest` hashes the flag.
- **Deployable turrets (M10-T150).** A turret whose model carries a rig (`TurretRig`, the manifest's
  `turret.rig`; [the models](../../assets-station/defense-grid-turrets.md)) keeps that rig's state in the core
  (`turret_kernels::rig`, the calls in `turret_rows/rig_api.rs`; a mount without one is the plain turret it was, and
  `turret_digest` hashes rig state only where it is in use, so old recordings stand):
  - `set_turret_deploy`, `set_turret_deployed`: a stowed mount neither picks nor fires; it comes out over `deploy_s`, its
    barrels parked until `unpark_at`, and lays them back to rest before it stows.
  - `set_turret_limits`: a head that turns only so far from its rest; `set_turret_barrels`, `set_battery_volley`: heads,
    muzzles in firing order and how many fire together, each bolt from its own muzzle (`take_volley`).
  - `set_turret_charge`: the gun charges `charge_s` before each shot. A battery charges only for a shot it can take that will
    still be coming when the charge is full (`intercept_kernels::pick_battery`), and drops the charge when none is left.
  - `rig::on_cadence`: a rigged gun that fired on the first tick it could counts from when it was due, so its rate is its
    interval.
  - `turret_poses(now)`: five floats a slot (azimuth, elevation, deploy, charge, next barrel); `FramePasses` poses each model
    from them, and only the lenses of the volley about to fire glow.
  - Kind `rapid_fire` is `MOUNT_RAPID` (4): fighters first.
  - `set_turret_rest(slot, deg)` (`Rig::rest_elevation`): barrels that rest that high over the base (never under the arc's
    floor); they come out to it and turn back to it before they stow. Unset, the rest is level, as before.

  `TurretMount.take_only` (`Mounts::only`, `set_turret_only`) gives a mount the one thing it may shoot at: 0 the grid's rules; a
  body's id for a gun or a shooter's id for an interceptor, taken whatever the latch says; negative, nothing. Rates
  (`assets/weapons/grid_*.tres`): each of the small turret's two guns its left pair, then its right, a pair every 0.5 s on its own
  beat (4 bolts a second a gun, 8 a casemate, Q169); the rapid gun one barrel every 1/6 s; the interceptor one barrel every
  0.25 s after a 0.1 s lens glow; the heavy gun three shots 0.35 s apart, each after a 0.3 s glow in the bore, a burst every
  9.25 s. `test_station_grid_turrets`, `turret_kernels/rig/tests.rs`.
- **Split twins (Q168, Q169).** A twin casemate's two heads are two guns: `TurretRows.register_grid` gives a rig with more
  than one head (the interceptor aside) a core slot a head, each bound to its own head, and pairs them (`set_turret_pair`). The
  lead picks first; the second (`Mounts::follows`) pays `SHARE_PENALTY` for the lead's target while another is in reach, so
  two raiders get a gun each and one raider gets both. Each gun aims and fires on its own beat: its left pair, then its right,
  every 0.5 s. One `TurretMount` holds both slots (`twin_slot`): one casemate, one door, one health, one raid aim point (the
  second gun is left out of `grid_points`); the second gun's barrels count 4 to 7 so the flash shows on its own head.
  `test_station_grid`, `test_station_grid_turrets`, `grid_kernels/tests.rs`.
- **The layout (Q164, M10-T150).** `data/station/grid_mounts.json`, read by `StationHardpoints.use_grid_layout` (the station's
  manifest no longer names grid mounts): one line a mount, `kind`, `body`, `position`, `up` (the base's lean) and `forward` (the
  way its bay looks, resting level) or `rest` (where its barrels rest). 17 mounts on the frame, every one in a bay
  cut through the skin (Q167): S1 twins and an interceptor on the bow deck, S2 rapids and an interceptor, the heavy turret S3 on
  the 20 degree ramp (its base leans with it, its barrels rest on the zenith, Q166), W1 twins and W2 rapids set into the spine's
  side walls facing outboard, C1 twins on the aft tower, E3 twins under the bow's prongs and E1 twins under the frame ring. The
  casemates (twins and rapids) outside the side walls are back-mounted: `up` (the yaw axis) lies along the hull, `forward` is the
  hull's normal at the door, which lies flush with the skin; deck bays give `up` as the normal and `forward` as the rest bearing.
  No stowed turret stands more than 2 m proud of the hull around it. `left_out` keeps the places held back (the ring's twins E2, the
  cone's rapids C2, a second aft pair C1b): moving a line into `mounts` builds it. The grid's mounts start stowed.
- **Standing down (M10-T160, Q172).** The grid is up (mounts out, the core's `grid_off` clear) only while the station's alert is
  raised, Control has it on (`StationGrid.set_on`) and the station has power (`set_powered`); otherwise it stows and holds all
  fire, interceptors included. `StationAlert` looks once a second of sim time for a ship the station takes for hostile within
  `threat_radius_km` (40) of its centre: the fighters in Jolt from the core's rows (`ships_near`), the capitals in play and the
  far tier's rows; hulks and ships without a gun
  ([§22.34](../capital-ships/bystanders.md)) never count. A hostile raises it at once; `CargoRaidWatch.RESUME_S` (10 s)
  after the last one has gone the all clear stows the grid again, as the cargo pods resume. `StationGrid.is_on` is Control's
  switch with power, `is_up` whether the grid is up now. Control's sitrep counts raiders with the same check
  (`StationAlert.hostiles_within`, its own 30 km) and says `ONLINE, STANDING BY` while the grid waits for the alert. The station
  tour's gun stops bring the grid up without the alert (Q175: `StationGrid.set_demo`, from the stop before them until the tour
  leaves them or ends; Control's switch and power still rule). Civilians within the radius that fled wait for the same all
  clear (Q178; §18.11). `test_station_grid_balance` holds the balance on this layout: 12 raiders last
  about a minute (Q525) and damage some of the grid's guns, where their bolts land (the hull itself may show no mark), and a
  Hyperion is beaten within 5 min.
  `test_station_grid_layout`.
- **Mounts as target points** (for T10's raids). `ScsSimCore.grid_points()` gives `[slots, kinds, World places, alive]` for
  every grid mount in slot order from the rows as they stand (`grid_kernels::mount_points`; alive = bound to a usable row,
  live and not knocked out); `StationGrid.sub_points()` gives the same per mount with its name. In the job
  each point also says which body its gun has as its target (`AimPoint.target`): fighters and capitals the grid has hit aim at
  those ([traffic](traffic.md) "Raid targeting", [capital brain](../capital-ships/brain.md) "A station").
- **Threads.** Threaded equals `delayed`, one thread equals six, rows, commands and the turret digest byte for byte
  (`test_station_grid_threads`). Every per-tick grid decision is native; GDScript only spends what the core named.
- **Control's orders (M8-T34).** The latch also holds the station's commands from the comms menu (`StationCommands`): `off`
  (grid people whose grid is off: the pick returns nothing and the main-thread gun and interceptor steps skip their mounts; the
  weapons-free pairs are kept) and `cover` (covering fire: a body and a radius; the pick ranks hostiles within the radius of that
  body first, nearest it first, latched or not, ahead of every other candidate; a body no longer in play covers nothing).
  `ScsSimCore.set_grid_off`, `grid_is_off`, `set_grid_cover`, `grid_cover_body`; `StationGrid.set_on`, `set_cover`. With the
  station targeted the comms menu's first ring is its commands (launch wing, recall, defense grid, fire support, shelter
  civilians, sitrep; `StationCommands.page`), and Control answers each on the comms panel. The sitrep names each wing's count, two wings
  a line: "Alpha: 3 out, 9 ready. Beta: 0 out, 12 ready.", with "docking" and "arming" when there are any (`LaunchWings.tally`, which the
  launch rings count by too); a wing launches those that are ready while others are out or docking (Q728). With the alert raised Control also
  speaks unasked: once an alert when the station is hit, and for each mount and section it loses (`_call_out`; quiet while a
  mission runs).
- **Fighter support** (`FighterSupport`, child of `StationCommands`; numbers in `data/station/commands.json`, `fighters`). The page's FIGHTER SUPPORT
  ring calls Beta, Delta, or Zeta to the player's ship, a fighter or a capital; never Alpha or the wing the player leads. Those aboard launch, those out come over, several wings
  at once if asked. Each fighter has a place of its own (`places`: on both sides of a small ship, the front row ahead where the pilot sees it, above the bow of a big one, clear of its turns) and is
  told as a carrier's craft are (`AiContext.carrier_wing`, `CarrierWings.join_mates`), so it finds the ship at any range and measures from its hull: COVER ME
  within `cover_radius_m`, and with nobody there it attacks the nearest hostile within `enemy_km` that is a warship or has the player selected.
  A wing goes home when the same entry is picked again, when `JumpLaunchStop.is_jumping`, and `clear_s` after the last hostile within `enemy_km` is
  gone; one that met none stays. It docks through `DockingDirector.recall_all(wing)`, asked again every 0.5 s until each of its fighters docks or is lost, so one that
  cannot start yet is not forgotten; one beyond the docking range first flies back toward the station (GOING HOME), keeps nobody else waiting, and joins the recall's count once it docks. Its HUD row comes from `called_wings` (`FighterSupport.marked`). A raid on the station takes another wing (`StationRaids`).

### §20.5 Navigation targets and the hold-X interaction (T27)

- **Navigation targets.** `Targetable.Role.BEACON` is every navigation target: the nav buoys, the jumpgate (`Jumpgate`
  sets it) and the station's two bays. `TargetCategories` puts them under NAVIGATION before any faction rule, so a gate or a
  bay is never CIVILIAN or ALLIES. The bays are `NavPoint`s (a `Node3D` with a navigation `Targetable`: neutral, kind PROP,
  heard as far as the station's beacon, at rest against the World's anchor) that `Station` puts at the main docking bay's
  mouth (on the drum's axis, plus its pivot, so the turn never moves it) and the cargo bay's entry: `BABYLON 5 DOCKING BAY`,
  `BABYLON 5 CARGO BAY`. A bay is a place, not a thing: `NavPoint` tells the core (`SimCore.set_navigation`, native
  `ROLE_NAV`), and avoidance skips those rows, so a docking ship flies its lane through the mouth (the radar, targeting and
  the brains' other reads still see the row; no existing body takes the role, so no recording moved). The station's own
  marker is unchanged. `TargetReadout.role` carries the role to the HUD: a
  navigation target is drawn as a diamond round its box in the NAVIGATION colour (`HudFrame.target_nav`), not corner brackets;
  the radar's dots keep their faction colours.
- **The interaction.** `Targetable.interaction` holds a `TargetInteraction` (`kind`, `label`, an `offered` and an `action`
  Callable); with no action it is a placeholder whose `run()` answers `not available`. The docking bay's `dock` docks the player
  (M8-T06), the cargo bay's `cargo` starts a cargo vessel's cargo visit (M10-T101, below); an interaction's `hold_s` above 0 replaces
  the settings' 2 s hold (`InteractionHost.hold_s()`, which `Main` gives `HoldInteract` each tick). The gate's is the player's jump: `Main` gives each
  placed gate one offered while it is targeted and no jump runs, whose action is `JumpgateHost.start_jump(gate)`.
- **Reach (maintainer: no button prompt out of range).** Each interaction has a reach (`TargetInteraction.range_m`): the gate's
  request range (`GateJumpRequest.range_m()`, 2 km, M7-T28), each bay `Station.BAY_REACH_M` (2 km). Out of reach nothing is
  offered: no button prompt, no bar, and X is auto-track alone; the prompt line is a plain status (`JUMPGATE: 3.4 km — CLOSE TO
  2.0 km TO JUMP`, `InteractionHost.status_text`). Within reach it is `HOLD X: JUMP`.
  The gate's reach is live (`TargetInteraction.reach`, `current_range_m`): farther out closing fast (M8-T18, §19.10).
- **The approach cue (M8-T18, D84).** `ApproachCue` (pure, `src/hud/approach_cue.gd`) reads the ship against the selected
  interaction target's rest (the anchor's velocity), its live reach, the ship's retros (`StoppingDistance`, a second's reaction)
  and, for the docking bay, its lane (`DockingDirector.lane_axis`, a 60-degree cone): closing speed, time to reach, stopping
  distance, the closest approach on the present course and one state, `ON COURSE`, `BRAKE` (the stopping distance is within two
  seconds' flight of the room left), `OVERSHOOT` (it can no longer stop inside the reach), `ADJUST COURSE` (the course misses the
  reach or the lane) or `STOPPED` (at rest). `InteractionHost.cue()` makes it once a frame for the HUD: the prompt or status line gets
  `— BRAKE: HOLD <brake keys>` while the ship moves; `HudFrame.cue_*` draws the readout and a bar (fill: stopping distance,
  tick: room left) under the navigation diamond and on the cockpit's target panel. Providers: `interact.cue`, `cue_*`, `reach_m`;
  `gate.cue`, `gate.reach_m`.
- **Picking one.** `TargetInfo.interaction_kind` carries the interaction's kind. In the target menu's NAVIGATION ring an entry
  that offers an interaction is a target pick (`ACTION_TARGET`), a plain nav buoy still the waypoint (M5-T25), and the ring
  lists the places that offer an interaction first, then the nearest buoys (`TargetCategories._priority`), so a crowd of
  buoys never pushes the gate 50 km out off its five slices. Target ahead and the console reach them as any target;
  the target button's tap stays the nearest enemy.
  The menu's preview names what each is: the gate reads `Jumpgate` and draws its own wireframe, a bay reads `Docking bay` or
  `Cargo bay` (`NavPoint.class_text`, the `class` fact) with no hull of its own to draw.
- **Tap and hold.** `HoldInteract` (pure) splits X: a press that starts while nothing is offered toggles auto-track at once,
  as before; a press that starts while the selected target offers its interaction taps on a release within
  `settings.target_hold_s` (0.35 s, the target button's split, so both tap-or-hold buttons feel alike), fires
  `UiCommand.interact` once at `settings.interact_hold_s` (2 s), and is cancelled by a release in between or by the offer going
  away. `UiCommand.interact_progress` (0 inside the tap window, so a tap never flashes the bar) is the bar.
  `InputAdapter.interaction_offered` is set each tick by `Main` from `InteractionHost.offer()`; `ControlLock` drops both.
- **`InteractionHost`** (Main's child): the offer (the selected marker's interaction while it is offered, the player alive and
  the controls free), `run_offered()` on the hold, and the prompt line: `HOLD <buttons>: <label>`, the buttons drawn from the
  live bindings of the device the pilot used last (`GameServices.control_mark`: `HOLD X`, or `HOLD TAB / MOUSE 4`), or for 3 s the answer of one that
  did not run (`BABYLON 5 DOCKING BAY: NOT AVAILABLE`), on the acknowledgement's line. The bar (`HudSurface.INTERACT`) runs
  across the top of the window, 60 % of its width, above the status line, in both views.
- **Keyboard parity (maintainer).** Every action the pad has, the keyboard and mouse have: the hold is the `autotrack` action, so
  Shift and Mouse 4 tap and hold exactly as pad X does. `test_keyboard_parity` checks every built-in layout (an action on the pad
  has a key or mouse button; pitch and yaw are the mouse's motion) and drives Shift through `GodotInputSource`.
- **Console.** Provider and command `interact` (`status`, `run` as a completed hold, `hold [s]`: X held that long through
  `InputAdapter.console_hold_s`, for scripts and captures). Tests: `test_hold_interact`, `test_nav_interaction`,
  `test_nav_targets`, `test_gate_jump`, `test_jumpgate_in_play` (the jump now takes a 2 s hold).
- **How a hull calls at the station (M10-T101, Q122, Q124; `StationCall`, pure).** Cargo vessels (the catalogue's `docking:
  cargo_bay` Saturns plus `StationCall.EXTRA_CARGO_TYPES`, the Brakiri Bokmai) never dock; hulls that fit (`DockingBayFit`) dock
  in the main docking bay; every other oversize hull (the Asimov) holds station in the `StandoffArea` and sends shuttles of its
  faction to the docking bay. The rule is by hull, so it holds for the player in any hull and for the traffic alike.
  - **Cargo (`CargoBayHost`, Main's child; `CargoVisit`, pure; Q127 replaced Q124's hold for the whole load).** It fills the cargo
    bay's `cargo` interaction: offered only while the player flies a cargo vessel (other hulls get no prompt), the bay's 2 km reach
    as any bay, the docking request's short hold (the settings' 2 s). The hold starts a visit, mirroring docking: the controls are
    held (`Main.controls_locked`), assist on, and the autopilot (`Main` takes `step_player`'s command after the docking ones)
    flies the ship round the docking director's keep-out boxes (`DockKeepOut`) toward the freighters' turning point 700 m out on
    the cargo lane (`DockingPlan.TURN_SHORT_M`), and from within 150 m of it, slow, backs it in to the hold point stern first as
    the traffic's Saturns come in (`CargoVisit.back_in`: nose held away from the bay, turned before it moves, the lane speed its
    brakes allow up to the freighters' 20 m/s, a pull onto the lane no faster than its side thrusters can stop it, so a weak
    Saturn does not swing across the lane); a ship already on the lane backs straight in. At the hold point, at rest, the station's
    cargo pods work it as they work a traffic freighter of its hull (`FreighterCargo.attach` and `start`: the same
    `CargoFerryJob`) while the autopilot holds it there; the work's time is `CargoLoadTime` (the pods' job run off screen at 10 Hz,
    within half a percent of 60 Hz; a Saturn 4 about 5 min, a Saturn 8 about 10; the Bokmai, with no blocks of its own, waits the
    Saturn 3's time alone), and the visit ends when the pods are done (`cargo time` makes it a fixed time for drives and tests).
    Done, the ship's cargo state flips (`StationCall.is_loaded` / `set_loaded`, a meta on the ship: empty at first; the hook for
    missions), an unloaded Saturn keeps the hull without its cargo blocks (a traffic freighter's look), and the controls come back
    at rest at the hold point (handed back in place; the pilot leaves). The HUD's status line shows the stage, then the work's
    percent and time left, above `AutopilotAbort`'s prompt; its answer line says how it ended. **Abort:** `AutopilotAbort` offers
    `cargo` at every stage, the same 1 s hold of X / Tab / Mouse 4 as a docking's abort: the pods still out go home, the cargo state
    and the look stay as they came, the controls come back at once with the ship's velocity. Under the autopilot the ship cannot
    leave the reach, so no reach check runs during a visit; a respawn or a change of ship ends it as an abort. The cargo lane is
    one ship's: a visit is refused while a traffic freighter is on the lane or the `pods cargo` scene holds the bay, and while a
    visit runs the run starts no freighter and one arriving waits at its lane's start (`TrafficShips.player_at_cargo_bay`,
    `CargoBayHost.holds_bay`). Who goes first is the bay's traffic control's (M10-T117, Q142): `StationTraffic.cargo_traffic`
    (`Babylon 5 cargo bay` on the `atc` console) with `CargoTraffic` rules (`src/traffic/cargo_traffic.gd`: the bay's phases,
    Q138's turns, the waiting spot); the player's visit and each freighter on the cargo lane hold a ticket.
  - **Standoff (`StandoffArea`).** The AI liners' two spots (`traffic.json` `liner.spots`, 3 km forward of the mouth, 2.5 km to
    the side, 1.5 km above and below the axis), each with `standoff_room_m` (600 m, an Asimov's length) round it; `LinerTraffic`
    takes its spots from it. Tested clear of the docking lane and its queue, the yield slots, the fighters' entry and waiting
    points, the cargo lane and T100's oversize free-flight start. The AI liner's shuttle ferry is T53's; the player's own
    (a flyable capital's hangar ferrying to the bay) waits for flyable capitals.
  - Console: provider and command `cargo` (`park [m]`, `start`, `abort`, `load`, `unload`, `time [s]`). Tests:
    `test_station_call`, `test_cargo_visit`, `test_standoff_area`, `test_cargo_bay`.
