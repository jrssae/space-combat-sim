extends TestSteps
## The capitals' beams, missiles, torpedoes, mines and drives in the real main scene, with sounds of the test's own: each is asked for
## where and when it happens, a beam held by the player is heard to its end, nothing steals its voice, a crowd stays within the voices
## and the player's own ship comes first; a drive follows the thrust and comes out of the engines' cap; `none` is silent.

const CATALOGUE: String = "user://test_capital_weapon_sounds.json"
const LONG: StringName = &"test_long"  # ten seconds
const SHORT: StringName = &"test_short"  # one second
const BRIEF: StringName = &"test_brief"  # a fifth of a second
const VICTORY: StringName = &"isa_victory"
const HYPERION: StringName = &"ea_hyperion"
const GQUAN: StringName = &"narn_gquan"
const WHITE_STAR: StringName = &"isa_whitestar"
const DRAKH: StringName = &"drakh_raider"

var main: Main = null


func before_each() -> void:
	get_tree().paused = false
	CapitalHangar.stocked_on_spawn = false


func after_each() -> void:
	if main != null:
		main.debug_fire = false
		main.debug_throttle = 0.0
	CapitalHangar.stocked_on_spawn = true
	DebugConsole.flags.invulnerable = false
	ShipCatalog.reset()
	if FileAccess.file_exists(CATALOGUE):
		DirAccess.remove_absolute(CATALOGUE)


func _silence(seconds: float) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_8_BITS
	wav.mix_rate = 8000
	var data := PackedByteArray()
	data.resize(roundi(8000.0 * seconds))
	wav.data = data
	return wav


# Main with the player in `ship`, and `sounds` (`guns` rows, `main`) merged into the blocks of `hulls`.
func _start(ship: StringName, sounds: Dictionary) -> void:
	var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ShipCatalog.FILE))
	for entry: Dictionary in parsed["ships"]:
		var given: Dictionary = sounds.get(StringName(entry["id"]), {})
		(entry["sounds"]["guns"] as Dictionary).merge(given.get("guns", {}), true)
		if given.has("main"):
			entry["sounds"]["engine"]["main"] = given["main"]
	var file := FileAccess.open(CATALOGUE, FileAccess.WRITE)
	file.store_string(JSON.stringify(parsed))
	file.close()
	assert_eq(ShipCatalog.use_file(CATALOGUE), "")
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.player_ship = ship
	var add := func(audio: Node) -> void:
		if audio is AudioDirector:
			(audio as AudioDirector)._streams[LONG] = _silence(10.0)
			(audio as AudioDirector)._streams[SHORT] = _silence(1.0)
			(audio as AudioDirector)._streams[BRIEF] = _silence(0.2)
	get_tree().node_added.connect(add)  # before its first ship is watched
	add_child_autofree(main)
	get_tree().node_added.disconnect(add)
	await _ticks(3)
	DebugConsole.flags.invulnerable = true


func _own() -> CapitalShip:
	return (main.ship as FlownCapital).capital


func _weapons() -> CapitalWeaponSounds:
	return main.audio._capitals.weapons


func _drives() -> CapitalDrives:
	return main.audio._capitals.drives


# A ship of `type` `ahead_m` before the player and `right_m` to the side, holding still and holding its fire.
func _spawn(type: StringName, ahead_m: float, right_m: float = 0.0) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, "Test", rest)
	var facing: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - facing.z * ahead_m + facing.x * right_m), facing)
	cap.set_course(Vector3.ZERO, rest)
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalBeams.of(main.world).hold(cap, true)
	return cap


func _tap_fire() -> void:
	(main.input_source as FakeInputSource).hold(InputAdapter.FIRE)
	await _ticks(3)
	(main.input_source as FakeInputSource).release(InputAdapter.FIRE)
	await _ticks(3)


func test_a_beam_the_player_holds_is_heard_to_its_end_and_keeps_its_voice() -> void:
	await _start(WHITE_STAR, {WHITE_STAR: {"guns": {"isa_neutron_laser": String(SHORT)}}})
	var seat := main.ship as FlownCapital
	seat.weapons.mode = FlownWeapons.Mode.BEAMS
	await _tap_fire()
	assert_true(seat.weapons.beams_on())
	assert_eq([main.audio.times_played(SHORT), _weapons().count()], [1, 1], "one sound as it comes on")
	var held: CapitalWeaponSounds.Held = _weapons()._held[0]
	assert_true(held.own and held.on)
	for _i: int in 3 * AudioDirector.VOICES:  # a big fight's guns
		main.audio.play(&"gun_heavy", main.ship.global_position)
	assert_true(_weapons()._plays(held), "none of them took its voice")
	await wait_seconds(1.6)
	await get_tree().process_frame
	assert_true(seat.weapons.beams_on(), "on for longer than its sound")
	assert_true(_weapons()._plays(held), "which goes on")
	var at: Vector3 = _own().global_transform * held.local
	assert_lt(held.voice.global_position.distance_to(at), 20.0, "at the emitter, wherever the ship is")
	assert_eq(main.audio.times_played(SHORT), 1)
	var ends: Array = []
	CapitalBeams.of(main.world).events.ended.connect(func(weapon: String, _ship: int) -> void: ends.append(weapon))
	seat.weapons.switch_off()
	await wait_seconds(BeamEvents.LINGER_S + CapitalWeaponSounds.RING_S + 0.4)  # what is left of the sound rings out
	assert_eq(ends, ["isa_neutron_laser"])
	assert_eq(_weapons().count(), 0, "and it is over with the beam")


func test_a_beam_with_a_sound_shorter_than_a_second_is_heard_once() -> void:
	await _start(WHITE_STAR, {WHITE_STAR: {"guns": {"isa_neutron_laser": String(BRIEF)}}})
	var seat := main.ship as FlownCapital
	seat.weapons.mode = FlownWeapons.Mode.BEAMS
	await _tap_fire()
	assert_eq(_weapons().count(), 1, "heard as it comes on")
	await wait_seconds(0.8)
	await get_tree().process_frame
	assert_true(seat.weapons.beams_on(), "the beam goes on")
	assert_eq([main.audio.times_played(BRIEF), _weapons().count()], [1, 0], "its sound is over, not repeated into a buzz")


func test_the_big_guns_charge_is_heard_from_the_press_to_the_shot_and_a_tap_calls_it_off() -> void:
	await _start(VICTORY, {})
	var gun: MainGun = MainGun.of(_own())
	assert_not_null(gun)
	var charge: StringName = &"victory_main_gun_charge"
	assert_almost_eq(main.audio.length_of(charge), gun.spec.hold_s + gun.spec.beam_charge_s, 0.1, "as long as the press and the charge")
	(main.ship as FlownCapital).weapons.mode = FlownWeapons.Mode.MAIN_GUN
	var source := main.input_source as FakeInputSource
	source.hold(InputAdapter.FIRE)
	await _ticks(8)
	await get_tree().process_frame
	assert_eq(main.audio.times_played(charge), 1, "heard as the button goes down")
	assert_true(gun.visible, "with the glow on the supports")
	source.release(InputAdapter.FIRE)
	await _ticks(20)
	await get_tree().process_frame
	assert_false(gun.visible)
	assert_eq(_weapons()._charging.size(), 0, "a tap: both are off again")
	source.hold(InputAdapter.FIRE)
	await _ticks(3)
	var began_s: float = SimClock.now()
	for _i: int in 900:
		await _ticks(1)
		if gun.out:
			break
	source.release(InputAdapter.FIRE)
	assert_eq(main.audio.times_played(charge), 2)
	assert_almost_eq(SimClock.now() - began_s, main.audio.length_of(charge), 0.15, "it ends as the shot goes")


func test_a_beam_cut_short_fades_a_long_sound_out() -> void:
	await _start(WHITE_STAR, {WHITE_STAR: {"guns": {"isa_neutron_laser": String(LONG)}}})
	var seat := main.ship as FlownCapital
	seat.weapons.mode = FlownWeapons.Mode.BEAMS
	await _tap_fire()
	assert_eq(_weapons().count(), 1)
	var voice: AudioStreamPlayer3D = _weapons()._held[0].voice
	seat.weapons.switch_off()
	await wait_seconds(BeamEvents.LINGER_S + CapitalWeaponSounds.FADE_S + 0.3)
	assert_false(voice.playing)
	assert_eq([_weapons().count(), main.audio.tails_fading()], [0, 0])


func test_guns_too_fast_for_a_sound_each_are_heard_in_clumps() -> void:
	await _start(WHITE_STAR, {&"varn_exile": {"guns": {"exile_light_gun": String(BRIEF)}}})
	var exile: CapitalShip = _spawn(&"varn_exile", 2500.0)
	await _ticks(2)
	var t0: float = SimClock.now()
	for _i: int in 60:  # eight guns out of step: a shot every other tick
		CapitalGuns.of(main.world).shot_fired.emit(exile.global_position, "exile_light_gun", exile.get_instance_id())
		await _ticks(1)
	assert_between(float(main.audio.times_played(BRIEF)) / (SimClock.now() - t0), 6.0, 11.5, "sounds a second")


func test_a_torpedo_is_heard_as_it_leaves() -> void:
	await _start(HYPERION, {HYPERION: {"guns": {"ea_torpedo": String(LONG)}}})
	var left: Array = []
	CapitalGuns.of(main.world).missile_launched.connect(func(at: Vector3, weapon: String, ship: int) -> void:
		left.append([weapon, ship, _weapons()._held.back().voice.global_position.distance_to(at)]))
	(main.ship as FlownCapital).weapons.mode = FlownWeapons.Mode.MISSILES
	main.debug_fire = true
	for _i: int in 300:
		await _ticks(1)
		if not left.is_empty():
			break
	main.debug_fire = false
	assert_false(left.is_empty(), "a torpedo left")
	if left.is_empty():
		return
	assert_eq(left[0].slice(0, 2), ["ea_torpedo", _own().get_instance_id()])
	assert_lt(float(left[0][2]), 0.1, "at its cell")
	assert_between(main.audio.times_played(LONG), 1, left.size(), "a salvo is one sound")


func test_every_shot_of_the_players_burst_rings_out() -> void:
	await _start(HYPERION, {HYPERION: {"guns": {"ea_plasma_heavy": String(SHORT), "ea_pulse_medium": String(BRIEF)}}})
	assert_eq((main.ship as FlownCapital).weapons.mode, FlownWeapons.Mode.GUNS)
	var voices: ShotVoices = main.audio.voices
	await _tap_fire()
	await wait_seconds(0.75)  # a burst is three shots 0.35 s apart
	assert_eq(main.audio.times_played(SHORT), 3, "a sound a shot, both barrels' as one")
	# A small gun fires meanwhile, and another ship's: neither takes a shot's voice.
	_weapons()._on_shot(main.ship.global_position, "ea_pulse_medium", _own().get_instance_id())
	assert_eq(voices.tails.fading_count(), 0, "the burst's shots overlap, none is cut off")
	for ring: int in CapitalWeaponSounds.OWN_RING:
		assert_gt(voices.tails._owner.find(CapitalWeaponSounds.gun_owner(_own().get_instance_id(), "ea_plasma_heavy", ring)), -1, "shot %d has a voice" % ring)
	var other: CapitalShip = _spawn(HYPERION, 1500.0)
	_weapons()._on_shot(other.global_position, "ea_plasma_heavy", other.get_instance_id())
	await _ticks(2)
	_weapons()._on_shot(other.global_position, "ea_plasma_heavy", other.get_instance_id())
	assert_eq(voices.tails.fading_count(), 1, "anybody else's next shot fades its last")


func test_a_drop_of_mines_is_one_sound() -> void:
	await _start(GQUAN, {GQUAN: {"guns": {"narn_energy_mine": String(LONG)}}})
	var field: MineField = MineField.battle(main.world)
	(main.ship as FlownCapital).weapons.mode = FlownWeapons.Mode.MINES
	main.debug_fire = true
	for _i: int in 1900:
		await _ticks(1)
		if field.mines_laid > 0:
			break
	main.debug_fire = false
	assert_eq(field.mines_laid, 2, "one from each tail")
	assert_eq([main.audio.times_played(LONG), _weapons().count()], [1, 1], "one sound")
	var astern: Vector3 = _own().to_local(_weapons()._held[0].voice.global_position)
	assert_lt(astern.length(), 2.0 * _own().damageable.bounding_radius, "where they leave the ship")


func test_a_crowd_of_beams_keeps_to_its_voices_and_the_nearest_and_the_players_own_are_heard() -> void:
	await _start(WHITE_STAR, {WHITE_STAR: {"guns": {"isa_neutron_laser": String(LONG)}}, DRAKH: {"guns": {"drakh_raider_beam": String(LONG)}}})
	var from: Vector3 = main.audio.ear.camera
	var ships: Array[CapitalShip] = []
	for k: int in CapitalWeaponSounds.VOICES + 2:
		ships.append(_spawn(DRAKH, 2300.0 - 250.0 * k))  # each nearer than the last
	await _ticks(2)
	var events: BeamEvents = CapitalBeams.of(main.world).events
	for ship: CapitalShip in ships:
		events.started.emit(ship.global_position, "drakh_raider_beam", ship.get_instance_id(), true)
		assert_lte(_weapons().count(), CapitalWeaponSounds.VOICES)
	var heard := func() -> Array: return _weapons()._held.map(func(h: CapitalWeaponSounds.Held) -> int: return h.ship_id)
	assert_eq(heard.call(), ships.slice(2).map(func(s: CapitalShip) -> int: return s.get_instance_id()), "the nearest five")
	var culled: int = main.audio.shots_culled
	events.started.emit(ships[0].global_position, "drakh_raider_beam", ships[0].get_instance_id(), true)
	assert_eq([_weapons().count(), main.audio.shots_culled], [CapitalWeaponSounds.VOICES, culled + 1], "a farther one waits for no voice")
	events.started.emit(from + Vector3.RIGHT * 2900.0, "isa_neutron_laser", _own().get_instance_id(), true)
	assert_true((heard.call() as Array).has(_own().get_instance_id()), "the player's own is heard, however far its emitter")
	assert_eq(_weapons().count(), CapitalWeaponSounds.VOICES)
	for ship: CapitalShip in ships:
		events.started.emit(from, "drakh_raider_beam", ship.get_instance_id(), true)
	assert_true((heard.call() as Array).has(_own().get_instance_id()), "and none nearer takes its voice")
	assert_lte(main.audio.voices_active(), AudioDirector.VOICES)
	ships[6].queue_free()
	await _ticks(3)
	_weapons().update()
	pass_test("a ship gone with its beam on is no error")


func test_a_capitals_drive_follows_its_thrust_and_comes_out_of_the_engines_cap() -> void:
	await _start(HYPERION, {HYPERION: {"main": String(LONG)}, DRAKH: {"main": String(LONG)}})
	var cap: int = int(Settings.get_value(&"engine_voice_cap"))
	await wait_seconds(0.4)
	assert_eq(main.audio.engine_voices_of(main.ship), 0, "a flown capital has no fighter's voices")
	assert_eq([_drives().granted(), main.audio._engines._voices.cap], [1, cap - 1])
	assert_almost_eq(_drives().level_of(_own()), 0.0, 0.05, "coasting is quiet")
	main.debug_throttle = 1.0
	await wait_seconds(1.5)
	assert_gt(CapitalDrives.thrust_of(_own()), 0.5, "it pushes")
	assert_gt(_drives().level_of(_own()), 0.4, "and is heard")
	assert_true(_drives()._slots[0].node.playing)
	main.debug_throttle = 0.0
	var ships: Array[CapitalShip] = []
	var behind: float = main.audio.ear.camera.distance_to(main.ship.global_position)  # the camera of a big hull is far off
	for k: int in 6:
		ships.append(_spawn(DRAKH, 2000.0 - behind, 600.0 * k - 1500.0))  # clear of each other
	_spawn(DRAKH, SoundReach.SILENT_M * 2.0)
	await wait_seconds(0.6)
	for ship: CapitalShip in ships:
		assert_true(ship.can_process(), "in play")
		assert_lt(main.audio.ear.camera.distance_to(ship.global_position), SoundReach.SILENT_M, "in earshot")
	assert_eq(_drives().granted(), CapitalDrives.voices_for(cap), "no more than its share")
	assert_true(_drives()._slots.any(func(s: CapitalDrives.Slot) -> bool: return s.granted and s.ship_id == _own().get_instance_id()))
	assert_eq(main.audio._engines._voices.cap, cap - _drives().granted(), "taken out of the engines' cap")
	assert_eq(_drives().rank_work, 8, "it looks at the ships that name a drive")
	assert_lte(_drives().frame_work, CapitalDrives.MOST_VOICES)
	for ship: CapitalShip in ships:
		ship.queue_free()
	await wait_seconds(1.2)
	assert_eq(_drives().granted(), 1, "ships that are gone give their voices back")


func test_the_guns_of_the_players_own_ship_are_heard_over_its_engines() -> void:
	await _start(HYPERION, {})
	var before: int = main.audio.shots_played
	CapitalGuns.of(main.world).shot_fired.emit(_own().global_position, "ea_plasma_heavy", _own().get_instance_id())
	assert_eq(main.audio.shots_played, before + 1)
	var sound: StringName = HullSounds.gun(HYPERION, "ea_plasma_heavy")
	var heard: Array = main.audio.voices._voices.filter(func(v: AudioStreamPlayer3D) -> bool:
		return v.playing and v.stream == main.audio._streams[sound])
	assert_eq(heard.size(), 1)
	var gun := heard[0] as AudioStreamPlayer3D
	assert_almost_eq(HeardLevel.of(gun, main.audio.ear.camera_distance_to(gun.global_position)), SoundMix.level_db(sound) + GunSounds.volume_db(sound), 0.1,
			"at its level from the chase camera")
	assert_gt((heard[0] as AudioStreamPlayer3D).max_db, SoundMix.level_db(HullSounds.engine(HYPERION, "main", &"")), "louder than the drive")


func test_none_is_silent() -> void:
	await _start(HYPERION, {HYPERION: {"guns": {"ea_particle_cannon": "none", "ea_torpedo": "none"}, "main": "none"}})
	var asked: int = main.audio.shots_played + main.audio.shots_culled
	var id: int = _own().get_instance_id()
	for weapon: String in ["ea_particle_cannon", "ea_torpedo"]:
		CapitalBeams.of(main.world).events.started.emit(main.ship.global_position, weapon, id, true)
		CapitalGuns.of(main.world).missile_launched.emit(main.ship.global_position, weapon, id)
	await wait_seconds(0.4)
	assert_eq([main.audio.shots_played + main.audio.shots_culled, _weapons().count(), _drives().granted()], [asked, 0, 0])
	assert_eq(main.audio._engines._voices.cap, int(Settings.get_value(&"engine_voice_cap")), "and the fighters keep every voice")
