extends TestSteps
## Every kind of sound in the world carries alike (`SoundReach`), on the real main scene: at its level as far as 4 km from the player,
## softer at 6 km, and nothing, with no voice taken, past 8 km. A gate's opening is heard from afar, also by one who comes near later.

const TOL_DB: float = 0.6
const AT_M: Array[float] = [1000.0, 3900.0, 6000.0, 8300.0]
const WAITS: float = 0.05

var main: Main = null


func before_each() -> void:
	get_tree().paused = false
	CapitalHangar.stocked_on_spawn = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.waves_auto_start = false
	main.raider_pool_size = 2
	add_child_autofree(main)
	await _ticks(3)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	CapitalHangar.stocked_on_spawn = true
	DebugConsole.flags.invulnerable = false


func _heard(voice: AudioStreamPlayer3D) -> float:
	return HeardLevel.of(voice, main.audio.ear.camera_distance_to(voice.global_position))


func _ahead(metres: float) -> Vector3:
	return main.ship.global_position - main.ship.global_basis.z * metres


# A Hyperion's voice for each of her events, asked for by the event itself.
func _capital_events(cap: CapitalShip) -> Dictionary:
	var id: int = cap.get_instance_id()
	var at: Vector3 = cap.global_position
	var door := cap.bay_doors.values()[0] as BayDoorNode
	return {
		"heavy gun": func() -> void: CapitalGuns.of(main.world).shot_fired.emit(at, "ea_plasma_heavy", id),
		"beam": func() -> void: CapitalBeams.of(main.world).events.started.emit(at, "ea_particle_cannon", id, true),
		"torpedo": func() -> void: CapitalGuns.of(main.world).missile_launched.emit(at, "ea_torpedo", id),
		"interceptor": func() -> void: CapitalGuns.of(main.world).pulse_fired.emit(at, "ea_interceptor", id),
		"launch": func() -> void: cap.hangar.launched.emit(_craft_at(at)),
		"home": func() -> void:
			main.audio._capitals._home_at.clear()
			cap.hangar.docked.emit(_craft_at(at)),
		"bay door": func() -> void: door.moving.emit(true, at),
		"death": func() -> void:
			main.director.last_blast_position = at
			main.director.capital_destroyed.emit(cap, null),
	}


var _craft: Ship = null


func _craft_at(at: Vector3) -> Ship:
	_craft.global_position = at
	return _craft


func test_every_event_is_as_loud_at_4_km_as_beside_the_player_and_silent_past_8() -> void:
	var cap: CapitalShip = CapitalShip.create(&"ea_hyperion", Factions.EARTH_ALLIANCE, "Test", main.world.rest_velocity())
	main.world.spawn(cap, main.world.to_universe(_ahead(1000.0)))
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalBeams.of(main.world).hold(cap, true)
	DebugConsole.registry.execute("spawn raider idle 400")
	await _ticks(2)
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	_craft = raider.ship
	_craft.process_mode = Node.PROCESS_MODE_DISABLED
	cap.process_mode = Node.PROCESS_MODE_DISABLED
	var kinds: Dictionary = {}
	for metres: float in AT_M:
		var at: Vector3 = _ahead(metres)
		cap.global_position = at
		var events: Dictionary = _capital_events(cap)
		events.merge({
			"fighter's gun": func() -> void: raider.cannon.shot_fired.emit(0, at),
			"hit": func() -> void: main.audio._on_hit(HitInfo.new(1, 2, Factions.RAIDERS, 1.0, at)),
			"explosion": func() -> void: main.audio.play(&"explosion", at),
			"mine": func() -> void: main.director.mine_exploded.emit(at),
			"station's gun": func() -> void: main.audio._on_grid_sound(at, &"station_grid_heavy_gun", 0.0, 1.0, 77),
			"turret": func() -> void: main.audio._on_turret_fired(at, &"freighter_turret_gun", 78, 0),
		})
		for kind: String in events:
			main.audio.voices.stop_all()
			main.audio._capitals.weapons._held.clear()
			await wait_seconds(WAITS)
			for _i: int in 3:
				main.audio.voices.update(1.0)  # no crowd is left
			(events[kind] as Callable).call()
			var playing: Array = main.audio.voices.all().filter(func(v: AudioStreamPlayer3D) -> bool: return v.playing)
			var heard: float = _heard(playing[0]) if playing.size() == 1 else SoundReach.SILENT_DB
			(kinds.get_or_add(kind, []) as Array).append(heard)
	for kind: String in kinds:
		var at_m: Array = kinds[kind]
		gut.p("%-14s 1 km %6.1f  3.9 km %6.1f  6 km %6.1f  8.3 km %6.1f dB" % ([kind] + at_m))
		assert_gt(float(at_m[0]), 0.0, "%s is heard at 1 km" % kind)
		assert_almost_eq(float(at_m[1]), float(at_m[0]), TOL_DB, "%s: as loud at 3.9 km" % kind)
		assert_almost_eq(float(at_m[2]), float(at_m[0]) - 10.0, TOL_DB, "%s: softer at 6 km" % kind)
		assert_eq(at_m[3], SoundReach.SILENT_DB, "%s: nothing past 8 km" % kind)


func test_other_ships_engines_carry_as_far_as_their_guns() -> void:
	DebugConsole.registry.execute("spawn raider idle 1000")
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	raider.ship.tier_exempt = true
	var node := raider.ship.get_node("EnginePod0") as AudioStreamPlayer3D
	var output := FlightOutput.new()
	var pods: int = raider.ship.get_layout().pod_count()
	output.main_levels.resize(pods)
	output.main_levels.fill(1.0)
	output.retro_levels.resize(pods)
	var levels: Array[float] = []
	for metres: float in AT_M:
		raider.ship.global_position = _ahead(metres)
		raider.ship.linear_velocity = main.ship.linear_velocity
		await _ticks(2)
		main.audio.reallocate_engines()
		var id: int = main.audio._engines._id_of(raider)
		var voices: EngineVoices = main.audio._engines._voices
		if main.audio.engine_voices_of(raider.ship) == 0:
			levels.append(SoundReach.SILENT_DB)
			continue
		voices.set_output(id, output)
		voices.step(1.0)
		main.audio._engines.crowd.level_db = 0.0
		main.audio._engines._way_m[id] = main.audio.ear.distance_to(raider.ship.global_position)
		main.audio._engines._apply(voices.voices_of(id)[0])
		levels.append(_heard(node))
	gut.p("engine: %s" % [levels])
	assert_almost_eq(levels[0], SoundMix.level_db(&"engine_raider_fighter"), TOL_DB, "full thrust at its level")
	assert_almost_eq(levels[1], levels[0], TOL_DB)
	assert_almost_eq(levels[2], levels[0] - 10.0, TOL_DB)
	assert_eq(levels[3], SoundReach.SILENT_DB, "no voice")


# The gate's opening with the player `metres` before it, and how loud each of its voices is, by sound.
func _open_gate(metres: float) -> JumpVortex:
	var gate: Jumpgate = main.gates.gate()
	assert_true(main.gates._cmd_gate({&"action": &"approach", &"option": "%.2f" % (metres / 1000.0)}).ok)
	await _ticks(2)
	main.camera_rig.snap_chase()
	await _ticks(2)
	gate.vortex.open(JumpVortex.Direction.ARRIVAL, 6.0)
	return gate.vortex


func test_a_gate_opening_is_heard_at_4_km_and_at_7() -> void:
	for metres: float in [3900.0, 7000.0]:
		var vortex: JumpVortex = await _open_gate(metres)
		for _i: int in 5:
			vortex.advance(0.1)
		await get_tree().process_frame
		vortex.advance(0.01)
		var way_m: float = vortex.sound.distance_m(main.audio)
		assert_between(way_m, metres - 900.0, metres + 100.0, "from the mouth's rim")
		assert_true(vortex.sound._event.playing, "%.0f m: heard" % metres)
		assert_almost_eq(_heard(vortex.sound._event), SoundMix.level_db(VortexSound.OPEN) + SoundReach.gain_db(way_m), TOL_DB, "%.0f m" % metres)
		vortex.stop()
		await _ticks(2)


func test_an_opening_that_began_out_of_earshot_is_taken_up_where_it_is() -> void:
	var vortex: JumpVortex = await _open_gate(9500.0)
	vortex.set_physics_process(false)
	while vortex.age_s < vortex.timing.open_at_s + 1.0:
		vortex.advance(0.1)
	assert_false(vortex.sound._event.playing or vortex.sound._held.playing, "no voice for it")
	assert_eq(vortex.sound.played, {})
	var gone_s: float = vortex.sound._part_of(vortex.sound._event).gone_s
	main.ship.reset_to(Transform3D(main.ship.global_basis, main.ship.global_position.move_toward(vortex.global_position, 6500.0)))
	main.camera_rig.snap_chase()
	await _ticks(2)
	vortex.advance(0.05)
	assert_true(vortex.sound._held.playing, "the hum")
	var event: AudioStreamPlayer3D = vortex.sound._event
	if gone_s + 0.1 < event.stream.get_length():
		assert_true(event.playing, "the opening's tail")
		assert_almost_eq(event.get_playback_position(), gone_s, 0.3, "where it is by now")
