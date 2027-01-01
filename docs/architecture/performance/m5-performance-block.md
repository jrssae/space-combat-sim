# Architecture: Performance, M5's performance block

Part of [Performance](../performance.md): the M5 performance items L1 to L13 (§18.17, §18.18, §18.23 to §18.26, §18.29).

### §18.17 Row flight: the flight batch without a gather for native pilots (T31, L1)

A ship whose native pilot commands it from the core's row (M4-T33) is no longer gathered in GDScript. `ScsFlightStep` keeps
each slot's body id, a row-mode flag and the assist and propellant flags (set on change), and `step_core` flies every row-mode
slot that has a live command and an active row straight from the core: the pose from the row, `face_dir_b` from the selection
column (only while braking), gravity from the core's sources. GDScript gathers the other ships, a row ship once when it takes
fresh combat commands, and any row ship whose command the core lost. Outputs are read by slot (`FlightBatch.row_of`). At
`battle` 1000 the flight stage fell from 3.89 to 2.45 ms.

### §18.18 The hit resolver walks candidate bolts only (T32, L2)

`ScsSimCore.hit_bolts` takes the broad phase's hull and rock keys, drops spent bolts and each bolt's pair with its own shooter,
and hands back only the bolts left with a pair (in launch order), their columns, and the columns of the hulls those pairs name.
`HitResolver` no longer reads every bolt's and every hull's columns per tick. The faction test and the narrow phase stay in
GDScript (a couple of pairs a tick in a battle). `last_hit` is described when read. At `battle` 1000 the hit stage fell from
1.30 to 1.01 ms.

### §18.23 The ram tracker in native (T33, L3)

`ScsRamTracker` keeps what the ram resolver needs between ticks: contacts, windows and one ram per pair per collision. The
rules are §16 D32's, unchanged; the kernel is `native/src/ram_tracker.rs` (engine-free, under the guard test) and the shell is
`native/src/ram_contacts.rs`. The GDScript `RamTracker` it replaced is gone; `test_ram_tracker` holds the native tracker to its recording (`tests/fixtures/parity/ram_tracker.json`, M9.6-T04).

| Call (once a tick, in order) | Does |
|---|---|
| `contacts(core, shift, delta)` | Reads Jolt's contacts over the core's rigid hull rows, opens and measures windows, notes the pairs Jolt holds. Returns the hull count, the bodies with no acceleration from the flight step, and the hulls whose ram limits it needs |
| `set_accels`, `land(limits)` | GDScript's answers, only when asked: a hull on its own flight model; the limits of a hull with a measured window. `land` returns the contact rams as columns |
| `swept_pairs(core, delta)` | The broad phase's pairs plus Jolt's, with the columns of just the hulls they name |
| `swept_meeting`, `keep_touching` | Per pair the resolver looks at, as before |
| `kicks(ids, dvs)` | What a blast gave each hull this tick (`ScsBlastBatch.take_kicks`): a push without a touch, left out of the change of velocity a ram is measured by |
| `end_tick` | Closes the tick |

`swept_pairs` leaves out a pair Jolt does not hold when the swept test is sure to refuse it: the bounding spheres stay apart
(`kernels::ram::clearly_apart`), or the first hull's sphere cannot reach the second's `ram_bounds` (`cannot_reach`, the box read
from the `Damageable` each tick). Both repeat `_sweep_pair`'s first two rejects in 64 bits with a few centimetres of room, so
they only ever drop a pair whose answer is no ram. A fighter inside a carrier's 614 m bounding sphere but away from its hull no
longer reaches GDScript.

The resolver copies no hull columns per tick. It reads the whole columns only on a tick where a contact ram lands or a ship is
near a rock. The shape-by-shape swept test stays in GDScript (about one pair a tick in the battle).

The rocks' grid (`sweep_cells.rs`, also the hit resolver's): a look walks only between a level's lowest and highest held cell; a
kept grid marks its held cells and lists a sparse level's hulls by x range; only pairs that pass the sphere test are sorted. The
pairs, their order and the work count `visited` are unchanged.

At `battle` 1000 the ram stage fell from 0.58 to 0.23 ms and the hit stage from 1.01 to 0.93 ms. What is left of the ram stage
is mostly the contact read: two engine calls a rigid hull.

### §18.24 The core's sync without per-row allocations (T35, L8 and L9)

The first sync (`ScsSimCore.sync_in`) builds the tick's rows. Until T35 it allocated per row and hashed every id with the
default hasher; now it copies blocks and numbers. Results are unchanged: the same rows in the same order, the recorded
fixtures hold.

| Part | Before | Now |
|---|---|---|
| Names | A lowered `String` cloned per row per sync, a `GString` beside it; names matched by string compare | A row carries `name_ids` (a `u32`); `Rows.names` is a shared `NameTable` (`rows.rs`). A wanted name is looked up once, then numbers are compared. Display names are ids too (`row_name_ids`), resolved only when asked |
| Lookups (`index_rows`) | A fresh map of ranks over every member, three default-hashed maps, a sort of every `(id, row)` pair | The rank is a column beside the rows; the maps use `IdHasher` (`IdMap`, `IdSet` in `row_commands.rs`); the rocks' and mines' pairs are sorted once and merged in (`Rows::index_ids_around`) |
| Rocks and mines | Every column pushed per static per sync | One ready block, built in `set_statics`, appended whole (`Rows::extend_from`) |
| Tier rows | Pushed row by row with a name clone | Appended column by column (`TierRows::append_to`) |
| Activity | A hull with no active marker asked four to seven engine calls every tick | Asked only when its body is touched or first seen, as the markers are since M4-T35b |
| The job's snapshot | `Rows` and `Bolts` cloned whole (new columns each tick) | `clone_from` copies into the columns the snapshot holds |
| `snapshot` | A `StringName` and a `GString` made per row per call | Both columns kept and handed out as copies; made again only when a row's faction or name changed |
| Events (L9) | `note_hull` and `note_selection` walked every member | Members listed by body (`members_by_body`, rebuilt in `set_members`), found by binary search |

Rules that follow from it:

- **Name ids are private to one table.** Compare a row's `name_ids` only with an id from the same rows' table
  (`Rows::name_id`). Id 0 is the empty name and matches nothing. A job's snapshot holds the table its rows were made with.
- **Names are dropped, never renumbered in place.** When the tables hold more than twice the bodies plus 256 names,
  `compact_names` rebuilds them at the start of a first sync, where the rows are made again anyway.
- **The id-hashed maps have no order.** Nothing may iterate `row_of_id`, `touched`, `latest_target` or the tier's `by_body`
  for a result.
- **A hull's activity needs its events.** The core hears a body hidden or shown and a hull destroyed or restored
  (`SimCore._watch`). Code that changes a hull's `destroyed` flag or a body's `process_mode` without one of those must call
  `ContactScan.touch(body)`.
- **The scan's GDScript face is unchanged.** `snapshot` still returns faction names, not indices: `ContactScan` and its
  tests keep their columns, and the kept column removes the per-call cost that indices would have.
- `latest_target` keeps a selection only for a member or a tier row; `set_members` drops the rest.

Readouts: `core.core_sync_us`, `core.snapshot_us`, `core.select_us`; `ScsSimCore.sync_parts_us()` splits the sync into the
tier's step, the bodies, the statics, the tier rows and the lookups. A bench's `summary.json` has their means under `core`.

At `battle` 1000 the native sync fell from 0.72 to 0.26 ms a tick and the tick median from 6.73 to 5.9 ms. What is left of the
sync is the bodies' pose and velocity reads (three engine calls a body in play) and the tier's own step.

### §18.25 The radar's dot buffers filled natively (T34, L5)

The radar's plot has been native since M4-T23; T34 moves the painter's per-contact loop after it.

```
RadarModel.plot            ScsRadarPlot.plot: order, ids, points, ranges, colours, rims, unit points, stalks
RadarModel.dot_buffers     ScsRadarPlot.dot_buffers: plain, rim and backing multimesh buffers (radar_kernel::fill_dots)
HudRadarPainter.paint_radar hands the three buffers to their multimeshes whole; draws the stalks, selection, waypoint
```

- **Buffers come sized for their multimesh.** The painter passes the multimeshes' instance counts; `grown_capacity` keeps
  the size while the dots fit, else doubles or takes the count, and `0` for no dots. The painter sets `instance_count` only
  when it differs and hands the buffer to `RenderingServer.multimesh_set_buffer` with no `resize` or `slice`.
- **Screen placement is native.** `fill_dots` places each unit point on the surface's radar (`centre`, `radius_px`), so the
  painter keeps no per-contact array. The selection and the waypoint diamond are one transform of one point each; the stalks
  are still one transform of the plot's stalk units.
- **`RadarPlot.factions` is built when read** (tests, `to_dots`): `RadarModel.plot` binds the order, the contacts' faction
  indices and the names, and nothing builds the list per frame.
- **The kernel stays engine-free.** `radar_kernel.rs` takes `Vector2` and `Color` builtins beside `Basis` and `Vector3`; the
  guard test lists them.

Readouts: `hud.radar_plot_us` and `hud.radar_paint_us` (smoothed over about twenty frames). At `battle` 1000 the plot call fell
from about 350 to about 100 us a frame and the paint from about 400 to about 110 us.

### §18.26 Flashes and shot sounds culled by range, the flash ring (T37, L6 and L7)

```
ShotCull                 FLASH_RANGE_M 2500, SOUND_RANGE_M 3000; listener(node) = the camera; within(from, at, range)
MuzzleFlashPool.trigger  skips (and counts in `culled`) a flash whose ship is beyond FLASH_RANGE_M of the camera
AudioDirector.play_shot  skips (`shots_culled`) a gun or turret shot beyond SOUND_RANGE_M; takes no voice
MuzzleFlashPool          a ring of CAPACITY slots: head, span, dead slots until the head passes, `_lit` counter
```

- **Why those ranges.** A 1.2 m flash is under a pixel past 2.5 km and its light reaches 10 m; a shot is more than 40 dB down
  past 3 km (inverse distance, 60 m unit size, a 6 km `max_distance` before). Near the player nothing changes. With no
  camera nothing is culled.
- **The ring.** Flashes start in time order, so the oldest are at the head. Full: the head's flash ends and the slot is
  reused; no `remove_at(0)` on four arrays. A flash ended mid-ring (`clear_for`, a ship that left play) leaves a dead slot
  that the head skips later. A flash's age is the pool's clock less its birth, so the pass does not write an age per flash.
  The light cap reads the `_lit` counter, not a scan of the emitters.
- **L7 was done by T19 and T28.** The engine nodes are walked only for granted voices (`engine_frame_work`), the re-rank asks the
  core for ships near the listener; `test_a_frames_engine_work_follows_the_voices_not_the_ships` and `test_engine_voices` pin it.

Readouts: `frame.flashes_culled`, `audio.shots_culled`; the pool's `advance_work` (the ring's span) and `started`/`culled`.

### §18.29 The smaller performance items and the constants table (T36, L12 and L13)

```
ScsSimCore.bolt_quarantine(buffer, last, forward) -> [buffer with the new-occupant slots collapsed, count]   (bolt_kernels::quarantine)
ScsSimCore.constants() -> { "Class.CONST[@module][#size]": value }                                             (constants.rs)
tests/unit/test_native_constants.gd   every entry equals its GDScript twin
```

`BoltSlotQuarantine` keeps its last buffers and calls the kernel; the pass over the slots (a rule of the previous frame's
place, basis and move) is native, computed in 64 bits over the 32-bit rows in the GDScript's order so the draw is unchanged.
Constants a native file copies from GDScript are `pub` and listed in `constants.rs`; adding a mirrored constant means adding it
there. Smaller changes: the tier prunes only when the removal count changed, `AiContext`'s wing setters ignore an equal value
(so the wing director's per-tick assignment no longer pushes every member to native), the far flashes upload once per frame, the
HUD silhouettes are cached, one driver registers the `ai` console entries, `group_levels` is filled in place and the
core-attached contact view carries the broadcast reach.
