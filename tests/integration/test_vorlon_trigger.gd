extends TestSteps
## The trigger of a Vorlon ship the player flies, through the real scene, by the mouse and by a pad: a tap puts the main beam on as the button
## comes up and the next puts it off; a button held down holds the green beams between the prongs up and the shield with them, spends
## no charge, and lets go without a shot; held while the main beam burns it puts that off first. The shield stops what comes from ahead
## and nothing from abeam or astern, and the HUD says that it stands. Any other ship's trigger is as it was.

const BIG: Array[StringName] = [&"vorlon_destroyer", &"vorlon_heavy_cruiser"]
const HOLD_TICKS: int = 30


class OnePadSource:
	extends GodotInputSource

	## Past any id a real pad gets, so a pad on the desk cannot feed the test.
	const DEVICE: int = 15

	func _pad_ids() -> Array[int]:
		return [DEVICE] as Array[int]

	func _pad_guid(_pad: int) -> String:
		return "fakepad0"

	func _pad_name(_pad: int) -> String:
		return "Fake Pad"


var main: Main = null
var by_pad: bool = false


func before_all() -> void:
	ControlProfiles.store.default_profile().apply_to_input_map()


func before_each() -> void:
	get_tree().paused = false


func after_each() -> void:
	for pad: bool in [false, true]:
		by_pad = pad
		_fire(false)
	main = null


func _fly(type: StringName, pad: bool = false) -> void:
	by_pad = pad
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	var source := OnePadSource.new()
	source.keyboard_mouse_enabled = true
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.player_ship = type
	add_child_autofree(main)
	await _ticks(3)
	_hull().invulnerable = true


func _fire(down: bool) -> void:
	var event: InputEvent = null
	if by_pad:
		event = InputEventJoypadButton.new()
		event.device = OnePadSource.DEVICE
		(event as InputEventJoypadButton).button_index = JOY_BUTTON_A
		(event as InputEventJoypadButton).pressed = down
	else:
		event = InputEventMouseButton.new()
		(event as InputEventMouseButton).button_index = MOUSE_BUTTON_LEFT
		(event as InputEventMouseButton).pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _tap() -> void:
	_fire(true)
	await _ticks(4)
	assert_false(_burns(), "nothing while the button is still down")
	_fire(false)
	await _ticks(3)


func _seat() -> FlownCapital:
	return main.ship as FlownCapital


func _burns() -> bool:
	return _seat().weapons.beams_on() if _seat() != null else main.cannon.is_beam_lit()


func _charge() -> float:
	return _seat().weapons.readiness() if _seat() != null else main.cannon.charge_fraction()


func _body() -> Node3D:
	return main.ship.flown_body()


func _hull() -> Damageable:
	return Damageable.of(_body())


func _hud() -> String:
	return HudLayout.compute(main._build_hud_input()).charge_text


func _green_beams() -> int:
	return BeamDraw.attach(main.world).gather_lines(_body()).size()


# What the shield leaves of a bolt of 100 points from `toward` (the ship's frame, its nose -Z).
func _shot(toward: Vector3) -> float:
	var info := HitInfo.new(_body().get_instance_id(), 0, &"shadows", 100.0, _body().global_position, _body().global_basis * toward.normalized(), 0.0,
			HitInfo.CAUSE_BOLT)
	_hull().apply_hit(info)
	return info.damage


const WARSHIPS: Array = [[&"vorlon_destroyer", false], [&"vorlon_destroyer", true], [&"vorlon_heavy_cruiser", false], [&"vorlon_heavy_cruiser", true]]
const FIGHTER: Array = [[&"vorlon_fighter", false], [&"vorlon_fighter", true]]


func test_a_tap_fires_as_the_button_comes_up_and_the_next_puts_it_off(p: Array = use_parameters(WARSHIPS)) -> void:
	await _fly(p[0], p[1])
	assert_false(_burns())
	assert_eq(_green_beams(), 0, "nothing stands before a shot")
	await _tap()
	assert_true(_burns(), "on, with the button let go")
	await _ticks(20)
	assert_lt(_charge(), 1.0, "it burns its charge")
	_fire(true)
	await _ticks(4)
	assert_true(_burns(), "it burns on while the button is down")
	_fire(false)
	await _ticks(3)
	assert_false(_burns(), "and the next tap puts it off")


func test_a_tap_of_the_fighters_is_one_shot_with_its_shield_and_no_other_follows(p: Array = use_parameters(FIGHTER)) -> void:
	await _fly(p[0], p[1])
	var shots: Array[int] = [0]
	main.cannon.shot_fired.connect(func(_muzzle: int, _at: Vector3) -> void: shots[0] += 1)
	await _tap()
	assert_eq([shots[0], _burns(), _green_beams()], [1, true, 4])
	assert_lt(_shot(Vector3.FORWARD), 60.0, "the shield stands with it")
	await _ticks(240)  # past the gun's 3 s
	assert_eq([shots[0], _burns(), _green_beams()], [1, false, 0], "over by itself")
	assert_eq(_shot(Vector3.FORWARD), 100.0)
	await _tap()
	assert_eq(shots[0], 2)
	_fire(true)
	await _ticks(HOLD_TICKS)
	assert_eq([_burns(), _green_beams()], [false, 4], "held: the shield, and no shot")
	_fire(false)
	await _ticks(3)
	assert_eq([shots[0], _green_beams()], [2, 0])


func test_a_held_button_holds_the_shield_up_without_a_shot_or_any_charge(p: Array = use_parameters(WARSHIPS + FIGHTER)) -> void:
	await _fly(p[0], p[1])
	var shots: Array[int] = [0]
	if _seat() == null:
		main.cannon.shot_fired.connect(func(_muzzle: int, _at: Vector3) -> void: shots[0] += 1)
	_fire(true)
	await _ticks(10)
	assert_eq(_green_beams(), 0, "it may still be a tap")
	await _ticks(HOLD_TICKS)
	assert_eq(_green_beams(), 4, "one from each prong")
	assert_string_contains(_hud(), "SHIELD UP")
	await _ticks(120)
	assert_eq([_burns(), _green_beams(), shots[0]], [false, 4, 0], "it stands on, and nothing fires")
	assert_eq(_charge(), 1.0, "at no cost")
	var bare: float = 100.0
	assert_lt(_shot(Vector3.FORWARD), 0.6 * bare, "from ahead")
	assert_lt(_shot(Vector3(0.9, 0.0, -1.0)), 0.6 * bare, "and from 42 degrees off the nose")
	for from: Vector3 in [Vector3(1.2, 0.0, -1.0), Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.BACK]:
		assert_eq(_shot(from), bare, "from %s it does its whole damage" % from)
	_fire(false)
	await _ticks(3)
	assert_eq([_burns(), _green_beams(), shots[0]], [false, 0, 0], "letting go is no shot")
	assert_false(_hud().contains("SHIELD"))
	assert_eq(_shot(Vector3.FORWARD), bare, "and the shield is gone with it")
	assert_lt(CapitalBeams.of(main.world).lines_last if CapitalBeams.of(main.world) != null else 0, 1)


func test_a_hold_while_the_main_beam_burns_puts_it_off_first(p: Array = use_parameters(WARSHIPS)) -> void:
	await _fly(p[0], p[1])
	await _tap()
	await _ticks(60)
	assert_true(_burns())
	_fire(true)
	await _ticks(HOLD_TICKS)
	assert_false(_burns(), "off")
	assert_eq(_green_beams(), 4, "and the shield in its place")
	var left: float = _charge()
	assert_lt(left, 1.0)
	await _ticks(90)
	assert_gt(_charge(), left, "the charge fills up meanwhile")
	_fire(false)
	await _ticks(5)
	assert_false(_burns(), "it does not light again by itself")
	await _tap()
	assert_true(_burns(), "a tap does that")


## What takes the ship out of its pilot's hands lets the shield go.
func test_controls_taken_away_let_the_shield_go(type: StringName = use_parameters([&"vorlon_destroyer", &"vorlon_fighter"])) -> void:
	await _fly(type)
	_fire(true)
	await _ticks(HOLD_TICKS)
	assert_eq(_green_beams(), 4)
	var key := func(t: float) -> Dictionary:
		return {"t": t, "position": {"origin": [0.0, 50.0, 0.0]}, "look_at": {"origin": [500.0, -40.0, 200.0]}}
	main.camera_rig.play_shot(CinematicShot.from_dict(&"still", {"keys": [key.call(0.0), key.call(60.0)]})["shot"], func(_actor: String) -> Variant: return null,
			func(at: PackedFloat64Array) -> Vector3: return Vector3(at[0], at[1], at[2]))
	await _ticks(3)
	assert_true(main.camera_rig.is_playing_shot())
	assert_eq(_green_beams(), 0)
	main.camera_rig.stop_shot()
	_fire(false)
	await _ticks(5)
	assert_false(_burns(), "and its release then is no tap")


func test_the_hull_does_not_heal_while_the_shield_is_held_up(type: StringName = use_parameters(BIG)) -> void:
	await _fly(type)
	var recovery: CapitalRecovery = CapitalRecovery.of(main.world)
	assert_false(recovery.state(_seat().capital)["paused"])
	_fire(true)
	await _ticks(HOLD_TICKS)
	assert_true(recovery.state(_seat().capital)["paused"])
	_fire(false)
	await _ticks(3)
	assert_false(recovery.state(_seat().capital)["paused"])


## An enemy near makes a captain raise the green beams, never the pilot's own ship.
func test_an_enemy_near_raises_nothing_by_itself() -> void:
	await _fly(&"vorlon_destroyer")
	assert_true(_exec("spawn raider").ok)
	await _ticks(2)
	(main.ships.alive(ShipPool.DEFAULT_TYPE)[0] as Combatant).ship.reset_to(_body().global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -2500.0)))
	await _ticks(120)
	assert_eq(_green_beams(), 0)


## On any other warship a press is a press: the beams go on as the button goes down, however long it stays there.
func test_another_ships_beams_go_on_with_the_press() -> void:
	await _fly(&"minbari_sharlin")
	_fire(true)
	await _ticks(3)
	assert_true(_burns())
	await _ticks(HOLD_TICKS)
	assert_true(_burns())
	_fire(false)
	await _ticks(3)
	assert_true(_burns())
