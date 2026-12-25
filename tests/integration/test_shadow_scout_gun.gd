extends TestSteps
## The Shadow scout's gun when the player flies it: it waits for the fire button, on the pad and the mouse alike; held, its bolts go to
## the selected ship, or the part picked there, within 30 degrees of the bow, and straight ahead otherwise; the HUD says which.


## The devices as the game reads them, with one pad that is always there.
class OnePadSource:
	extends GodotInputSource

	## Past any id a real pad gets (Godot numbers them from 0), so a pad on the desk cannot feed the test.
	const DEVICE: int = 15

	func _pad_ids() -> Array[int]:
		var pads: Array[int] = [DEVICE]
		return pads

	func _pad_guid(_pad: int) -> String:
		return "fakepad0"

	func _pad_name(_pad: int) -> String:
		return "Fake Pad"


const BOLT: StringName = &"shadow_scout_bolt"
const RANGE_M: float = 1500.0

var main: Main = null
var seat: FlownCapital = null
var _shots: int = 0


func before_each() -> void:
	get_tree().paused = false
	_shots = 0


func after_each() -> void:
	if main != null:
		main.debug_fire = false
	DebugConsole.flags.invulnerable = false


func _start(source: InputSource = null) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = source if source != null else FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.player_ship = &"shadow_scout"
	add_child_autofree(main)
	await _ticks(3)
	DebugConsole.flags.invulnerable = true
	seat = main.ship as FlownCapital
	_guns().shot_fired.connect(func(_at: Vector3, weapon: String, ship_id: int) -> void:
		_shots += 1 if ship_id == seat.capital.get_instance_id() and weapon == BOLT else 0)


func _guns() -> CapitalGuns:
	return CapitalGuns.of(main.world)


# The way `off` degrees from the bow toward `side` degrees round it (0: starboard, 90: up), in the ship's frame.
func _way(off: float, side: float) -> Vector3:
	return Vector3(sin(deg_to_rad(off)) * cos(deg_to_rad(side)), sin(deg_to_rad(off)) * sin(deg_to_rad(side)), -cos(deg_to_rad(off)))


# A silent hostile Hyperion that cannot die, `off` degrees from the bow, selected.
func _enemy(off: float, side: float = 0.0) -> CapitalShip:
	var foe: CapitalShip = CapitalShip.create(&"ea_hyperion", Factions.RAIDERS, "TARGET", main.world.rest_velocity())
	main.world.spawn(foe, main.world.to_universe(_at(off, side)), seat.capital.global_basis)
	foe.damageable.hull.max_hp = 1.0e9
	foe.damageable.hull.hp = 1.0e9
	_guns().hold(foe, true)
	_guns().hold_interceptors(foe, true)
	CapitalBeams.of(main.world).hold(foe, true)
	await _ticks(3)
	assert_true(seat.targeting.select_id(foe.targetable.get_instance_id()))
	await _ticks(2)
	return foe


func _at(off: float, side: float) -> Vector3:
	return seat.capital.global_transform * ((_guns().state(_gun())["mount"] as Dictionary)["position"] + RANGE_M * _way(off, side))


func _gun() -> int:
	return _guns().mounts_of(seat.capital)[0]


# The way the gun points now, in the ship's frame, from the rows' azimuth and elevation round its axis.
func _barrel() -> Vector3:
	var s: Dictionary = _guns().state(_gun())
	var m: Dictionary = s["mount"]
	var up: Vector3 = m["axis"]
	var zero: Vector3 = m["zero"]
	var flat: Vector3 = zero * cos(s["azimuth"]) + up.cross(zero) * sin(s["azimuth"])
	return (flat * cos(s["elevation"]) + up * sin(s["elevation"])).normalized()


func _off_deg(way: Vector3) -> float:
	return rad_to_deg(_barrel().angle_to(way))


func test_it_never_fires_by_itself() -> void:
	await _start()
	assert_eq(Array(seat.weapons.mode_names()), ["guns"])
	assert_eq(TurretOrders.weapons_of(seat.capital), 0, "nothing on it fires at will")
	await _enemy(5.0)
	await _ticks(180)
	assert_eq(_shots, 0, "an enemy selected, close and dead ahead")


func test_held_it_strikes_the_target_inside_30_degrees_on_every_side() -> void:
	await _start()
	for side: float in [0.0, 90.0, 180.0, 270.0]:
		var foe: CapitalShip = await _enemy(28.0, side)
		_shots = 0
		await _ticks(30)
		main.debug_fire = true
		await _ticks(100)
		assert_almost_eq(_off_deg(_way(28.0, side)), 0.0, 1.0, "%d: laid on it" % side)
		assert_eq(seat.weapons.bears(), 1)
		var hud: HudFrame = HudLayout.compute(main._build_hud_input())
		assert_eq([hud.charge_text, hud.target_lock_note], ["CHARGE  GUNS IN ARC", "IN ARC"])
		assert_between(_shots, 14, 18, "ten a second")
		assert_lt(foe.damageable.hull.hp, foe.damageable.hull.max_hp, "%d: struck" % side)
		main.debug_fire = false
		foe.queue_free()
		await _ticks(3)


func test_outside_30_degrees_or_with_no_target_its_bolts_go_straight_ahead() -> void:
	await _start()
	main.debug_fire = true
	await _ticks(60)
	assert_gt(_shots, 5, "with nothing selected")
	assert_almost_eq(_off_deg(Vector3.FORWARD), 0.0, 0.1)
	assert_eq(seat.weapons.bears(), -1)
	assert_eq(HudLayout.compute(main._build_hud_input()).charge_text, "CHARGE  GUNS")
	for side: float in [0.0, 90.0, 200.0]:
		var foe: CapitalShip = await _enemy(33.0, side)
		_shots = 0
		await _ticks(100)
		assert_gt(_shots, 13, "it fires on")
		assert_almost_eq(_off_deg(Vector3.FORWARD), 0.0, 0.1, "%d: straight ahead" % side)
		var hud: HudFrame = HudLayout.compute(main._build_hud_input())
		assert_eq([seat.weapons.bears(), hud.charge_text, hud.target_lock_note], [0, "CHARGE  GUNS OUT OF ARC", "OUT OF ARC"])
		assert_eq(foe.damageable.hull.hp, foe.damageable.hull.max_hp)
		foe.queue_free()
		await _ticks(3)


func test_it_goes_for_the_part_picked() -> void:
	await _start()
	var foe: CapitalShip = await _enemy(10.0)
	foe.global_basis = foe.global_basis.rotated(foe.global_basis.y.normalized(), PI / 2.0)  # its flank to the scout: bow and stern far apart
	SimCore.touch_moved(foe)
	var picked: Array[Vector3] = []
	for key: String in ["", "engines", "bridge"]:
		assert_true(seat.targeting.select_subsystem(key) or key.is_empty(), key)
		await _ticks(40)
		var to: Vector3 = seat.targeting.selected_readout().aim_position()
		var from: Vector3 = seat.capital.global_transform * ((_guns().state(_gun())["mount"] as Dictionary)["position"] as Vector3)
		assert_almost_eq(_off_deg(seat.capital.global_basis.transposed() * (to - from)), 0.0, 0.7, "aimed at %s" % key)
		picked.append(foe.to_local(to))
	assert_gt(picked[0].distance_to(picked[1]), 50.0, "the engines are not its middle")


func test_the_pad_and_the_mouse_fire_it_alike() -> void:
	var source := OnePadSource.new()
	await _start(source)
	await _enemy(10.0)
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	var pad := InputEventJoypadButton.new()
	pad.device = OnePadSource.DEVICE
	pad.button_index = PadLayout.button_index(PadLayout.active, JOY_BUTTON_A) as JoyButton
	var fired: Array[int] = []
	for button: InputEvent in [mouse, pad]:
		_shots = 0
		button.set("pressed", true)
		Input.parse_input_event(button)
		Input.flush_buffered_events()
		await _ticks(60)
		fired.append(_shots)
		var up: InputEvent = button.duplicate()
		up.set("pressed", false)
		Input.parse_input_event(up)
		Input.flush_buffered_events()
		await _ticks(20)
		_shots = 0
		await _ticks(40)
		assert_eq(_shots, 0, "let go: it stops")
	assert_between(fired[0], 8, 11)
	assert_between(fired[1], fired[0] - 1, fired[0] + 1, "the same from the pad")
