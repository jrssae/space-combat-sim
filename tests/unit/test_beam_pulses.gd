extends GutTest
## The bright pulses that travel along a beam, looks alone: where they are on a long and a short line, that the Drakh raider's weapon
## and its carrier's pods alone have them, and what `BeamDraw` draws for such a line and for a plain one beside it.

const RAIDER: String = "res://assets/weapons/drakh_raider_beam.tres"
const POD: String = "res://assets/weapons/drakh_pod_beam.tres"

var _draw: BeamDraw


func before_each() -> void:
	var world := Node3D.new()
	add_child_autofree(world)
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.make_current()
	_draw = BeamDraw.attach(world)


func _line(length_m: float, on_s: float, pulses: bool, strikes: bool) -> BeamDraw.Line:
	var spec := load(RAIDER) as WeaponSpec
	var line := BeamDraw.Line.new(Vector3(0.0, -50.0, 0.0), Vector3(0.0, -50.0, -length_m), spec.bolt_color, spec.beam_width_m, spec.beam_core_color)
	line.on_s = on_s
	if pulses:
		line.pulse_m = spec.beam_pulse_m
		line.pulse_spacing_m = spec.beam_pulse_spacing_m
		line.pulse_mps = spec.beam_pulse_mps
		line.strike_m = spec.beam_strike_m if strikes else 0.0
	return line


func test_the_drakh_raiders_weapon_and_the_carriers_pods_alone_have_pulses() -> void:
	var with_pulses: Array[String] = []
	for file: String in DirAccess.get_files_at(WeaponSpec.WEAPON_DIR):
		var path: String = "%s/%s" % [WeaponSpec.WEAPON_DIR, file.trim_suffix(".remap")]
		var spec := load(path) as WeaponSpec if path.ends_with(".tres") else null
		if spec == null:
			continue
		if spec.has_beam_pulses():
			with_pulses.append(path)
		else:
			assert_eq([spec.beam_pulse_m, spec.beam_pulse_spacing_m, spec.beam_pulse_mps], [0.0, 0.0, 0.0], path)
			assert_true(spec.beam_strike_m == 0.0 or spec.beam_kind == WeaponSpec.BEAM_PULSED, "%s: a steady beam has no strike to draw" % path)
			assert_true(spec.beam_flash_color.a > 0.0 or spec.beam_gather_width_m <= 0.0, "%s: the ball where gathering beams meet has its own color" % path)
			assert_true(spec.beam_flash_m > 0.0 or spec.beam_flash_color.a <= 0.0, "%s: a flash's color, and no flash" % path)
	with_pulses.sort()
	assert_eq(with_pulses, [POD, RAIDER] as Array[String])


func test_a_pod_fires_the_raiders_kind_of_beam_as_strong_as_the_bolts_before_it() -> void:
	var pod := load(POD) as WeaponSpec
	var raider := load(RAIDER) as WeaponSpec
	for what: StringName in [&"beam_kind", &"bolt_color", &"beam_core_color", &"beam_flash_color", &"beam_pulse_m", &"beam_pulse_mps"]:
		assert_eq(pod.get(what), raider.get(what), what)
	assert_gt(pod.beam_width_m, raider.beam_width_m, "two barrels of a bigger gun")
	var bolts := load("res://assets/weapons/drakh_pulse.tres") as WeaponSpec
	assert_eq([pod.role, pod.beam_range_m, pod.turret_traverse_deg_s], [bolts.role, bolts.turret_range_m, bolts.turret_traverse_deg_s])
	var per_s: float = pod.beam_dps * pod.beam_on_s / (pod.shot_interval_s + pod.beam_charge_s)
	assert_almost_eq(per_s, bolts.damage * bolts.barrels / bolts.shot_interval_s, 0.1, "hull points a second")


func test_two_to_four_pulses_are_under_way_at_any_range_it_fires_at() -> void:
	var spec := load(RAIDER) as WeaponSpec
	for length: float in [400.0, 1500.0, 3000.0, spec.beam_range_m]:
		var under_way: float = length / BeamPulses.spacing(length, spec.beam_pulse_spacing_m)
		assert_between(under_way, 2.0, 4.0, "%.0f m" % length)


func test_the_first_pulse_leaves_as_the_beam_goes_on_and_arrives_after_its_way() -> void:
	assert_eq(BeamPulses.sent(0.0, 1300.0, 2600.0), 0.0)
	assert_lt(BeamPulses.arrived(3900.0, 1.4, 1300.0, 2600.0), 0.0, "on its way")
	assert_almost_eq(BeamPulses.arrived(3900.0, 1.5, 1300.0, 2600.0), 0.0, 1e-9, "3 900 m at 2 600 m/s")
	assert_almost_eq(BeamPulses.arrived(3900.0, 2.0, 1300.0, 2600.0), 1.0, 1e-9, "the next half a second later")


func test_a_line_with_pulses_is_drawn_apart_from_the_steady_ones() -> void:
	_draw.set_lines([_line(3000.0, 1.0, false, false)])
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq([_draw.sustained_shown, _draw.pulsing_shown, _draw.strikes_shown], [2, 0, 0], "a steady line as ever")
	_draw.set_lines([_line(3000.0, 1.0, false, false), _line(3000.0, 1.0, true, true), _line(5000.0, 1.0, true, false)])
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq([_draw.sustained_shown, _draw.pulsing_shown, _draw.strikes_shown], [2, 4, 1], "one of the two strikes something")
	assert_eq(_draw.lines_shown().size(), 3)
	_draw.set_lines([])
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq([_draw.sustained_shown, _draw.pulsing_shown, _draw.strikes_shown], [0, 0, 0])


func test_a_pulse_that_struck_flashes_there_once_and_fades() -> void:
	var line := BeamDraw.Line.new(Vector3.ZERO, Vector3(0.0, 0.0, -500.0), Color(2.0, 1.0, 0.5), 3.0)
	line.strike_m = 80.0
	_draw.add_line(line)
	_draw._process(0.1)
	assert_eq([_draw.pulsed_shown, _draw.strikes_shown], [2, 1], "the pulse and its strike")
	var early: PackedFloat32Array = _draw._strikes.multimesh.buffer
	_draw._process(0.2)
	var late: PackedFloat32Array = _draw._strikes.multimesh.buffer
	assert_eq([early[3], early[7], early[11]], [0.0, 0.0, -500.0], "where it struck")
	assert_lt(late[15], early[15], "it fades with its pulse")
	assert_between(late[16], early[16] + 0.01, 0.99, "it sinks, and no second one comes")
	_draw._process(0.2)
	assert_eq([_draw.pulsed_shown, _draw.strikes_shown], [0, 0])


func test_a_pulsed_weapon_held_on_as_a_steady_line_strikes_too_and_keeps_throwing_sparks() -> void:
	var line := BeamDraw.Line.new(Vector3.ZERO, Vector3(0.0, 0.0, -500.0), Color(2.0, 1.0, 0.5), 3.0)
	line.strike_m = 80.0
	line.on_s = 1.25 * BeamDraw.STEADY_STRIKE_S
	_draw.set_lines([line])
	_draw._process(0.0)
	assert_eq([_draw.sustained_shown, _draw.strikes_shown], [2, 1], "the line and its strike")
	assert_between(_draw._strikes.multimesh.buffer[16], 1.25, 1.35, "one flare over, the second begun")


func test_a_far_beam_is_drawn_no_thinner_than_its_weapon_says() -> void:
	var camera := Camera3D.new()
	add_child_autofree(camera)
	camera.make_current()
	var thin := BeamDraw.Line.new(Vector3(-100.0, 0.0, -5000.0), Vector3(100.0, 0.0, -5000.0), Color.RED, 3.0)
	var broad := BeamDraw.Line.new(Vector3(-100.0, 0.0, -5000.0), Vector3(100.0, 0.0, -5000.0), Color.RED, 3.0)
	broad.least_px = 2.0 * BeamDraw.MIN_PX
	_draw.set_lines([thin, broad] as Array[BeamDraw.Line])
	_draw._process(0.016)
	var buffer: PackedFloat32Array = _draw._sustained.multimesh.buffer
	var across := func(k: int) -> float: return Vector3(buffer[20 * k], buffer[20 * k + 4], buffer[20 * k + 8]).length()
	assert_gt(across.call(0), 3.0, "wider than it is, to be seen from 5 km")
	assert_almost_eq(across.call(2), 2.0 * across.call(0), 1e-3)


func test_nothing_to_draw_writes_nothing() -> void:
	var line: BeamDraw.Line = _line(3000.0, 1.0, false, false)
	_draw.set_lines([line] as Array[BeamDraw.Line])
	_draw._process(0.016)
	assert_eq(_draw._sustained.multimesh.visible_instance_count, 2)
	_draw.set_lines([] as Array[BeamDraw.Line])
	_draw._process(0.016)
	assert_eq(_draw._sustained.multimesh.visible_instance_count, 0, "the frame after the last beam hides it")
	assert_eq(_draw.sustained_shown, 0)
	_draw._sustained.multimesh.visible_instance_count = 1  # only to see whether it is written
	_draw._process(0.016)
	assert_eq(_draw._sustained.multimesh.visible_instance_count, 1, "an empty frame after an empty one writes nothing")
	_draw.add_pulse(Vector3.ZERO, Vector3(0.0, 0.0, -100.0), Color.WHITE, 1.0)
	_draw._process(0.016)
	assert_eq(_draw._pulsed.multimesh.visible_instance_count, 2, "the next shot is drawn at once")
	assert_eq(_draw._sustained.multimesh.visible_instance_count, 0)
