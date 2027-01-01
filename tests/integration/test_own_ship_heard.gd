extends TestSteps
## The ship the player flies is always heard in full, however long she is and however far the camera stands (the farthest zoom, in every
## ship free flight offers): each of her weapons, her engines, her wings' launches and landings, her bay doors, and her own jump point.
## What fires at her bow is heard too. Silent are only the weapons meant to be (`SILENT`).

const TOL_DB: float = 0.6
const SILENT: Array[String] = ["narn_energy_mine", "shot", "load"]

var main: Main = null
var _zoom: Variant = null


func before_each() -> void:
	get_tree().paused = false
	CapitalHangar.stocked_on_spawn = false
	_zoom = Settings.get_value(&"chase_distance")
	Settings.set_value(&"chase_distance", &"farther")


func after_each() -> void:
	Settings.set_value(&"chase_distance", _zoom)
	CapitalHangar.stocked_on_spawn = true
	if main != null:
		main.debug_fire = false
		main.debug_throttle = 0.0
	DebugConsole.flags.invulnerable = false


func _start(type: StringName) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 1
	main.ally_pool_size = 0
	main.player_ship = type
	add_child_autofree(main)
	await _ticks(3)
	DebugConsole.flags.invulnerable = true


# The loudest voice that plays `sound` as heard at the camera, silent with none.
func _heard(sound: StringName) -> float:
	var best: float = SoundReach.SILENT_DB
	for voice: AudioStreamPlayer3D in main.audio.voices.all():
		if voice.playing and voice.stream == main.audio._streams.get(sound):
			best = maxf(best, HeardLevel.of(voice, main.audio.ear.camera_distance_to(voice.global_position)))
	return best


func _is_full(what: String, sound: StringName, varied_db: float = 0.0) -> void:
	assert_ne(sound, &"", "%s has a sound" % what)
	if sound != &"":
		assert_gt(_heard(sound), SoundMix.level_db(sound) + varied_db - TOL_DB, "%s: %s at its full level" % [what, sound])


# Every weapon of the ship flown, each by the event its shot makes, at the bow and the stern.
func _check_weapons(type: StringName) -> int:
	var parts: Dictionary = HullSounds.parts_of(type)
	var box: AABB = main.ship.chase_outline()
	var checked: int = 0
	for z: float in [box.position.z, box.end.z]:
		var at: Vector3 = main.ship.flown_body().to_global(Vector3(0.0, 0.0, z))
		var id: int = main.ship.flown_body().get_instance_id()
		for weapon: String in parts["guns"]:
			var what: String = "%s's %s" % [type, weapon]
			var sound: StringName = HullSounds.gun(type, weapon)
			main.audio.voices.stop_all()
			main.audio._capitals.weapons._last_launch.clear()  # no salvo's second
			if SILENT.has(weapon):
				assert_eq(sound, &"", "%s stays silent" % what)
				continue
			if parts["role"] != "capital":
				if main.ship.spec.missile_weapon != null and main.ship.spec.missile_weapon.resource_path.get_file().get_basename() == weapon:
					main.combatant.missiles.launched.emit(at, 0)
				else:
					main.cannon.shot_fired.emit(0, at)
			else:
				var kind: String = CapitalData.weapon_kind(weapon)
				if kind.begins_with("beam"):
					CapitalBeams.of(main.world).events.started.emit(at, weapon, id, true)
				elif kind == "missile" or kind == "torpedo" or kind == "mine_energy":
					CapitalGuns.of(main.world).missile_launched.emit(at, weapon, id)
				else:
					main.audio._capitals.weapons._rain_heard.clear()
					CapitalGuns.of(main.world).shot_fired.emit(at, weapon, id)
			_is_full(what, sound, GunSounds.WEAPON_DB.get(weapon, 0.0))
			checked += 1
		for weapon: String in parts["interceptors"]:
			main.audio.voices.stop_all()
			CapitalGuns.of(main.world).pulse_fired.emit(at, weapon, id)
			_is_full("%s's %s" % [type, weapon], HullSounds.interceptor(type, weapon, &""), StationGrid.SOUND_DB[StationGrid.Kind.INTERCEPTOR])
			checked += 1
		if bool(parts["turrets"]):
			main.audio.voices.stop_all()
			main.combatant.turrets[0].shot_fired.emit(at)
			_is_full("%s's turrets" % type, HullSounds.sound(type, "turrets", &""))
			checked += 1
	return checked


func _check_engines(type: StringName) -> void:
	var cap: CapitalShip = main.ship.flown_body() as CapitalShip
	var sound: StringName = HullSounds.engine(type, "main", &"")
	if cap == null:
		var pods: Array = main.ship.find_children("EnginePod*", "AudioStreamPlayer3D", false, false)
		assert_false(pods.is_empty(), "%s has engine voices" % type)
		main.audio.reallocate_engines()
		assert_gt(main.audio.engine_voices_of(main.ship), 0, "%s's are granted" % type)
		var id: int = main.audio._engines._id_of(main.combatant)
		var output := FlightOutput.new()
		output.main_levels.resize(pods.size())
		output.main_levels.fill(1.0)
		output.retro_levels.resize(pods.size())
		main.audio._engines._voices.set_output(id, output)
		main.audio._engines._voices.step(1.0)
		main.audio._engines._way_m[id] = main.audio.ear.distance_to(main.ship.global_position)
		var power: float = 0.0
		for v: int in main.audio._engines._voices.voices_of(id).slice(0, pods.size()):
			main.audio._engines._apply(v)
			var node: AudioStreamPlayer3D = main.audio._engines._nodes[v]
			power += db_to_linear(2.0 * HeardLevel.of(node, main.audio.ear.camera_distance_to(node.global_position)))
		assert_gt(0.5 * linear_to_db(power), SoundMix.level_db(sound) - TOL_DB, "%s's engines at their full level" % type)
		return
	if sound == &"":
		return
	var slot := CapitalDrives.Slot.new()
	slot.node = SoundReach.voice(main.audio, "Probe", AudioDirector.BUS)
	main.audio._capitals.drives._ships[cap.get_instance_id()] = sound
	main.audio._capitals.drives._give(slot, cap)
	slot.level = 1.0
	main.audio._capitals.drives._step(slot, 0.0)
	var heard: float = HeardLevel.of(slot.node, main.audio.ear.camera_distance_to(slot.node.global_position))
	assert_gt(heard, SoundMix.level_db(sound) - TOL_DB, "%s's engines at their full level" % type)
	slot.node.free()


func _check_bays(type: StringName) -> void:
	var cap: CapitalShip = main.ship.flown_body() as CapitalShip
	if cap == null:
		return
	var launch: StringName = HullSounds.sound(type, "launch", &"")
	var doors: StringName = HullSounds.sound(type, "bay_doors", &"")
	var bow := Node3D.new()
	main.world.add_child(bow)
	bow.global_position = cap.to_global(Vector3(0.0, 0.0, main.ship.chase_outline().position.z))
	for dock: Object in [cap.hangar, cap.pads, WarshipRacks.of(cap)]:
		if dock == null:
			continue
		main.audio.voices.stop_all()
		main.audio._capitals._home_at.clear()
		for link: Dictionary in dock.get_signal_connection_list(&"launched"):
			if (link["callable"] as Callable).get_object() == main.audio._capitals:
				(link["callable"] as Callable).call(bow)
		_is_full("%s's launch" % type, launch)
		main.audio.voices.stop_all()
		for link: Dictionary in dock.get_signal_connection_list(&"docked"):
			if (link["callable"] as Callable).get_object() == main.audio._capitals:
				(link["callable"] as Callable).call(bow)
		_is_full("%s's craft coming home" % type, doors)
	for door: BayDoorNode in cap.bay_doors.values():
		main.audio.voices.stop_all()
		door.moving.emit(true, door.global_position)
		_is_full("%s's bay door" % type, doors)
	bow.free()


# Her own point, where she opens it: its opening and a craft that goes through.
func _check_jump_point(type: StringName) -> void:
	var cap: CapitalShip = main.ship.flown_body() as CapitalShip
	if cap == null or not cap.can_open_jump_point():
		return
	var point: JumpVortex = JumpVortex.create()
	main.world.add_child(point)
	point.set_physics_process(false)
	point.open_at(OwnJumpCourse.mouth_of(cap, main.world.rest_velocity()), OwnJumpCourse.fit_of(cap), JumpVortex.Direction.DEPARTURE)
	point.hold_by(cap, 1.0e6)
	point.advance(point.timing.lead_s + 0.1)
	point.sound_passage(point.global_position)
	for voice: AudioStreamPlayer3D in [point.sound._event, point.sound._passes.back()]:
		var sound: StringName = point.sound._part_of(voice).sound
		assert_true(voice.playing, "%s's own point: %s" % [type, sound])
		assert_gt(HeardLevel.of(voice, main.audio.ear.camera_distance_to(voice.global_position)), SoundMix.level_db(sound) - TOL_DB,
				"%s's own point: %s in full" % [type, sound])
	point.stop()
	point.free()


func test_every_ship_the_player_flies_is_heard_in_full_from_the_farthest_zoom() -> void:
	await _start(FreeFlightShips.DEFAULT)
	var host := main.find_child(ShipSwapHost.NODE_NAME, true, false) as ShipSwapHost
	assert_not_null(host)
	var checked: int = 0
	for type: StringName in FreeFlightShips.types():
		assert_eq(host.swap_to(type), "", String(type))
		await _ticks(3)
		main.camera_rig.snap_chase()
		main.audio._ear_at = Vector2i(-1, -1)
		main.audio._move_ear()
		assert_eq(main.audio.ear.ship_distance_to(main.ship.flown_body().global_position), 0.0, "%s is her own ear" % type)
		checked += _check_weapons(type)
		_check_engines(type)
		_check_bays(type)
		_check_jump_point(type)
	gut.p("%d ships, %d shots heard" % [FreeFlightShips.types().size(), checked])
	assert_gt(checked, 60)
	assert_false(main.audio.ranks.is_own_id(0))


func test_the_drakh_carriers_beam_is_heard_as_the_player_fires_it() -> void:
	await _start(&"drakh_carrier")
	assert_gt(main.camera_rig.active_camera().global_position.distance_to(main.ship.global_position), 8000.0, "her camera stands far off")
	main.debug_fire = true
	for _i: int in 400:
		await _ticks(1)
		if main.audio.times_played(&"drakh_beam") > 0:
			break
	assert_eq(main.audio.shots_culled, 0)
	_is_full("the carrier's beam", &"drakh_beam")
	# A raider that fires 3 km off her bow is nearly 20 km from the camera.
	var bow: Vector3 = main.ship.flown_body().to_global(Vector3(0.0, 0.0, main.ship.chase_outline().position.z - 3000.0))
	assert_not_null(main.audio.play_shot(&"raider_fighter_gun", bow), "what fires at her bow is heard")
	assert_gt(_heard(&"raider_fighter_gun"), SoundMix.level_db(&"raider_fighter_gun") - TOL_DB)


func test_her_own_jump_point_is_heard_in_full() -> void:
	await _start(&"drakh_carrier")
	main.ship.reset_to(Transform3D(main.ship.global_basis, main.ship.global_position + main.ship.global_basis.z * 60000.0))
	await _ticks(3)
	main.camera_rig.snap_chase()
	assert_true(DebugConsole.registry.execute("shipcmd jump open")[0].ok)
	var point: JumpVortex = main.own_ship.jump.point if main.own_ship.jump.get("point") != null else null
	if point == null:
		for vortex: Node in get_tree().get_nodes_in_group(JumpVortex.GROUP):
			if (vortex as JumpVortex).is_active() and (vortex as JumpVortex).opener != null:
				point = vortex as JumpVortex
	assert_not_null(point, "her point is open")
	if point == null:
		return
	assert_false(point.muted)
	while point.age_s < point.timing.lead_s + 0.3:
		await _ticks(1)
	assert_true(main.audio.ranks.flies_through(point), "it is hers")
	assert_true(point.sound._event.playing)
	assert_gt(HeardLevel.of(point.sound._event, main.audio.ear.camera_distance_to(point.sound._event.global_position)),
			SoundMix.level_db(VortexSound.OPEN) - TOL_DB)
