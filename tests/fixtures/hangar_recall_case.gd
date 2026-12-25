class_name HangarRecallCase
extends TestSteps
## The shared setup of the recall tests: the player flies a carrier in the real main scene, alone but for its craft, and sends
## them out and calls them home, at rest or under way.

const SPEED_UP: float = 8.0
## Far enough above the station and its traffic that a ship on its mains meets nothing.
const CLEAR_M: float = 60000.0
const Order = CarrierWing.Order

var main: Main = null
var cap: CapitalShip = null
var wings: CarrierWings = null
## Every ram since the start, with what the craft was doing.
var rams: PackedStringArray = []
var _turning: bool = false
var _turn_from_s: float = 0.0


func before_each() -> void:
	get_tree().paused = false
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	_turning = false
	DebugConsole.flags.invulnerable = false


func _start(type: StringName) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.player_ship = type
	add_child_autofree(main)
	await _ticks(3)
	for c: Combatant in main.ships.alive():
		if c != main.combatant:
			main.ships.release(c)
	cap = (main.ship as FlownCapital).capital
	wings = cap.hangar.wings
	main.ship.reset_to(Transform3D(main.ship.global_basis, main.ship.global_position + Vector3.UP * CLEAR_M))
	await _ticks(3)
	rams.clear()
	RamResolver.current().ram_resolved.connect(_on_ram)


func _on_ram(info: HitInfo) -> void:
	var hit := instance_from_id(info.target_id) as Node
	var craft: Node = hit if hit is Ship or hit == null else hit.get_parent()
	rams.append("%.1f s: %s <- %s, %.0f m/s, phase %d, swinging %s" % [SimClock.now(), HitResolver.name_of(info.target_id), HitResolver.name_of(info.shooter_id),
			info.relative_speed_mps, cap.hangar._rows.phase_of(craft.get_instance_id() if craft != null else 0), cap.hangar._motion.swinging])


# Flies until `done` says so, at most `seconds`.
func _fly(seconds: float, done: Callable = Callable()) -> void:
	var before: Array = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds and not (done.is_valid() and bool(done.call())):
		_steer()
		await get_tree().physics_frame
	Engine.physics_ticks_per_second = before[0]
	Engine.time_scale = before[1]
	Engine.max_physics_steps_per_frame = before[2]


# While `_turning`: the helm hard over for two seconds, then half a minute straight on, again and again.
func _steer() -> void:
	var input := main.input_source as FakeInputSource
	if _turning and fmod(SimClock.now() - _turn_from_s, 32.0) < 2.0:
		input.hold(&"yaw_right")
	else:
		input.release_all()


# Everybody launched and in place round the ship, so that a recall always finds them alike.
func _all_out() -> void:
	await _fly(240.0, func() -> bool: return not cap.hangar.is_launching())
	await _fly(6.0)
	await _fly(40.0, func() -> bool: return wings.formed_up().x == wings.formed_up().y)


# Everyone out and recalled together, `rounds` times over, with the ship at rest or on its mains and `turning` meanwhile.
func _rounds(rounds: int, throttle: float, turning: bool, within_s: float) -> void:
	var full: int = cap.hangar.fighters_aboard()
	assert_gt(full, 0, "fighters aboard")
	for k: int in rounds:
		main.debug_throttle = 0.0
		assert_eq(wings.launch(), full, "round %d: every fighter is told to go" % k)
		await _all_out()
		assert_eq(cap.hangar.out_count(), full, "round %d: all out" % k)
		main.debug_throttle = throttle
		assert_true(bool(wings.give(-1, Order.RECALL)["ok"]))
		await _fly(12.0)
		_turning = turning
		_turn_from_s = SimClock.now()
		await _fly(within_s, func() -> bool: return cap.hangar.out_count() == 0)
		_turning = false
		assert_eq([cap.hangar.fighters_aboard(), cap.hangar.out_count()], [full, 0], "round %d: every one is home (rams: %s)" % [k, rams])
	assert_eq(cap.hangar.recoveries, rounds * full)
