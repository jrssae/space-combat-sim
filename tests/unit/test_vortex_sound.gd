extends GutTest
## A jump vortex's sounds (`VortexSound`): a gate's lamps, the opening, the hum while it stands open, the close, and the ships that go
## through; a point has no lamps, a muted opening is silent, and the hum never outlasts its vortex.

const STEP_S: float = 0.1


func after_each() -> void:
	JumpVortex.forced_level = -1


func _vortex(own: bool) -> JumpVortex:
	var vortex: JumpVortex = JumpVortex.create({}, own)
	add_child_autofree(vortex)
	vortex.set_physics_process(false)
	return vortex


# Runs the opening until `until_s` of its age.
func _run(vortex: JumpVortex, until_s: float) -> void:
	while vortex.is_active() and vortex.age_s < until_s:
		vortex.advance(STEP_S)


func test_every_sound_is_built() -> void:
	for sound: StringName in VortexSound.NAMES:
		assert_not_null(VortexSound.stream(sound), "%s (run scripts/gen_assets.sh, then import)" % sound)
	assert_eq(VortexSound.stream(VortexSound.HELD).loop_mode, AudioStreamWAV.LOOP_FORWARD, "the hum loops")


func test_a_gate_is_heard_from_its_lamps_to_its_close_either_way() -> void:
	for direction: JumpVortex.Direction in [JumpVortex.Direction.ARRIVAL, JumpVortex.Direction.DEPARTURE]:
		var vortex: JumpVortex = _vortex(false)
		var sound: VortexSound = vortex.sound
		vortex.open(direction, 4.0, GateActivation.DURATION_S)
		_run(vortex, 0.5)
		assert_eq(sound.played, {VortexSound.LIGHTS: 1}, "the lamps")
		_run(vortex, vortex.timing.lead_s + 0.2)
		assert_eq(sound.played.get(VortexSound.OPEN), 1, "the opening, with the flash")
		assert_false(sound.played.has(VortexSound.HELD))
		_run(vortex, vortex.timing.open_at_s + 1.0)
		assert_true(sound._held.playing, "the hum while it is open")
		assert_false(sound.played.has(VortexSound.CLOSE))
		_run(vortex, vortex.timing.close_from_s + 0.8)
		assert_eq(sound.played.get(VortexSound.CLOSE), 1, "the close")
		assert_false(sound._held.playing, "the hum is gone")
		_run(vortex, INF)
		assert_eq(sound.played, {VortexSound.LIGHTS: 1, VortexSound.OPEN: 1, VortexSound.HELD: 1, VortexSound.CLOSE: 1}, "each once")


func test_a_ships_own_point_has_no_lamps_and_a_stopped_one_no_hum() -> void:
	var vortex: JumpVortex = _vortex(true)
	vortex.open(JumpVortex.Direction.ARRIVAL, 10.0)
	_run(vortex, vortex.timing.open_at_s + 1.0)
	assert_false(vortex.sound.played.has(VortexSound.LIGHTS))
	assert_true(vortex.sound._held.playing)
	vortex.stop()
	assert_false(vortex.sound._held.playing, "taken back by its pool: silent")


func test_a_collapse_ends_the_hum_and_sounds_the_close() -> void:
	var vortex: JumpVortex = _vortex(true)
	vortex.open(JumpVortex.Direction.ARRIVAL, 10.0)
	_run(vortex, vortex.timing.open_at_s + 1.0)
	vortex.collapse(&"test")
	vortex.advance(STEP_S)
	assert_eq(vortex.sound.played.get(VortexSound.CLOSE), 1)
	assert_false(vortex.sound._held.playing)


func test_ships_are_heard_going_in_and_coming_out_a_group_as_one() -> void:
	for direction: JumpVortex.Direction in [JumpVortex.Direction.ARRIVAL, JumpVortex.Direction.DEPARTURE]:
		var vortex: JumpVortex = _vortex(true)
		vortex.open(direction, 10.0)
		_run(vortex, vortex.timing.open_at_s + 0.5)
		for _i: int in 6:
			vortex.sound_passage(Vector3(5.0, 0.0, 0.0))
		var name_of: StringName = VortexSound.PASSAGE[direction]
		assert_eq(name_of, &"hyperspace_leave" if direction == JumpVortex.Direction.ARRIVAL else &"hyperspace_enter")
		assert_eq(vortex.sound.played.get(name_of), 1, "a group is one sound")
		_run(vortex, vortex.age_s + VortexSound.PASSAGE_GAP_S + STEP_S)
		vortex.sound_passage(Vector3.ZERO)
		assert_eq(vortex.sound.played.get(name_of), 2, "the next ship is its own")


func test_a_muted_opening_is_silent() -> void:
	var vortex: JumpVortex = _vortex(true)
	vortex.muted = true
	vortex.open(JumpVortex.Direction.ARRIVAL, 2.0)
	_run(vortex, vortex.timing.open_at_s + 0.5)
	vortex.sound_passage(Vector3.ZERO)
	_run(vortex, INF)
	assert_eq(vortex.sound.played, {})
