extends TestSteps
## The camera rig under an autopilot (M10-T110, Q133), with plain nodes for the ship: the default view looks at the destination
## (chase: the camera orbits the ship to look past it; cockpit: the head turns), the stick leaves the view where it is put, a reset
## puts it back, a change of view starts on the destination again, and the hand-back (`set_look`) eases it to the nose.

const SCENE_PATH: String = "res://src/camera/camera_rig.tscn"
const CHASE_OFFSET: Vector3 = Vector3(0.0, 2.5, 9.0)
const ANCHOR_LOCAL: Vector3 = Vector3(0.0, 0.7, -3.0)
const DT: float = 1.0 / 60.0
## The chase camera looks a few degrees below its orbit's line (it looks at a point ahead of the nose); allow that.
const CHASE_AIM_TOL_DEG: float = 5.0

var world: Node3D
var ship: Node3D
var anchor: Marker3D
var rig: CameraRig
var _camera_default_backup: Variant
var _smoothing_backup: Variant


func before_each() -> void:
	_camera_default_backup = Settings.get_value(&"camera_default")
	_smoothing_backup = Settings.get_value(&"camera_chase_smoothing_s")
	Settings.set_value(&"camera_default", &"chase")
	Settings.set_value(&"camera_chase_smoothing_s", 0.0)
	world = Node3D.new()
	add_child_autofree(world)
	ship = Node3D.new()
	ship.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	world.add_child(ship)
	ship.rotation_degrees = Vector3(0.0, 30.0, 0.0)  # the ship's own frame is not the world's
	ship.position = Vector3(500.0, -40.0, 200.0)
	anchor = Marker3D.new()
	anchor.position = ANCHOR_LOCAL
	ship.add_child(anchor)
	rig = (load(SCENE_PATH) as PackedScene).instantiate() as CameraRig
	world.add_child(rig)
	rig.setup(ship, anchor, CHASE_OFFSET, Callable())


func after_each() -> void:
	Settings.set_value(&"camera_default", _camera_default_backup)
	Settings.set_value(&"camera_chase_smoothing_s", _smoothing_backup)


func _fly(seconds: float, destination: Vector3, stick: Vector2 = Vector2.ZERO, reset: bool = false) -> void:
	for i: int in int(seconds / DT):
		rig.set_autopilot_look(DT, destination, stick, Vector2.ZERO, reset and i == 0)
	for i: int in 30:
		rig._process(0.1)  # the drawn angles catch up with the goal


func _off_aim_deg(camera: Camera3D, destination: Vector3) -> float:
	var forward: Vector3 = -camera.global_basis.z
	return rad_to_deg(forward.angle_to((destination - camera.global_position).normalized()))


func test_the_chase_camera_orbits_the_ship_to_look_past_it_at_the_destination() -> void:
	var destination: Vector3 = ship.global_transform * Vector3(-3000.0, 400.0, 2000.0)  # behind, left and above
	_fly(3.0, destination)
	assert_lt(_off_aim_deg(rig.chase_camera, destination), CHASE_AIM_TOL_DEG, "the chase camera looks at the destination")
	var to_ship: Vector3 = (ship.global_position - rig.chase_camera.global_position).normalized()
	assert_lt(rad_to_deg((-rig.chase_camera.global_basis.z).angle_to(to_ship)), 20.0, "past the ship: it stays in the picture")
	assert_eq(_console("get camera.autopilot_look").lines, PackedStringArray(["camera.autopilot_look = default"]))
	ship.rotate_y(deg_to_rad(40.0))  # the ship turns under it: the view follows the destination
	_fly(3.0, destination)
	assert_lt(_off_aim_deg(rig.chase_camera, destination), CHASE_AIM_TOL_DEG, "it follows as the ship turns")


func test_in_the_cockpit_the_head_turns_toward_the_destination_within_its_limits() -> void:
	rig.set_mode(CameraRig.Mode.COCKPIT)
	var destination: Vector3 = anchor.global_transform * Vector3(1000.0, 300.0, -1000.0)
	_fly(3.0, destination)
	assert_lt(_off_aim_deg(rig.cockpit_camera, destination), 1.0, "the head turns to look at it")
	_fly(3.0, ship.global_transform * Vector3(0.0, 0.0, 5000.0))  # dead astern
	assert_almost_eq(absf(rig.look_goal().x), 135.0, 0.5, "as far round as the head goes")


func test_the_stick_leaves_the_view_put_a_reset_brings_it_back_and_the_hand_back_eases_it_to_the_nose() -> void:
	var destination: Vector3 = ship.global_transform * Vector3(2000.0, 0.0, 0.0)
	_fly(3.0, destination)
	_fly(0.25, destination, Vector2(0.0, 1.0))
	var put: Vector2 = rig.look_goal()
	assert_eq(_console("get camera.autopilot_look").lines, PackedStringArray(["camera.autopilot_look = free"]))
	_fly(2.0, destination)
	assert_eq(rig.look_goal(), put, "let go, the view stays where the pilot put it")
	_fly(3.0, destination, Vector2.ZERO, true)
	assert_lt(_off_aim_deg(rig.chase_camera, destination), CHASE_AIM_TOL_DEG, "the reset puts it back on the destination")
	rig.set_look(DT, false, Vector2.ZERO, Vector2.ZERO)  # handed back
	assert_eq(_console("get camera.autopilot_look").lines, PackedStringArray(["camera.autopilot_look = off"]))
	for i: int in 120:
		rig.set_look(DT, false, Vector2.ZERO, Vector2.ZERO)
	assert_eq(rig.look_goal(), Vector2.ZERO, "normal flight: the view eases back to the nose")


func test_a_change_of_view_starts_on_the_destination_again() -> void:
	var destination: Vector3 = ship.global_transform * Vector3(0.0, 0.0, 3000.0)
	_fly(0.25, destination, Vector2(1.0, 0.0))
	assert_false(rig.autopilot_look.tracking)
	rig.toggle()
	assert_true(rig.autopilot_look.tracking, "the cockpit starts on the destination")
	_fly(3.0, destination)
	assert_almost_eq(absf(rig.look_goal().x), 135.0, 0.5)


func test_a_shot_holds_the_look_and_the_view_after_it_goes_back_to_the_destination() -> void:
	var destination: Vector3 = ship.global_transform * Vector3(2000.0, 0.0, 0.0)
	_fly(0.25, destination, Vector2(-1.0, 0.0))
	var key := func(t: float) -> Dictionary:
		return {"t": t, "position": {"origin": [0.0, 50.0, 0.0]}, "look_at": {"origin": [500.0, -40.0, 200.0]}}
	var made: Dictionary = CinematicShot.from_dict(&"t110_test", {"keys": [key.call(0.0), key.call(2.0)]})
	assert_true(bool(made["ok"]), "the shot parses: %s" % made.get("error", ""))
	rig.play_shot(made["shot"] as CinematicShot, func(_actor: String) -> Variant: return null,
			func(offset: PackedFloat64Array) -> Vector3: return Vector3(offset[0], offset[1], offset[2]))
	assert_true(rig.is_playing_shot())
	var during: Vector2 = rig.look_goal()
	rig.set_autopilot_look(DT, destination, Vector2(1.0, 0.0), Vector2.ZERO, false)
	assert_eq(rig.look_goal(), during, "the shot has the camera")
	rig.stop_shot()
	assert_true(rig.autopilot_look.tracking, "after the shot the default view again")
	_fly(3.0, destination)
	assert_lt(_off_aim_deg(rig.chase_camera, destination), CHASE_AIM_TOL_DEG)
