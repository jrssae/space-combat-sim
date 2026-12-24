extends TestSteps
## No motion blur on the frames after a cut, on the real main scene: whatever makes the drawn view jump (a shot's start and end, a
## cut inside a shot, the pause backdrop, cockpit and chase, a change of ship, a respawn, any teleport of the ship) blanks the
## blur for the frames that would smear one view into the other, and it is back right after. A fast turn or fly-by keeps it.

const STRENGTH: float = 0.5
## Frames the blur may take to come back after a cut: its own blank frames, and a rebase that follows a respawn.
const BACK_WITHIN: int = 20

## Notes the blur's strength and the drawn camera of every frame, after everything else has run.
class Recorder:
	extends Node
	var post: PostEffects
	var frames: Array[Dictionary] = []

	func _init() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		process_priority = 1_000_000

	func _process(_delta: float) -> void:
		var camera: Camera3D = get_viewport().get_camera_3d()
		frames.append({"strength": post.blur_effect().strength, "camera": camera, "at": camera.global_transform})

var main: Main
var recorder: Recorder
var _backup: Dictionary = {}


func before_each() -> void:
	get_tree().paused = false
	for key: StringName in [&"motion_blur", &"motion_blur_strength", &"camera_default", FreeFlightShips.SETTING]:
		_backup[key] = Settings.get_value(key)
	Settings.set_value(&"motion_blur", true)
	Settings.set_value(&"motion_blur_strength", STRENGTH)
	Settings.set_value(&"camera_default", &"chase")
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 1
	add_child_autofree(main)
	recorder = Recorder.new()
	recorder.post = main.space_environment.post_effects
	add_child_autofree(recorder)
	await _settle()


func after_each() -> void:
	get_tree().paused = false
	for key: StringName in _backup:
		Settings.set_value(key, _backup[key])


# Lets the blur come back and stay for a while, so each cut starts from a blurring picture.
func _settle() -> void:
	var steady: int = 0
	for i: int in 300:
		await get_tree().process_frame
		steady = steady + 1 if recorder.post.blur_effect().strength == STRENGTH else 0
		if steady >= 5:
			return


func _frames(n: int) -> void:
	recorder.frames.clear()
	while recorder.frames.size() < n:
		await get_tree().process_frame


# Makes a cut and checks the frames drawn after it.
func _assert_sharp_cut(what: String, cut: Callable) -> void:
	await _settle()
	assert_eq(recorder.post.blur_effect().strength, STRENGTH, "%s: blurring before it" % what)
	recorder.frames.clear()
	cut.call()
	while recorder.frames.size() < BACK_WITHIN:
		await get_tree().process_frame
	assert_eq(recorder.frames[0]["strength"], 0.0, "%s: the first frame is not smeared" % what)
	assert_eq(recorder.frames[1]["strength"], 0.0, "%s: nor the second" % what)
	assert_eq(recorder.frames[-1]["strength"], STRENGTH, "%s: and the blur is back" % what)


# A shot on the player's ship: each take a point `takes[k]` (and `drift` metres on by its end) in the ship's frame.
func _play(takes: Array, take_s: float, loop: bool = false, drift: Vector3 = Vector3.ZERO) -> void:
	var made: Array = []
	for at: Vector3 in takes:
		var keys: Array = []
		for t: float in [0.0, take_s]:
			var p: Vector3 = at + drift * (t / take_s)
			keys.append({"t": t, "position": {"actor": "player", "offset": [p.x, p.y, p.z]},
					"look_at": {"actor": "player", "offset": [0, 0, 0]}})
		made.append({"keys": keys})
	var read: Dictionary = CinematicShot.from_dict(&"test", {"takes": made, "loop": loop})
	assert_true(read["ok"], str(read.get("error", "")))
	main.camera_rig.play_shot(read["shot"], func(_actor: String) -> Variant: return main.ship.global_transform, Callable())


# The first frame drawn after the camera jumped by itself, as an index into the recorder's frames; -1 when it never did.
func _wait_for_jump(jump_m: float) -> int:
	recorder.frames.clear()
	for i: int in 2000:
		await get_tree().process_frame
		var n: int = recorder.frames.size()
		for k: int in range(maxi(1, n - 3), n - 1):
			var a: Transform3D = recorder.frames[k - 1]["at"]
			var b: Transform3D = recorder.frames[k]["at"]
			if a.origin.distance_to(b.origin) > jump_m:
				return k
	return -1


func test_a_shots_start_another_shot_and_its_end() -> void:
	await _assert_sharp_cut("a shot's start", _play.bind([Vector3(60, 20, 0)], 100.0))
	await _assert_sharp_cut("a shot cut to another", _play.bind([Vector3(-40, 30, 50)], 100.0))
	await _assert_sharp_cut("a shot's end", main.camera_rig.stop_shot)


func test_a_cut_inside_a_shot() -> void:
	_play([Vector3(60, 20, 0), Vector3(-40, 30, 50)], 1.0)
	await _settle()
	var at: int = await _wait_for_jump(20.0)
	assert_gt(at, 0, "the shot cut to its second take")
	if at < 1:
		return
	assert_eq(recorder.frames[at - 1]["strength"], STRENGTH, "the first take's last frame blurs")
	assert_eq(recorder.frames[at]["strength"], 0.0, "the second take's first frame does not")
	assert_eq(recorder.frames[at + 1]["strength"], 0.0)


func test_a_looping_shot_that_starts_its_only_take_again() -> void:
	_play([Vector3(60, 20, 0)], 1.0, true, Vector3(0, 0, 50))
	await _settle()
	var at: int = await _wait_for_jump(20.0)
	assert_gt(at, 0, "the take started again")
	if at < 1:
		return
	assert_eq(recorder.frames[at]["strength"], 0.0, "its first frame is not smeared")
	assert_eq(recorder.frames[at + 1]["strength"], 0.0)


func test_cockpit_and_chase() -> void:
	await _assert_sharp_cut("chase to cockpit", main.camera_rig.set_mode.bind(CameraRig.Mode.COCKPIT))
	await _assert_sharp_cut("cockpit to chase", main.camera_rig.set_mode.bind(CameraRig.Mode.CHASE))


func test_the_pause_backdrops_start_and_end() -> void:
	await _assert_sharp_cut("the backdrop's start", func() -> void:
		get_tree().paused = true
		main.camera_rig.start_backdrop(30.0, 8.0))
	assert_true(main.camera_rig.is_backdrop_running())
	await _assert_sharp_cut("the backdrop's end", func() -> void:
		main.camera_rig.stop_backdrop()
		get_tree().paused = false)


func test_a_change_of_ship_flying_and_paused() -> void:
	await _assert_sharp_cut("a change of ship", func() -> void:
		assert_eq(main.ship_swap.swap_to(&"ea_thunderbolt"), ""))
	await _assert_sharp_cut("a change of ship while paused", func() -> void:
		get_tree().paused = true
		assert_eq(main.ship_swap.swap_to(&"starfury_aurora"), ""))


func test_a_respawn_and_a_teleport_nobody_tells_the_camera_of() -> void:
	main.ship.global_position += Vector3(900, 0, 0)
	await _assert_sharp_cut("a respawn", main.respawn)
	for mode: CameraRig.Mode in [CameraRig.Mode.CHASE, CameraRig.Mode.COCKPIT]:
		main.camera_rig.set_mode(mode)
		await _assert_sharp_cut("a teleport in the %s view" % CameraRig.mode_name(mode), func() -> void:
			main.ship.reset_to(Transform3D(main.ship.global_basis, main.ship.global_position + Vector3(0, 60, 0))))


func test_a_camera_outside_the_rig() -> void:
	var other := Camera3D.new()
	other.position = Vector3(300, 0, 0)
	main.add_child(other)
	await _assert_sharp_cut("a camera of another system", other.make_current)


func test_a_fast_turn_and_a_fast_flight_keep_their_blur() -> void:
	await _settle()
	recorder.frames.clear()
	var from: Transform3D = main.camera_rig.active_camera().global_transform
	for i: int in 30:
		main.ship.angular_velocity = main.ship.global_basis.y * 3.0
		main.ship.linear_velocity = -main.ship.global_basis.z * 1500.0
		await _ticks(1)
	var to: Transform3D = main.camera_rig.active_camera().global_transform
	assert_gt(rad_to_deg(from.basis.z.angle_to(to.basis.z)), 45.0, "the view turned fast")
	assert_gt(from.origin.distance_to(to.origin), 300.0, "and moved fast")
	for f: Dictionary in recorder.frames:
		if f["strength"] != STRENGTH:
			fail_test("a frame of a fast turn lost its blur")
			return
	pass_test("every frame blurred")
