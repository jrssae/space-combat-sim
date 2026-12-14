class_name AiDriverTick
extends Node
## What every `AiPilotDriver` shares in a physics tick (architecture §15.3, §17.4): the think-rate and nearest-k settings, the
## player as seen this tick, the frame's brain host, batch and scan, the work counts and the think time, all static. The
## driver (the class everyone names, `AiPilotDriver.player`, `AiPilotDriver.thinks_native()`) extends it, so its per-tick
## reads of these stay direct. A static belongs here when every driver and the batch read it; nothing here touches one
## driver's state. `think_us()` is wall-clock time, a profiling readout, never gameplay time.

const RATE_SETTINGS: Array[StringName] = [&"ai_think_rate", &"ai_think_near_m", &"ai_think_far_hz", &"ai_nearest_k",
		&"ai_nearest_static_k"]

# The think-time sums for `think_us`.
static var _think_frame: int = -1
static var _think_sum_us: int = 0
static var _think_last_us: int = 0
## The player's ship (`ShipAssembly` registers it through `register_player`), for the think rate's distance rule.
## Null: no player. Cleared when that ship leaves the tree, so a finished scene's player never counts.
static var player: Combatant = null
# Work counts of the latest tick the drivers ran: thinks near and far, held ticks, contacts handed to a brain.
static var _count_frame: int = -1
static var _thinks_near: int = 0
static var _thinks_far: int = 0
static var _held: int = 0
static var _tiered: int = 0
static var _contacts_max: int = 0
static var _thinks_native: int = 0
static var _thinks_fallback: int = 0
static var _rows_events: int = 0
# The host and batch of this physics frame (`_frame_host`).
static var _lookup_frame: int = -1
static var _frame_host_cached: Object = null
static var _frame_batch: BrainBatch = null
# The think-rate and nearest-k settings, read on first use and again after any of them changes.
static var _settings_read: bool = false
static var _rate_on: bool = true
static var _near_sq: float = 4.0e6
static var _far_hz: float = 20.0
static var _nearest_k: int = 12
static var _nearest_static_k: int = 4
# The player as seen at the start of this physics tick.
static var _player_frame: int = -1
static var _player_for: Combatant = null
static var _player_live: bool = false
static var _player_at: Vector3 = Vector3.ZERO
# `settings.friendly_fire` as last read, kept current through `Settings.changed` (read once per think otherwise).
static var _friendly_fire: int = -1
# The frame's shared scan as the rows path took it (the first driver of a frame builds it).
static var _scan_frame: int = -1
static var _frame_scan: ContactScan = null


## The tick's frame for the hosted drivers: `[player live, player position, think rate on, near distance squared,
## far period in ticks]`, as every driver's step reads them.
static func driver_frame() -> Array:
	if not _settings_read:
		_read_settings()
	var live: bool = player != null and is_instance_valid(player.ship) and player.damageable != null \
			and player.damageable.is_active()
	return [live, player.ship.global_position if live else Vector3.ZERO, _rate_on, _near_sq, far_period()]


## Physics ticks between a far ship's thinks: `ai_think_far_hz` a second of sim time, whatever the sim speed.
static func far_period() -> int:
	if not _settings_read:
		_read_settings()
	return AiThinkRate.period_ticks(_far_hz, SimClock.ticks_per_second())


## Drivers whose step the native host decides now.
static func hosted() -> int:
	var batch: BrainBatch = _frame_batch if _frame_batch != null and is_instance_valid(_frame_batch) else null
	return batch.hosted_count() if batch != null else 0


## Adds a rows batch's counts to the tick's: thinks near and far, declined thinks (each held, as a far-rate tick
## is), the most contacts a think saw, the drivers it handed an event, and the hosted drivers that held.
static func add_rows_counts(near: int, far: int, declined: int, contacts: int, events: int, held_hosted: int = 0,
		tiered_hosted: int = 0) -> void:
	_roll_counts()
	_tiered += tiered_hosted
	_rows_events += events
	_thinks_near += near
	_thinks_far += far
	_thinks_native += near + far
	_thinks_fallback += declined
	_held += declined + held_hosted
	_contacts_max = maxi(_contacts_max, contacts)


# A native pilot's think that did not happen (declined, or no core): the GDScript objects hold only a mirror, so this tick
# is held, as a far-rate tick is, and the think waits for the next one.
static func _hold_declined() -> void:
	_roll_counts()
	_thinks_fallback += 1
	_count_held()


## Wall-clock microseconds every driver's `step` took in the last complete physics tick (the console's `ai.think_us`).
static func think_us() -> int:
	return _think_last_us


## Wall-clock microseconds every driver's `step` has taken so far in the current physics tick (`PerfProbe`).
static func think_us_this_tick() -> int:
	return _think_sum_us if _think_frame == Engine.get_physics_frames() else 0


## Makes `c` the player AI ships measure their think rate from, until its ship leaves the tree.
static func register_player(c: Combatant) -> void:
	player = c
	c.ship.tree_exited.connect(func() -> void:
		if player == c:
			player = null)


## How many AI ships near the player thought in the latest tick the drivers ran.
static func thinks_near() -> int:
	return _thinks_near


## How many AI ships far from the player (or with no player alive) thought in the latest tick the drivers ran.
static func thinks_far() -> int:
	return _thinks_far


## How many AI ships held their last command in the latest tick the drivers ran.
static func held() -> int:
	return _held


## How many AI ships thought in the native brains in the latest tick the drivers ran.
static func thinks_native() -> int:
	return _thinks_native


## How many hosted AI ships the host left alone in the latest tick because they fly as low-attention tier rows.
static func tiered() -> int:
	return _tiered


## How many native pilots the host declined in the latest tick (the rows moved under the frame's scan, or the ship had no
## row): each held its last command for that tick, as a held think does, so its brain never ran on a stale mirror.
static func thinks_fallback() -> int:
	return _thinks_fallback


## How many drivers the latest tick's rows batch handed an event.
static func rows_events() -> int:
	return _rows_events


## How many AI ships fly their native pilot's command from the core's row.
static func row_commands() -> int:
	var sim: SimCore = SimCore.current()
	return int(sim.core.live_commands()) if sim != null and sim.core != null else 0


## The most contacts any AI ship scored and avoided in the latest tick the drivers ran.
static func contacts_max() -> int:
	return _contacts_max


## Starts the tick's work counts afresh (the batch calls it every tick, so a tick with no think reads zero, not the last
## tick's counts).
static func roll_counts() -> void:
	_roll_counts()


# Starts the work counts afresh on the first driver of a tick.
static func _roll_counts() -> void:
	var frame: int = Engine.get_physics_frames()
	if frame != _count_frame:
		_count_frame = frame
		_thinks_near = 0
		_thinks_far = 0
		_held = 0
		_tiered = 0
		_contacts_max = 0
		_thinks_native = 0
		_thinks_fallback = 0
		_rows_events = 0


static func _count_think(near: bool) -> void:
	_roll_counts()
	if near:
		_thinks_near += 1
	else:
		_thinks_far += 1


static func _count_held() -> void:
	_roll_counts()
	_held += 1


# Whether a live player flies within `ai_think_near_m` of `ship`.
static func _player_near(ship: Node3D) -> bool:
	var frame: int = Engine.get_physics_frames()
	if frame != _player_frame or _player_for != player:
		_player_frame = frame
		_player_for = player
		_player_live = player != null and is_instance_valid(player.ship) and player.damageable != null \
				and player.damageable.is_active()
		if _player_live:
			_player_at = player.ship.global_position
	return _player_live and ship.global_position.distance_squared_to(_player_at) <= _near_sq


static func _read_settings() -> void:
	_settings_read = true
	_rate_on = bool(Settings.get_value(&"ai_think_rate"))
	var near_m: float = float(Settings.get_value(&"ai_think_near_m"))
	_near_sq = near_m * near_m
	_far_hz = float(Settings.get_value(&"ai_think_far_hz"))
	_nearest_k = int(Settings.get_value(&"ai_nearest_k"))
	_nearest_static_k = int(Settings.get_value(&"ai_nearest_static_k"))
	NativeBrains.set_settings(_nearest_k, _nearest_static_k)


## Adds wall-clock microseconds to this tick's think time (the `BrainBatch`'s native call); a readout only.
static func add_think_time(us: int) -> void:
	_add_think_time(us)


# The tick's brain host and batch for the drivers' physics steps, looked up once a physics frame (a hand-driven step
# looks them up itself).
static func _frame_host() -> Object:
	var frame: int = Engine.get_physics_frames()
	if frame != _lookup_frame:
		_lookup_frame = frame
		var tree := Engine.get_main_loop() as SceneTree
		_frame_host_cached = NativeBrains.host(tree)
		_frame_batch = BrainBatch.for_tree(tree)
	return _frame_host_cached


static func _add_think_time(us: int) -> void:
	var frame: int = Engine.get_physics_frames()
	if frame != _think_frame:
		_think_last_us = _think_sum_us if _think_frame >= 0 else 0
		_think_sum_us = 0
		_think_frame = frame
	_think_sum_us += us


