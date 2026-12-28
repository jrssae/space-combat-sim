extends GutTest
## The light a heavy beam throws on the hulls about its ends (`BeamLights`): one light where it leaves its ship, one where it strikes, both
## in the beam's color and fading with it, and none for a beam that asks for none.

var _rig: LightRig
var _draw: BeamDraw


func before_each() -> void:
	_rig = LightRig.new()
	var star := DirectionalLight3D.new()
	star.name = "KeyStar"
	_rig.add_child(star)
	add_child_autofree(_rig)
	_draw = BeamDraw.new()
	add_child_autofree(_draw)


func _line(light_m: float, strike_m: float) -> BeamDraw.Line:
	var line := BeamDraw.Line.new(Vector3.ZERO, Vector3(0.0, 0.0, -1000.0), Color(4.0, 2.0, 1.0), 6.0)
	line.light_m = light_m
	line.light_energy = 50.0
	line.strike_m = strike_m
	return line


func test_a_lit_pulse_lights_both_its_ends_and_goes_dark_with_it() -> void:
	_draw.add_line(_line(300.0, 80.0))
	_draw._process(0.04)
	assert_eq([_draw._lights.lit, _rig.candidate_count()], [2, 2])
	var ends: Array[LightEmitter] = _draw._lights._emitters
	assert_almost_eq(ends[0].position, Vector3(0.0, 0.0, -300.0 * BeamLights.OFF), Vector3.ONE * 1e-3, "ahead of the muzzle")
	assert_almost_eq(ends[1].position, Vector3(0.0, 0.0, -1000.0 + 300.0 * BeamLights.OFF), Vector3.ONE * 1e-3, "before the hull it struck")
	assert_eq([ends[0].color, ends[0].omni_range], [Color(1.0, 0.5, 0.25), 300.0])
	assert_almost_eq(ends[0].energy, 45.0, 1e-3, "a tenth of its time gone")
	_draw._process(0.5)
	assert_eq([_draw._lights.lit, _rig.candidate_count()], [0, 0])
	assert_eq(ends[0].energy, 0.0)


func test_one_that_strikes_nothing_lights_its_ship_alone_and_a_plain_one_none() -> void:
	_draw.add_line(_line(300.0, 0.0))
	_draw.add_line(_line(0.0, 80.0))
	_draw._process(0.04)
	assert_eq([_draw._lights.lit, _rig.candidate_count()], [1, 1])
