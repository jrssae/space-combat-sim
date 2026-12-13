class_name FlightModelCase
extends GutTest
## The shared setup of the flight model tests: the ShipSpec and thruster layout, the model built from them, the values derived
## from them, and the command builders and simulation helpers the tests share.

const SPEC_PATH: String = "res://assets/ships/starfury_aurora.tres"
const FIXTURE: String = "res://tests/fixtures/hardpoints_nominal.json"
const DT: float = 1.0 / 60.0
const EPS: float = 1e-6
## Absolute slack for float32 force/torque sums of ~1e6 (ulp 0.25).
const SUM_TOL: float = 2.0
const DEG_PER_S: float = PI / 180.0

var spec: ShipSpec
var layout: ThrusterLayout
var model: FlightModel

# Derived from spec + layout.
var main_t: float  # N per main nozzle
var retro_t: float  # N per retro nozzle
var yaw_lever: float  # Σ x_i over the right mains = torque_axis(R_MAIN).y, m
var rt_torque: float  # yaw torque of RT alone, N·m (nose left, +y)
var rb_torque: float  # yaw torque of RB alone, N·m (nose right, -y)


func before_each() -> void:
	spec = load(SPEC_PATH) as ShipSpec
	assert_not_null(spec, "ShipSpec resource loads")
	layout = ThrusterLayout.load_file(FIXTURE)
	assert_true(layout.valid, layout.error)
	model = FlightModel.new(spec, layout)
	main_t = spec.pod_main_thrust
	retro_t = spec.pod_retro_thrust
	yaw_lever = layout.torque_axis(ThrusterLayout.Group.R_MAIN).y
	rt_torque = main_t * yaw_lever
	rb_torque = retro_t * layout.torque_axis(ThrusterLayout.Group.R_RETRO).y


# --- helpers ---------------------------------------------------------------------------------------------------------


func _cmd() -> FlightCommand:
	return FlightCommand.new()


func _triggers(left: float, right: float) -> FlightCommand:
	var cmd := FlightCommand.new()
	cmd.main_left = left
	cmd.main_right = right
	return cmd


func _bumpers(left: float, right: float) -> FlightCommand:
	var cmd := FlightCommand.new()
	cmd.retro_left = left
	cmd.retro_right = right
	return cmd


func _rot(x: float, y: float, z: float) -> FlightCommand:
	var cmd := FlightCommand.new()
	cmd.rot = Vector3(x, y, z)
	return cmd


func _strafe(x: float, y: float) -> FlightCommand:
	var cmd := FlightCommand.new()
	cmd.strafe = Vector2(x, y)
	return cmd


func _random_cmd(rng: RandomNumberGenerator) -> FlightCommand:
	var cmd := FlightCommand.new()
	cmd.main_left = rng.randf()
	cmd.main_right = rng.randf()
	cmd.retro_left = rng.randf()
	cmd.retro_right = rng.randf()
	cmd.strafe = Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
	cmd.rot = Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
	cmd.brake = rng.randf() < 0.2
	return cmd


func _mode(assist_on: bool) -> String:
	return "(assist on)" if assist_on else "(assist off)"


## One tick from rest with no environment.
func _run(cmd: FlightCommand, assist_on: bool) -> FlightOutput:
	return model.compute(cmd, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, assist_on, DT)


## Lets the pod-yaw smoothing converge with the body already at the commanded rate, then returns one more tick
## at exactly that rate (so `tau_des` is zero and only feed-forward and trim remain).
func _settle(cmd: FlightCommand, assist_on: bool, seconds: float = 3.0) -> FlightOutput:
	var w := Vector3.ZERO
	for _tick: int in int(round(seconds / DT)):
		var out: FlightOutput = model.compute(cmd, Vector3.ZERO, w, Vector3.ZERO, assist_on, DT)
		w = out.rate_target_b
	return model.compute(cmd, Vector3.ZERO, w, Vector3.ZERO, assist_on, DT)


## Semi-implicit Euler on the yaw axis only: `w += torque_b / inertia * dt`. Returns the final body rate `w`
## (float, y), the integrated `heading` (rad), the `last` output and how many ticks broke the pilot's ceiling.
func _simulate_yaw(cmd: FlightCommand, seconds: float, w_y: float, assist_on: bool) -> Dictionary:
	var w := Vector3(0.0, w_y, 0.0)
	var heading: float = 0.0
	var violations: int = 0
	var last: FlightOutput = null
	var pilot_levels: PackedFloat64Array = [cmd.main_right, cmd.main_left, cmd.retro_right, cmd.retro_left]
	for _tick: int in int(round(seconds / DT)):
		last = model.compute(cmd, Vector3.ZERO, w, Vector3.ZERO, assist_on, DT)
		for group: int in ThrusterLayout.GROUP_COUNT:
			if last.group_levels[group] > pilot_levels[group] + 1e-9:
				violations += 1
		w += last.torque_b / spec.inertia * DT
		heading += w.y * DT
	return {"w": w.y, "heading": heading, "last": last, "violations": violations}


## Semi-implicit Euler on all three axes with attitude: `w += torque_b / inertia * dt`, then the body turns by
## `w * dt` (body frame, so `B = B * R`). `face_world` (World frame, zero = none) is converted to the body frame each
## tick, as the Ship does. Returns the final body rate `w`, the final nose error (rad), when the nose first came within
## 2 deg (`aligned_at`, s, -1 if never), from then on the worst error (`worst_after`) and how far the error ever grew
## back from its smallest value (`rebound`, rad: overshoot), and when |w| first fell below 0.5 deg/s (`stopped_at`).
func _simulate_attitude(cmd: FlightCommand, face_world: Vector3, w0: Vector3, assist_on: bool, seconds: float) -> Dictionary:
	var b := Basis.IDENTITY
	var w: Vector3 = w0
	var aligned_at: float = -1.0
	var stopped_at: float = -1.0
	var worst_after: float = 0.0
	var error: float = 0.0
	var closest: float = INF
	var rebound: float = 0.0
	for tick: int in int(round(seconds / DT)):
		cmd.face_dir_b = b.transposed() * face_world
		var out: FlightOutput = model.compute(cmd, Vector3.ZERO, w, Vector3.ZERO, assist_on, DT)
		w += out.torque_b / spec.inertia * DT
		if not w.is_zero_approx():
			b = (b * Basis(w.normalized(), w.length() * DT)).orthonormalized()
		var t: float = float(tick + 1) * DT
		if not face_world.is_zero_approx():
			error = (-b.z).angle_to(face_world)
			if aligned_at < 0.0 and error < 2.0 * DEG_PER_S:
				aligned_at = t
			if aligned_at >= 0.0:
				worst_after = maxf(worst_after, error)
				closest = minf(closest, error)
				rebound = maxf(rebound, error - closest)
		if stopped_at < 0.0 and w.length() < 0.5 * DEG_PER_S:
			stopped_at = t
	return {"w": w, "error": error, "aligned_at": aligned_at, "worst_after": worst_after, "stopped_at": stopped_at,
			"rebound": rebound}


func _assert_levels_almost(got: PackedFloat64Array, expected: Array[float], tolerance: float, text: String) -> void:
	assert_eq(got.size(), expected.size(), text)
	for i: int in mini(got.size(), expected.size()):
		assert_almost_eq(got[i], expected[i], tolerance, "%s [%d]" % [text, i])


func _assert_levels_within_pilot(out: FlightOutput, cmd: FlightCommand, text: String = "") -> void:
	var pilot_levels: PackedFloat64Array = [cmd.main_right, cmd.main_left, cmd.retro_right, cmd.retro_left]
	for group: int in ThrusterLayout.GROUP_COUNT:
		assert_lte(out.group_levels[group], pilot_levels[group] + 1e-9, "%s stays at or below the pilot's level %s" % [ThrusterLayout.group_name(group), text])
		assert_gte(out.group_levels[group], 0.0, "%s never negative %s" % [ThrusterLayout.group_name(group), text])
	for entry: Dictionary in out.nozzle_forces:
		var group: int = entry["group"]
		assert_lte(entry["level"] as float, pilot_levels[group] + 1e-9, "%s nozzle level within its trigger %s" % [entry["name"], text])
