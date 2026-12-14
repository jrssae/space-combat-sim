extends GutTest
## The lane run's parity recording (M10-T115): the gate's line-up and run-in (`GateLineUp`, `GateFacing`, `GateAutopilot`)
## moved from GDScript into the native core (`native/src/lane_run.rs`, `ScsLaneRun`), which the brains' job flies a departing
## AI ship with and the player's gate autopilot calls. Before the GDScript went, a recorder ran the GDScript answers for 300
## seeded poses (`tests/fixtures/parity/lane_run.json`, recorded at 1cdae73f); the native-backed functions must give the same.
## The inputs are stored as numbers, so every platform feeds the same poses.

const FILE: String = "lane_run"
## The two paths round the same maths in f32 and f64: commands match to this, per number; speeds to this share of their size.
const COMMAND_TOLERANCE: float = 2e-3
const SPEED_TOLERANCE: float = 1e-4


func _cases() -> Array:
	var cases: Variant = ParityFixture.stored(FILE, "cases")
	assert_not_null(cases, "the lane run is recorded (%s.json)" % FILE)
	return cases if cases is Array else []


static func _v3(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


static func _basis(a: Array) -> Basis:
	return Basis(Vector3(float(a[0]), float(a[1]), float(a[2])), Vector3(float(a[3]), float(a[4]), float(a[5])),
			Vector3(float(a[6]), float(a[7]), float(a[8])))


static func _cap(a: Array) -> ShipCapability:
	var c := ShipCapability.new()
	c.a_main = float(a[0])
	c.a_retro = float(a[1])
	c.a_rcs = Vector2(float(a[2]), float(a[3]))
	c.rate_max_rad = Vector3(float(a[4]), float(a[5]), float(a[6]))
	return c


static func _cmd(c: FlightCommand) -> Array:
	return [c.main_left, c.main_right, c.retro_left, c.retro_right, c.strafe.x, c.strafe.y, c.rot.x, c.rot.y, c.rot.z,
			1.0 if c.brake else 0.0]


# A stored float: -1 stands for INF (the recorder could not store it).
static func _stored(value: Variant) -> float:
	var f: float = float(value)
	return INF if f == -1.0 else f


static func _close(got: float, want: float, tolerance: float, relative: bool) -> bool:
	if is_inf(want) or is_inf(got):
		return got == want
	return absf(got - want) <= tolerance * (maxf(1.0, absf(want)) if relative else 1.0)


# The native answers for every recorded case, keyed like the recording.
func _answers(c: Dictionary) -> Dictionary:
	var cap: ShipCapability = _cap(c["cap"])
	var local: Vector3 = _v3(c["local"])
	var lv: Vector3 = _v3(c["lv"])
	var lane := Vector2(float(c["lane"][0]), float(c["lane"][1]))
	var gate := Transform3D(_basis(c["gate_basis"]), _v3(c["gate_origin"]))
	var basis: Basis = _basis(c["basis"])
	var velocity: Vector3 = _v3(c["velocity"])
	var reverse: bool = c["reverse"]
	var speed: float = float(c["speed"])
	var open_in: float = _stored(c["open_in"])
	var position: Vector3 = _v3(c["position"])
	var up: Vector3 = _v3(c["up"])
	var mouth := VortexFit.new()
	mouth.mouth_half_width_m = float(c["mouth"][0])
	mouth.mouth_radius_m = float(c["mouth"][1])
	var axis: Vector3 = (gate.basis * Vector3.BACK).normalized()
	var centre: Vector3 = gate * Vector3(lane.x, lane.y, 0.0)
	# `run_in_command` reads the ship's pose off its node; the recorder's node was not yet in the tree, so it was recorded with
	# the ship at the origin, unturned, and is fed that pose here.
	var body := Node3D.new()
	add_child_autofree(body)
	body.global_transform = Transform3D.IDENTITY
	return {
		"out_command": _cmd(GateLineUp.command(gate, local, velocity, basis, lane, speed, mouth, cap, reverse)),
		"out_run_in_command": _cmd(GateLineUp.run_in_command(centre, axis, local, body, velocity, speed, open_in,
				bool(c["hold_short"]), cap, bool(c["paced"]))),
		"out_run_in": _cmd(GateAutopilot.run_in(position, velocity, basis, centre, axis, up, open_in, cap, reverse)),
		"out_follow_axis": _cmd(GateAutopilot.follow_axis(position, velocity, basis, centre, axis, up, speed, cap, reverse)),
		"out_line_up": _cmd(GateAutopilot.line_up(position, velocity, basis, _v3(c["target"]), cap, float(c["arrive"]))),
		"out_line_up_velocity": GateLineUp.line_up_velocity(local, lv, lane, speed, mouth, cap),
		"out_stop_speed": GateLineUp.stop_speed_mps(absf(local.z), cap),
		"out_mouth_brake": GateLineUp.mouth_brake_mps(mouth, lane, cap),
		"out_run_in_cap": GateFacing.run_in_cap_mps(-local.z, absf(local.x) / 900.0 * PI, cap),
		"out_onto_lane_cap": GateFacing.onto_lane_cap_mps(-local.z, absf(local.y), cap),
		"out_lateral_pull": GateFacing.lateral_pull(Vector3(local.x, local.y, 0.0), cap),
		"out_target": GateLineUp.line_up_target_of(local, lane),
		"out_flows_in": GateLineUp.flows_in(local, lv, lane, mouth),
	}


func test_the_native_lane_run_matches_the_recorded_gdscript_line_up() -> void:
	var cases: Array = _cases()
	assert_eq(cases.size(), 300, "every seeded pose is recorded")
	var off: Dictionary = {}  # output -> its first case off the recording
	for i: int in cases.size():
		var c: Dictionary = cases[i]
		var got: Dictionary = _answers(c)
		for key: String in got.keys():
			if off.has(key):
				continue
			var ok: bool = true
			var value: Variant = got[key]
			if value is Array:
				for k: int in (value as Array).size():
					ok = ok and _close(float(value[k]), float(c[key][k]), COMMAND_TOLERANCE, false)
			elif value is Vector3:
				var want: Vector3 = _v3(c[key])
				for k: int in 3:
					ok = ok and _close(value[k], want[k], SPEED_TOLERANCE, true)
			elif value is bool:
				ok = value == bool(c[key])
			else:
				ok = _close(float(value), _stored(c[key]), SPEED_TOLERANCE, true)
			if not ok:
				off[key] = "case %d: got %s, recorded %s" % [i, str(value), str(c[key])]
	assert_eq(off, {}, "every native answer matches the GDScript recording")
