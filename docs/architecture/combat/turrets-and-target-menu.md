# Architecture: turrets, the target menu and the radial menus

Part of [Combat](../combat.md): defensive turrets (§18.10), the target menu and the radial framework (§18.19), the target preview
(§18.20), the focus pull (§18.21) and the comms menu (§18.22).

### §18.10 Defensive turrets as built (T21, D61)

```
native/src/turret_kernels.rs     the mounts, the attacker memory, the pick (PickJob, run in the AI job) and the aim, gate, spread
                                 and shot; engine-free, under test_sim_core's guard; Rust unit tests in turret_kernels/tests.rs
native/src/turret_rows.rs        ScsSimCore's shell: add_turret and the bindings, step_turrets (main thread), note_attackers,
                                 the launch's copy and the join's picks, the readouts and the digest
native/src/brain_step.rs         Snapshot.turrets and pick_turrets: the pick beside the thinks, on the frozen rows and memory
native/src/brain.rs              the picks applied at both joins (take_turret_picks, against each mount's stamp)
src/perf/turret_rows.gd          TurretRows: binds the mounts, keeps the relation table, steps once a tick, hands the shots back
src/combat/turret_mount.gd       TurretMount: the mount's place on the ship and its model (yaw, pitch), turned by FramePasses
src/ship/hardpoints.gd           turrets[] {name, position, up, arc_deg, barrel_m}, optional
assets/weapons/turret_light.tres the light turret (WeaponSpec with its Turret group: range, spread, slew rates)
assets/ships/saturn_4_transport.tres  a minimal Saturn 4 for the balance fight (catalog type saturn_4_transport; T16 owns it)
```

D61 as built: the turret kernels went into their own engine-free files (`turret_kernels.rs`, `turret_rows.rs`) beside
M4-T20's weapon kernels (since then cut to the aim maths, M10-T45) rather than into them, so M4-T37's reshaping of those files
(Q28) meets no turret code at the next merge of `main`. Everything else is D61 as written.

- **The split.** The pick is a decision, so it rides in the brains' job (`brain_step::run`): the launch copies the live mounts,
  the memory and the relations into the snapshot (`snapshot_into`), the job picks for every mount, and the join applies each
  pick only when the mount's stamp is still the one it was picked for (a mount parked, rebound or removed meanwhile gets a
  new stamp: `turret_picks_stale` counts the dropped picks). `BrainBatch` launches a job on a tick with turrets even when no
  AI ship thinks. The aim, gate and shot run in `SimCore.step_now` (priority 1) after the cannons and before the bolt step,
  from the ship's row; the shot is an owned bolt row (`add_owned_bolt`), so the native hit sweep lands it like any other bolt.
  The memory is written on the main thread: `HitResolver` notes each landed bolt's shooter and victim in the sweep's order
  (`SimCore.note_hit`, before the hit applies), a destroyed hull is forgotten at once (a pooled ship comes back as someone
  new), and the step prunes what is older than 30 s. A shot's spread is a splitmix hash of the mount's id and the core's tick.
- **The pick.** Over the remembered pairs only (work linear in mounts times pairs, never a walk of every ship): an attacker of
  the mount's own ship, or of a ship within 2 km that is friendly to it or a civilian not hostile to it (`SimCore.set_civilian`,
  set by `ShipAssembly`'s `civilian` option); the attacker alive, not in the low-attention tier, not friendly, within 1.25
  times the turret's range; the nearest inside the arc, else the nearest outside it (the barrel waits at the arc's edge).
- **The mount.** `arc_deg` is a cone round the base's `up` (200: a hemisphere and 10 degrees below the base), so traverse is
  free all round and the elevation runs from `90 - arc / 2` to straight up. Azimuth 0 is the ship's nose laid flat on the
  base (its top when the base faces the nose). The aim leads by `InterceptMath.solve` (the brains' `brain_maths::solve`: the
  bolt inherits the ship's velocity) and slews at the weapon's traverse and elevation rates. The gate opens when the lead is
  solvable and inside the arc, the target within range, the gun ready, and the barrel's miss at the lead point no wider than
  the bolt's spread there plus the target's radius.
- **Who is in the way** (`turret_rows/friends.rs`). A ship's turret holds a shot that would meet anybody its side does not hold hostile, a civilian of no side too, by the
  warships' rule ([§22.21](../capital-ships/carrier-wings.md)): it stays on its attacker and fires on the first clear tick. Not with friendly fire off, nor at the target its
  pilot gives it. `turret_friend_waits` counts the ticks held; `test_turrets_spare_bystanders`.
- **Strength (Q14; retuned by Q31 to Q33 in T16, §18.11: 6 damage every 2.4 s, 0.5 degree spread, the Saturns'
  hulls per variant; M7-T16: 0.4 degree spread for the raider's new hull; T90 in M10: 0.9 degrees).** As T21 built it: the light turret: 900 m/s, one shot every 3.0 s, 4.5 damage, 2 s life, 1.5 km range, 0.8 degree spread,
  50 and 40 degrees a second. Few, harder shots: two hits finish a raider at 15 %, but a full raider takes fourteen, so two
  raiders still win. Pinned by `test_turret_defense` against a Saturn 4 of 1000 hull flown by the `civilian` profile: the
  raid wins in all three seeds (52, 91 and 88 s), the turrets finish a 15 % raider in all three (70, 43 and 34 s). The first
  numbers (2.5 damage every 1.2 s) killed both raiders in every seed.
- **Visuals and sound.** The mount shows its hull's turret model (the manifest's `turret` entry, T27): `TurretMount.model_for`
  splits the mesh once per asset into the base, on `Yaw`, and the barrels, on `Pitch` at the trunnion. A barrel triangle
  lies near a muzzle's axis and is a barrel's side or a flat ring, so the dome the barrels' roots sink into stays on the
  base. A far dot hides the turrets with the hull. `FramePasses` turns every bound mount's `Yaw` and `Pitch` holders once a
  frame from one read of the core's aims (`turret_aims`). A shot emits `TurretMount.shot_fired`, which `AudioDirector` plays
  as `turret_fire` (the sfx_combat generator's lighter gun, version 6).
- **Line of fire (Q33, M5-T16).** A ship's own hull blocks its turrets' fire. `TurretRows` gives the core the ship's own hit
  volumes (its `Damageable`'s boxes and capsules in the body frame, `set_turret_hull`) when its first mount binds and again
  on `Damageable.volumes_changed`; never per tick. `turret_kernels::line_blocked` takes the line into the ship's frame and
  tests it against each volume (a bounding-sphere reject, a slab test for a box, the segment-to-axis distance for a
  capsule, in 64 bits; a volume the line starts in does not count). The line starts `LINE_LIFT_M` (1.5 m) above the
  mount's base, about the trunnion, so a barrel dipping into the hull still reads as blocked. The gate tests the line to
  the lead point and withholds a blocked shot (`turret_readouts()[4]` counts them); the pick tests the line to each
  attacker that would win, on the job's copy of the volumes (re-copied when their version changes), so a turret never
  holds a target its hull hides. About 0.56 us a line test on 45 volumes; work linear in mounts times attackers times the
  own ship's volumes. Every turreted ship has it.
- **Guns that hide in cargo pods** (`src/combat/gun_pods.gd`, `GunPods`; EAS Jack-in-the-Box, M10-T330). A `turrets[]` entry with a `rig` has a
  model and a weapon of its own (`GunPods.rigged`); one whose `chunk` is a cargo pod starts stowed.
  - *Shut or open.* Shut, the pods' eight guns neither aim nor fire; open, they do. The flank turrets go for any hostile in reach either way, unless told to
    cease fire. Only `order_open` opens them; no attacker and no computer's pilot does. `set_ship_turret_orders` tells the core whether a ship's
    turrets hold and whether they hunt.
  - *Interceptor.* A mount of kind `TurretMount.SHIP_BATTERY` works under every order and shoots only at bolts and missiles whose path meets its own ship.
  - *A pod shot off.* A pod has `pod_share` of the hull's points; a hit on it costs the hull `subsystem_hull_share` of that. At 0 it leaves the
    ship with its two turrets and its weight, open or shut; a respawn brings it back, shut. These pods are never unloaded as cargo.
  - *What raiders see.* A freighter to stop while the pods are ordered shut, a warship once they are ordered open.
  - *Strength (Q647).* Alone, flown by the computer (which flees) with its pods open, it is an even match for 10 Delta-Vs: `J10` of
    `tests/balance/fights.json`, 40 to 60 % won over 40 seeds. A pod turret fires two bolts of 2 every 3.2 s, a flank turret 8 every 2.4 s; the hull is 720.
    A fight's `pods_open` opens the pods at its start, since no computer's pilot does.
  - *Tests.* `test_gun_pods`, `test_own_gun_pods` (the player's orders), `test_gun_pods_threads` (open, a target, a lost pod, a cease fire, at will: one
    thread against six, threaded against delayed, byte for byte).
- **No fallback.** Turrets need the core and its bolt rows; without them a mount stays unbound and holds fire.
- **Tests.** Rust: `turret_kernels/tests.rs` (13). GUT: `test_turret_kernel` (aim, arc, gate, pick, memory and stamps through
  the core; the Saturn 4's model split and turned), `test_turret_threads` (threaded against delayed, one thread against six,
  byte for byte), `test_turret_defense` (the balance fight, three seeds), `test_sim_core`'s guard. The mechanics tests fire a
  copy of the light turret at 1.2 s (`TurretScene.MECHANICS_INTERVAL_S`), so a few seconds carry several shots whatever the
  balance sets.

### §18.19 The target menu and the radial framework as built (T25, Q26, Q44)

**The target buttons.** A tap (`CombatCommand.target_nearest`) toggles between the nearest and the 2nd nearest enemy
(`TargetCategories.tap_pick`, unknown contacts standing in when no enemy is identified). A hold of `settings.target_hold_s`
gives `UiCommand.target_menu_open`. `target_ahead` and `target_prev` stay actions without a default binding.

**The radial framework** (shared with T46's comms menu):

| Class | Kind | Holds |
|---|---|---|
| `RadialMenu` | pure | the page stack, the highlight, `slice_at` (slice 0 straight up, clockwise; the nearest slice's centre wins, a boundary takes the slice nearer the top, the later one on a tie; under `POINT_THRESHOLD` nothing is pointed at), `has_entry` (the D-pad's and keys' reach) and `arrange`, which puts a "none" entry at `none_slice` |
| `RadialLayout` | pure | the ring vertically centred at one side, slice polygons, spokes, label points, scaled by window height |
| `RadialMenuView` | `CanvasLayer` 45 | draws a `RadialMenu`; hidden and not processing while closed |

A slot is `{label, sub, detail, color, payload}`. The owner feeds `point`, `select` and `back` and decides what a selected
entry does.

**One slice per entry (D90, M8-T24).** A ring has exactly as many equal slices as its page has entries (1 to 8, never more, Q176; three are 120
degrees each, five 72): `push` drops empty slots, so an unavailable entry (DOCK with no home dock in range) leaves the ring
rather than leaving a blank, and nothing blank is drawn or pickable. The first entry is at the top and the rest follow
clockwise in page order. "None" (the target menu's second ring) sits straight down on an even ring and on the first slice past
down on an odd one, where the stick pulled straight down also lands, so the other entries stay together in order. A ring of
one is the whole annulus with no spoke. Picks follow the layout: the stick (arrows, mouse) highlights the nearest slice and A
selects; keys 1-8 (`radial_entry_1`..`_8`, keyboard only, fixed in `project.godot` like the other `radial_*` actions, read by
`sample_radial` as `UiCommand.radial_entry`, seeded as held when a menu opens) pick the entry in that place of the page order
at once, as a highlight and select: keys 1 to N on a ring of N, a key past the last does nothing. The D-pad has no effect while
a radial menu is open (maintainer, 2026-11-19): `sample_radial` reads the comms action's keys only
(`InputSource.is_key_pressed`), so D-pad Right neither picks nor closes; B closes on the pad, Ctrl or Escape on the keyboard. `radial_page_up` and
`radial_page_down` (LB and Page Up, RB and Page Down) page a list in a radial menu, read by `sample_radial` as
`UiCommand.radial_page`; it also gives the stick alone (`radial_stick`), the mouse's travel (`radial_mouse`) and the wheel's
notches (`radial_wheel`). The consoles' `pick`/`highlight <n>` take the
index in page order.

**The target menu.** `TargetMenu` (pure) builds the pages from one candidate list: the sections with counts, then
the nearest of one and NONE: at most eight slices (Q176), so seven contacts and NONE, or, when the category holds more, the
nearest six, MORE (last in page order, its second line "N more") and NONE. The launch base heads ALLIES while it is a candidate: the node in
`TargetCategories.LAUNCH_BASES` (a station; later a carrier) whose `home_id` is the player's home (the scenario's `player.home`,
or the station whose Cobra bay launched it) is pinned first (`summarise`'s `pinned_id`), counting toward the eight; a mission
with no launch source pins nothing. Keys 1-8 pick by place. `select` returns `{action: target | waypoint | clear_target | clear_waypoint, id, label,
point}` and closes. A plain beacon becomes the waypoint, never the target. An objective's pick is the waypoint too, and with
`targets` true (it leads to a ship, the station, a bay or the gate in contact) also the target. `TargetMenuDirector` (a node under `Main`) reads `TargetingController.candidates()` before it pauses
the tree, since a paused marker is not in play, then carries the pick out after it resumes. `Main` calls its `step` only
while it is open, with `InputAdapter.sample_radial`'s command.

**Sections (M10-T311, Q591, Q597, Q618, Q625).** Each category is a section, but for MILITARY, which has one per neutral people with an
identified warship or fighter in contact ("NARN MILITARY", `TargetCategories.sections`), after ALLIES in the faction table's
order, all in one military color. A people is a listed faction other than `neutral` (`TargetCategories.is_people`); its
civilian hulls and its stations stay CIVILIAN. Hostile ships are ENEMIES and friends ALLIES. The six categories are always
on the first ring, empty ones too. One people's military has its own slice, the last one, in the upper left
where every ring has its MORE; with two or more, none has, and MORE ("N warships") stands there instead.
It opens the list at the first military section, with a section for each people; back returns to the first ring.

**The "more" list (M10-T163, Q176, Q177).** MORE opens `TargetMenu.list` (`TargetList`, pure) over the category's ring, drawn
by `TargetListView` (layer 45) in the ring's place (`RadialMenuView.ring_hidden`; the focus pull stays): every candidate
(`TargetCategories.grouped`: one pass, one native sort a section, at most `LIST_GROUP_MAX` 99 a group) under its section's
header and count, groups in the first ring's order and empty ones left out, the objectives last; each group nearest first by
range alone (the launch base's pin is the ring's only). A row is name, class (`TargetMenuFacts.class_text`; never for an
unknown contact; an objective's actor) and range; no hull column, the hull's state is the preview's. The list opens at the
section's first contact its ring left out. The stick or arrows step a row (held: again after 0.4 s, then every 0.08 s) and,
left or right, a group (`ListDriver`; a lean held over from the ring counts only once let go); LB/RB or Page Up/Page Down page
(the window less two rows); the mouse's travel steps a row every 40 px and the wheel a row a notch; A, Enter or Mouse 1 picks
and closes (a capital opens its subsystem ring, whose back returns to the list); B, Backspace or Mouse 2 returns to the ring;
keys 1-8 do nothing there. Moves wrap (`ListWrap.move`, shared by every list menu, M10-T165): a row past the last is the
first and before the first the last; a page stops at the end first and wraps on the next press. The window keeps the
highlight in view, with its group's header when it is the group's first entry. The preview follows the list's highlight.
Console: `targetmenu pick more`, then `pick`/`highlight` take an entry's index in the list or its label; `target_menu.page`
reads `list`, `target_menu.list_first` the first line in view.

**Input while a radial menu is open.** `begin_radial` seeds the menu's select and back from what is held;
`sample_radial` reads the direction pointed (the `radial_*` actions, else the mouse's travel), select, back and Start, and
re-seeds every other edge each tick; `end_radial` re-seeds them once more and holds fire and the left stick (the menu's pointer, M7-T37) over until each
is let go (the stick must be back inside the deadzone; strafe keys are never held over). The right stick is not the menu's: flight is
paused behind it and the stick flies again the tick the menu closes. The `radial_*` actions are in `project.godot` and outside the control profiles, as the menu kit's `ui_*` are.

**Identification.** `TargetCategories.is_identified`: within 5 km (10 from a capital the player flies), or a broadcast range above 0 (an enemy warship's from 7.5 km, or 15,
[§15.17](fight-readouts.md)). An unidentified contact is
grey on the radar (`radar_kernel::plot` flags it from `ident_range_m`; `known_id` exempts a selection already identified),
sits under Unknown, and reads `UNKNOWN` as the target (`HudInput.target_unknown`). `TargetingController.selection_identified`
latches for the player's selection until it changes. `Targetable.role` (ship, civilian, beacon) feeds the categories.

**Waypoints.** `HudWaypoint` holds the pilot's pick and who spoke last. A script's waypoint carries a key that changes when
it is set anew (`mission:<serial>`, `route:NAV n`); `Hud.final_input` lets the director settle the frame's waypoint after
the mission's part. `HudInput.waypoint_id` marks the waypoint's radar contact.

**Picked as an objective (Q713).** A pick carries the `section` it was made in. A target picked under OBJECTIVES has the objective's green
box and the word OBJECTIVE (`HudInput.target_objective`, `TargetMenuDirector.marks_objective`) for as long as it is one, friend or foe; the same
ship picked in another section, or with the target button, looks like what it is. A slice under OBJECTIVES has the objective's words first and what it
leads to on the line below.

**Subsystems (M10-T18, Q17; by kind since M10-T65, Q60).** Picking an identified capital on a ship ring opens a third ring
instead of targeting it: WHOLE SHIP, then BRIDGE, REACTOR, ENGINES, LAUNCH BAYS, TURRETS, BEAM EMITTERS and MISSILES for the
kinds it has (at most eight slices), each picked at once: a kind, never one part (ENGINES over "3 of 4 working"). A kind aims
at its standing part nearest the pilot, picked again every read, so a lost part or a nearer one moves the aim; with none left the
kind shows destroyed and the aim falls back to the whole ship. `CapitalSubsystems` (pure, `src/targeting/`) lists them from
the ship's `CapitalDamage` (`list`, `parts_of`, `cycled`, `state_text`, `part_label`); `TargetMenu.subsystems_of` is the
director's source (empty for an unidentified hull, so a disguised or far contact gives nothing away); `select` returns
`subsystem` (a kind, "" for the whole ship). `TargetingController.subsystem_key` holds the kind and `subsystem_part` the part
aimed at (cleared when the selection changes; `select_subsystem`, `cycle_subsystem`; `subsystem_next` on a long press of X
(`HoldInteract`, only when no interaction or abort is on offer) or key 9 steps through kinds). `selected_readout()` then carries
`subsystem` and `aim_offset`: the HUD's lead, the target box's subsystem line (kind with its count standing, the part aimed at,
its state and points), its marker on the hull and the ship's auto-track all use `aim_position()`. A part sits at its mount, an
engine's nozzle or a bay's mouth (else its section's box centre), with the rotating pieces at rest, so a turret on the drum is
marked where it sits when the drum is at rest.

**Cost.** Opening: 0.28 ms with 10 candidates, 2.56 ms with 304 (the list is most of it). Closed: nothing per tick.

### §18.20 The target preview as built (T43, Q44)

While the target menu's second ring is open, a panel at the side opposite the ring shows the highlighted entry: its hull as
a turning green wireframe, its name in the IFF colour, class and faction, and a few rows. On the first ring and when the
menu is closed the panel is hidden, its viewport is `UPDATE_DISABLED` and none of its nodes process.

| Class | Kind | Holds |
|---|---|---|
| `FeatureEdges` | pure | a mesh's creases (faces meeting at more than 25 degrees), open borders and edges of three faces or more, as line pairs; vertices within 1 mm weld, so UV seams and hard-normal splits are no border; `line_mesh` makes the `PRIMITIVE_LINES` mesh |
| `FeatureEdgeJob` | pure | the same search worked a slice at a time (`step(budget_usec)`): weld, faces, collect |
| `WireFraming` | pure | the turn (15 degrees a second from yaw 125), the 20 degree elevation, and the orthographic view height that holds the bounding box through a whole turn |
| `TargetPreviewModel` | pure | the panel's content per kind of entry; `FIELDS` lists each kind's rows, so a field is one entry to add or drop |
| `TargetPreviewLayout` | pure | the panel's rectangle (the ring's centre mirrored, scaled with the ring), the drawing's and the hull bar's |
| `WirePreview` | `SubViewport`, own `World3D` | the drawing; the edge cache |
| `TargetPreview` | `CanvasLayer` 45 | the panel; provider `target_preview` |

**The drawing.** Per part of the hull (the hull mesh; a Bokmai's mounted pods from `CargoPods.mounted_parts`) two draws:
the solid mesh in the ground colour, both sides, to fill the depth buffer (`wire_solid.gdshader`), and its feature edges
tested against that depth without writing any (`wire_lines.gdshader`), so lines on the far side are hidden, not dimmed.
Each line is pulled toward the camera by 0.6 % of the hull's radius, in view space, so it wins against the faces it lies
on; the camera is orthographic, so the pull does not move it on screen. The solid mesh is not shrunk along its normals as
first planned: split normals at hard edges would open cracks. Then one quad over the view (`wire_outline.gdshader`) draws
the outline from the depth buffer: where depth bends across a pixel (left + right - 2 x centre) by more than 3 % of the
radius, on the nearer side only. A flat face has no bend however steep, so only steps draw; this closes rounded hulls
(the Saturns' tanks) whose outline has no crease. The viewport has MSAA 4x, a transparent ground and `mesh_lod_threshold`
0, so the solid is the same full mesh the edges were found on.

**An unknown contact's outline (Q176, Q181, M10-T166).** An unidentified contact must not show what kind of ship it is, so the
menu's panel (ring and list) and the HUD's target box draw it as the outline of its big parts alone, fading in and out
(`TargetPreviewModel.fade_alpha`; `HudWires.target_alpha` for the box), with no lines inside and no damage colours. The solid
is built once per hull with its asset (`tools/procgen/core/outline_mesh.py`, run by `build_one` for every hull that can be
unknown: the catalogue's ships and capitals with a freighter's pods, the station and the display models): each mesh entry's
wire mesh or far mesh (else the mesh), welded, its parts under 12 % of the hull's radius across dropped (aerials, turrets, loose plates),
thinned to 3 000 triangles where the shape allows, written beside the source as `<source>_outline.glb` and named in the
entry's `outline`. `python3 -m tools.procgen outline <ids|all>` adds them to hulls already built. `HudWires.outline_parts_of`
places them as `parts_of` places the wireframe; `WirePreview.show_hull(..., outline_only = true)` finds no edges and swaps the
depth pass for `wire_silhouette.gdshader`: a line only where the solid meets space open to the view's edge along one of sixteen
directions, gaps under about 1.6 % of the view's height closed, and a hole the hull closes round filled in the ground colour, so
neither a slot nor a ring's middle shows. A known contact keeps the full wireframe.

**A place to dock.** The menu offers Babylon 5's docking bay and cargo bay, a hull's docking collars and its bay for visitors (`bay_name` in
`ship_docks.json`: a shuttle bay, the Sharlin's a docking bay), each a
`NavPoint` whose `wire` names its drawing (`DockWires.key`: the asset and the place). Every collar shows one asset, `docking_collar`.
A bay shows the piece of the built hull round its mouth, cut with the asset (`tools/procgen/core/dock_mesh.py`, run by `build_one` for every
hull whose hardpoints have `bays`, `cradles`, `main_docking_bay` or `cargo_bay`; not launch tubes): a box round the mouth's middle, 1.6
mouths each way but on a ship at least 5 % of the hull's radius, and only 0.4 mouths deep for the station's dock, whose decks would fill
its mouth. Small bits, and parts whose box stays farther than 60 % of the box's reach from the mouth, are dropped. The piece is of the full
mesh, because a far mesh closes the mouths. Places of one kind on a hull (the same mouth and depth) share a file. `docks.json` beside the
manifest names each place's file, so the menu never parses a big hull's manifest. `python3 -m tools.procgen docks <ids|all>` adds them to
hulls already built. `test_dock_wires` walks every hull and the station and fails on a place without one. Showing a place the first time
loads its file in 1 to 3 ms; its lines are found a slice a frame, as a hull's.

**Edges are found once per mesh and kept for the session** (`WirePreview._edges`, by the mesh's instance id). The search is
GDScript, about 1 microsecond a triangle: 53 ms for the largest hull in one go. That is several frames, so `WirePreview`
gives it 2 ms a frame (`FeatureEdgeJob`); the outline shows at once and the creases appear when the search ends (4 frames
for a raider, 26 for a Saturn 8). The plan's alternative, an edge file in procgen's output contract, was not needed. The one
part that cannot be sliced is reading the mesh back from the GPU (`Mesh.surface_get_arrays`): 3 to 9 ms, once per mesh.

**Content.** `TargetMenuDirector._sync_preview` runs when the highlight lands on a new slice (never per tick: the game is
paused). The slot's `source` (its `TargetInfo` or objective) and what the list does not carry (`_facts`: the hull's asset
id, the pod count, whether its pilot is attacking the player) go to `TargetPreviewModel`:

| Kind | Title | Second line | Rows | Drawing |
|---|---|---|---|---|
| ship | name, IFF colour | class · faction | hull bar and percent, range, closing speed, cargo pods (a hull with pod mounts) | wireframe |
| beacon | name | `Nav buoy` · faction | range, closing speed | wireframe |
| dock | the hull's name and the place | `Docking bay`, `Cargo bay`, `Docking collars` or `Shuttle bay` · faction | range, closing speed | the place's wireframe |
| objective | its actor or id | `Mission objective` | its text, range | its actor's wireframe, or a diamond for a bare place |
| unknown | `UNKNOWN`, grey | `No transponder` | range, closing speed | its outline fading in and out (Q176), else `NO ID` |
| none | `NONE`, grey | what picking it clears | | nothing |

`ATTACKING YOU` shows over the drawing when the ship's pilot has the player selected and its brain describes an attack
(`attack` or `ram`); a ship that only has the player selected does not count. An unknown
contact gets none of its facts and no hull bar; its outline (Q176) swells in and out over 3.6 s from nothing to 0.85 opaque,
and in about one 1.2 s slot in three flickers for 0.2 s (`TargetPreviewModel.fade_alpha`: the time it has shown and a
hash of its id, no shared random state). A capital is drawn from the parts the HUD's target box draws (`HudWires.parts_of`,
`TargetMenuFacts.parts`), framed for its own size in the frame it is shown, on the ring and in the list. Closing speed is `TargetingSystem.compute_readout`'s, signed, positive closing.

**Cost (RX 6950 XT, Forward+).** Showing: 9 draw calls (3 in the viewport for a one-part hull) and 0.06 to 0.15 ms of CPU a
frame; the frame rate stays at the 144 Hz cap in the dogfight and in `bench battle 300`. Hidden: nothing.

**The HUD's damage wireframes (M10-T78, Q74, Q120).** The YOU panel and the target box draw the same lines through two more
`WirePreview`s (`HudWires`, a child of `Hud`, provider `hud_wires`), `fixed`: the hull holds still, bow toward the camera
turned 30 degrees, seen from 30 degrees above (`WireFraming.FIXED_*`, framed by `fixed_view_height`), and the viewport draws one
frame (`UPDATE_ONCE`) when the hull, its lines or a colour changes. They are drawn about twice the panels' size, smaller in a window under
1 080 lines (`HudWires.view_px`), or thin lines would break into dots. Fighters and civilians are drawn from their hull mesh (with
pods), capitals, Babylon 5 and the raider strike carrier from their far meshes (M10-T89, M10-T125: `RenderPiece.wire_mesh`, every rotating
section's piece posed as it turns; the strike carrier's from its manifest, `HudWires.far_mesh_of`), except the Asimov, drawn from its
full pieces (`HudWires.FULL_MESH_TYPES`: its far meshes are heavier than its full ones and draw five times the lines). A hull whose far
mesh still gives a tangle at the panel's size (the Primus, a wide hull covered in plates) brings a wire mesh of its large shapes: its
generator calls `tools/procgen/core/wire_mesh.py`, the manifest's mesh entry names it (`wire`), and it takes the far mesh's place in
both panels, the ship list and the unknown contact's outline. `WireDamage` splits each part's lines by the zone of their middle,
one line mesh and material a zone: a fighter's `DamageZones` (where a hit is booked), a capital's sections (`CapitalDamage.nearest`)
then its weapon kinds as small crosses at the mounts (turrets with the interceptors, beams, missiles), Babylon 5's section boxes,
else the whole hull. Each zone's colour is `HudLayout.damage_color` of its severity (a section by its points, a weapon kind by
its mounts' mean). `HudFeed` calls `follow` every frame; the textures ride in the `HudFrame` and `HudPainter` fits them into
the rects on every canvas, the cockpit's screens too. The edge cache is shared with the target menu.

### §18.21 The focus pull as built (T44)

While a radial menu shows, everything under it (the 3D view and the HUD) goes out of focus over 0.2 s and comes back over 0.2 s
when it closes, so the menu and the target preview are the only sharp things.

| Class | Kind | Holds |
|---|---|---|
| `FocusPull` | pure | progress toward open or closed at 1 per 0.2 s, the smoothstep amount, `at_rest`; a reversal continues from where it is |
| `FocusPullView` | `CanvasLayer` 44 | one full-screen `ColorRect` with `focus_pull.gdshader`: a mip of the screen read with nine taps, and a dim |

`RadialMenuView.set_showing` opens and closes the pull; the view creates it as its own sibling, so it eases back after the view
hides, and each radial menu (the target menu, and the comms menu since T46) carries it. It runs on real frame time, since the tree is
paused: `delta / Engine.time_scale` with process mode always. Layer 44 is above the HUD (40) and the comms panel's subtitles (41) and under the
radial menus and `TargetPreview` (45); the console, debug overlay (50) and pause menu (60) stay sharp. At rest the layer is hidden and
does not process; `settings.target_menu_blur` (0 to 1, default 0.35) scales the radius (up to 3 mip levels) and dim (up to
35 %), and 0 never shows it. T25's fixed 25 % dim is gone. Console: `target_menu.focus`.

**Cost (RX 6950 XT, Forward+).** Open: about 30 more draw calls with the ring and preview (59 to 89 in the dogfight, 102 to 132
in `bench battle 300`), 0.4 to 0.8 ms of GPU, the 144 Hz cap held. Closed: nothing.

### §18.22 The comms menu on the radial framework as built (T46, D54)

D-pad Right (Ctrl) opens the comms menu as a second user of §18.19's framework: the same ring, size and side, T44's focus pull,
and the game paused while it is open.

| Class | Kind | Holds |
|---|---|---|
| `CommsMenu` | pure | a page stack over a `RadialMenu`: `set_root_page`, `open`, `push_page`, `select` (opens an entry's `page`, or returns the entry and closes), `back`, `close`; the wing orders as the first page |
| `CommsMenuDirector` | node under `Main` | pauses on open, owns a `RadialMenuView`, sends the order through `WingDirector.give_order` after resuming, the `comms_menu` provider and the `commsmenu` command |

An entry is `{label, sub?, color?, payload?, page?: {title, entries}}`; a page has one slice per entry and holds at most eight
(M8-T24). The wing orders are listed in the order of their keys: the four of keys 1-4 first (so keys 1-4 mean the same in the ring
as in flight), then DOCK (key 6, left out while no home dock is in range), FORM UP and HOLD POSITION (keys 7 and 8). `Main` calls `adapter.sample_radial` while the comms menu is open,
so the right stick, arrows or mouse point, A selects, B backs (out of the first page it closes), Start hands over to the pause
menu, and the comms key's keyboard edge (Ctrl; `UiCommand.comms_open`, read by `sample_radial`; the opening press is seeded as held)
closes it; D-pad Right does not (M8-T24). The
4 s timer, `comms_pick`/`comms_close` and the adapter's open-menu swallowing are gone: the pad is not read for flight while a radial
menu is open. In a capital the player flies the first page is "Your ship" instead (`OwnShipOrders`, Q207; [flown-capital.md](../capital-ships/flown-capital.md)
§22.18): the hull's own systems, then the selected station or allied capital as one entry that opens its page; a hull with nothing of its own
opens that page at once, or the HUD says there is nothing to order. The target menu and the comms menu refuse to open over each other; a cinematic, a mission's `lock_controls`
or the pilot's death closes the comms menu. A later page of replies is `push_page` (or an entry's `page`); a page with a "none"
entry goes through `RadialMenu.arrange` so "none" takes the down slice (Q44; on an odd ring the first slice past down).
