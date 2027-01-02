extends TestSteps
## AudioDirector (M2-T12, AC14): the generated sounds load and play headless without errors; a hit, a shot and an explosion
## each make a sound; no more than `VOICES` sounds play at once (the oldest of those alike gives way); the hull warning repeats below 25 %;
## `sfx_volume` sets the SFX bus; the console surface works. The engine voices (M5-T19) are in test_engine_audio.gd.

var main: Main
var source: FakeInputSource
var _volume_backup: Variant


func before_each() -> void:
	get_tree().paused = false
	DebugConsole.flags.invulnerable = true
	_volume_backup = Settings.get_value(&"sfx_volume")
	source = FakeInputSource.new()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = source
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(2)


func after_each() -> void:
	ShipCatalog.reset()
	Settings.set_value(&"sfx_volume", _volume_backup)
	DebugConsole.flags.invulnerable = false
	get_tree().paused = false


## The 3D voices now playing `sound_name`.
func _voices_playing(sound_name: StringName) -> Array[AudioStreamPlayer3D]:
	var out: Array[AudioStreamPlayer3D] = []
	for voice: AudioStreamPlayer3D in main.audio.voices.all():
		if voice.playing and voice.stream != null and voice.stream.resource_path.get_file() == "%s.wav" % sound_name:
			out.append(voice)
	return out


func test_every_sound_loads() -> void:
	for sound_name: StringName in AudioDirector.SOUND_NAMES + AudioDirector.PICK_NAMES + AudioDirector.UI_SOUND_NAMES:
		assert_true(main.audio.has_sound(sound_name), "%s loaded (run scripts/gen_assets.sh, then import)" % sound_name)


func test_play_uses_a_voice_and_unknown_sounds_are_ignored() -> void:
	var voice: AudioStreamPlayer3D = main.audio.play(&"pulse_fire", Vector3(0.0, 0.0, -50.0))
	assert_not_null(voice)
	assert_true(voice.playing)
	assert_eq(voice.global_position, Vector3(0.0, 0.0, -50.0))
	assert_eq(voice.bus, AudioBuses.WORLD)
	assert_eq(main.audio.voices_active(), 1)
	assert_null(main.audio.play(&"no_such_sound", Vector3.ZERO))


func test_a_reused_voice_is_heard_at_its_new_sound_at_once() -> void:
	# Physics interpolation is on: a voice moved to a new sound in a tick would be blended from where its last sound was (and,
	# since M3-T14, from where a rebase left it) for the frames until the next tick.
	await get_tree().physics_frame
	var voice: AudioStreamPlayer3D = main.audio.play(&"pulse_fire", Vector3(0.0, 0.0, -900.0))  # farther: it gives way first
	await get_tree().process_frame
	await get_tree().physics_frame  # inside a tick, as shots and hits are
	var again: AudioStreamPlayer3D = null
	for i: int in main.audio.voices.all().size():
		again = main.audio.play(&"pulse_fire", Vector3(400.0, 0.0, 0.0))
		if again == voice:
			break
	assert_eq(again, voice, "the same voice, taken for the new sound")
	await get_tree().process_frame
	assert_almost_eq(voice.get_global_transform_interpolated().origin, Vector3(400.0, 0.0, 0.0), Vector3.ONE * 1e-3,
			"heard where the new sound is, not on the way from the old one")


func test_the_voice_pool_never_exceeds_its_count_and_the_oldest_gives_way() -> void:
	var voices: Array[AudioStreamPlayer3D] = []
	for i: int in 40:
		voices.append(main.audio.play(&"main_burst", Vector3(float(39 - i) * 10.0, 0.0, 0.0)))  # 4 s long: all still playing, each nearer
		assert_lte(main.audio.voices_active(), AudioDirector.VOICES, "after %d plays" % (i + 1))
	assert_eq(main.audio.voices_active(), AudioDirector.VOICES)
	var distinct: Dictionary = {}
	for voice: AudioStreamPlayer3D in voices:
		distinct[voice.get_instance_id()] = true
	assert_lte(distinct.size(), AudioDirector.VOICES + ShotVoices.SPARES, "no more players exist")
	assert_eq(voices[-1].global_position.x, 0.0, "the newest sound is the one playing")
	var first_of_all: AudioStreamPlayer3D = voices[40 - AudioDirector.VOICES]
	assert_false(main.audio.voices.tails.is_fading(main.audio.voices.all().find(first_of_all)), "the newest play on")
	assert_true(main.audio.voices.tails.is_fading(main.audio.voices.all().find(voices[40 - AudioDirector.VOICES - 1])), "the one before them fades")
	assert_null(main.audio.play(&"main_burst", Vector3(3000.0, 0.0, 0.0)), "one farther off than all that play takes no voice")


func test_a_voice_that_finished_is_reused_before_stealing() -> void:
	var first: AudioStreamPlayer3D = main.audio.play(&"target_blip", Vector3.ZERO)
	first.stop()
	var second: AudioStreamPlayer3D = main.audio.play(&"target_blip", Vector3.ZERO)
	assert_eq(first, second, "the idle voice is taken first")


func test_a_players_shot_makes_a_pulse_sound_and_a_raiders_shot_a_raider_sound() -> void:
	var before: int = main.audio.times_played(&"pulse_fire")
	main.cannon.step(SimClock.now() + 1.0)
	var cmd := CombatCommand.new()
	cmd.fire = true
	main.cannon.set_combat_command(cmd)
	main.cannon.step(SimClock.now() + 2.0)
	assert_eq(main.cannon.gate.mode, PulseCannonGate.Mode.ALTERNATING, "the Starfury starts in alternating fire (Q79)")
	assert_eq(main.audio.times_played(&"pulse_fire"), before + 1, "one cannon, one shot sound")
	for voice: AudioStreamPlayer3D in _voices_playing(&"pulse_fire"):
		assert_eq(voice.volume_db, SoundMix.level_db(&"pulse_fire"), "a shot plays at its gun's mix level")
	assert_false(_voices_playing(&"pulse_fire").is_empty())
	DebugConsole.registry.execute("spawn raider 400")
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	var raider_before: int = main.audio.times_played(&"raider_fighter_gun")
	raider.cannon.set_combat_command(cmd)
	raider.cannon.step(SimClock.now() + 3.0)
	assert_eq(main.audio.times_played(&"raider_fighter_gun"), raider_before + 1)


func test_a_shot_beyond_earshot_takes_no_voice() -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	assert_not_null(camera, "the main scene has a camera")
	var near: Vector3 = camera.global_position + Vector3(0.0, 0.0, -500.0)
	var far: Vector3 = camera.global_position + Vector3(0.0, 0.0, -(SoundReach.SILENT_M + 500.0))
	var played: int = main.audio.times_played(&"raider_fire")
	var culled: int = main.audio.shots_culled
	assert_not_null(main.audio.play_shot(&"raider_fire", near, -13.0))
	assert_null(main.audio.play_shot(&"raider_fire", far, -13.0), "a shot out of earshot makes no voice")
	assert_eq(main.audio.times_played(&"raider_fire"), played + 1, "only the near one played")
	assert_eq(main.audio.shots_culled, culled + 1)


## A pilot that holds the trigger down (the AI's command path, not the console's).
class FiringBrain extends PilotBrain:
	func think(_p: Perception, _dt: float) -> PilotCommand:
		var cmd := PilotCommand.new()
		cmd.combat.fire = true
		return cmd


func test_an_ai_cannon_on_the_bolt_rows_is_heard_on_every_shot() -> void:
	# M4-T35 fix round 1: the AI cannons fire rows, not `Projectile` nodes, so the director listens to `shot_fired`.
	var raider: Combatant = main.ships.acquire("RAIDER", main.world.to_universe(Vector3(0.0, 0.0, -400.0)), Basis.IDENTITY,
			Vector3.ZERO, FiringBrain.new(), ShipPool.DEFAULT_TYPE)
	await _ticks(1)
	var sim: SimCore = SimCore.current()
	assert_not_null(sim, "the main scene runs the core")
	assert_true(raider.cannon.on_kernel(), "the AI cannon fires through the kernel (bolt rows)")
	var before: int = main.audio.times_played(&"raider_fighter_gun")
	var owned_before: int = int(sim.core.owned_bolts())
	var shots: Array[int] = [0]
	raider.cannon.shot_fired.connect(func(_i: int, _at: Vector3) -> void: shots[0] += 1)
	await _ticks(45)  # past the raider gun's interval: at least one more shot
	assert_gt(shots[0], 0, "it fired")
	assert_gt(int(sim.core.owned_bolts()), owned_before, "its bolts are rows, not nodes")
	assert_eq(main.audio.times_played(&"raider_fighter_gun") - before, shots[0], "every shot was heard")


func test_hits_and_explosions_are_heard_where_they_happen() -> void:
	DebugConsole.registry.execute("spawn raider 300")
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	var hits: int = main.audio.times_played(&"hit_hull")
	var resolver: HitResolver = main.get_node("Combat/HitResolver") as HitResolver
	resolver.hit_resolved.emit(HitInfo.new(1, 2, Factions.EARTH_ALLIANCE, 10.0, Vector3(5.0, 0.0, -20.0)))
	assert_eq(main.audio.times_played(&"hit_hull"), hits + 1)
	var booms: int = main.audio.times_played(&"explosion")
	raider.damageable.kill()
	assert_eq(main.audio.times_played(&"explosion"), booms + 1)


func test_a_hit_on_a_rock_is_heard_and_asks_for_no_node() -> void:
	var rock: int = 0xFFFFF0  # as a rock's id may be: where no object has ever been
	StaticRows.register(rock, main.ship.global_position + Vector3(0.0, 0.0, -200.0), 20.0)
	var heard: int = main.audio.times_played(&"hit_hull")
	(main.get_node("Combat/HitResolver") as HitResolver).hit_resolved.emit(HitInfo.new(rock, 0, Factions.NEUTRAL, 1.0, main.ship.global_position + Vector3(0.0, 0.0, -180.0), Vector3.BACK, 1.0))
	StaticRows.unregister(rock)
	assert_eq(main.audio.times_played(&"hit_hull"), heard + 1)


func test_a_mine_blast_plays_its_own_sound_at_the_pitch_it_was_made() -> void:
	var booms: int = main.audio.times_played(&"explosion")
	var blasts: int = main.audio.times_played(&"mine_detonate")
	main.director.mine_exploded.emit(Vector3(0.0, 0.0, -300.0))
	assert_eq(main.audio.times_played(&"mine_detonate"), blasts + 1)
	assert_eq(main.audio.times_played(&"explosion"), booms, "not the pitched-down explosion")
	var voices: Array[AudioStreamPlayer3D] = _voices_playing(&"mine_detonate")
	assert_eq(voices.size(), 1)
	assert_eq(voices[0].pitch_scale, 1.0)


func test_a_capitals_blast_is_heard_in_full_3_km_off() -> void:
	var at := Vector3(0.0, 0.0, -3000.0)
	var voice: AudioStreamPlayer3D = main.audio.play(&"explosion_capital", at)
	assert_not_null(voice, "loaded")
	if voice == null:
		return
	assert_almost_eq(HeardLevel.of(voice, main.audio.ear.camera_distance_to(at)), SoundMix.level_db(&"explosion"), 0.1, "as a fighter's blast")


func test_a_new_selection_blips_and_clearing_it_does_not() -> void:
	main.ship.targeting.refresh()
	var blips: int = main.audio.times_played(&"target_blip")
	main.ship.targeting.select_by_name("NAV ALPHA")
	assert_eq(main.audio.times_played(&"target_blip"), blips + 1)
	main.ship.targeting.clear_selection()
	assert_eq(main.audio.times_played(&"target_blip"), blips + 1)


func test_the_hull_warning_repeats_below_a_quarter_and_stops_above() -> void:
	var hull: HullHealth = main.combatant.damageable.hull
	var beeps: int = main.audio.times_played(&"warning_beep")
	await get_tree().process_frame
	assert_eq(main.audio.times_played(&"warning_beep"), beeps, "no warning at full hull")
	hull.apply(hull.max_hp * 0.8)  # 20 % left
	await get_tree().process_frame
	assert_eq(main.audio.times_played(&"warning_beep"), beeps + 1, "the first beep at once")
	main.audio._update_warning(AudioDirector.WARNING_INTERVAL_S + 0.1)
	assert_eq(main.audio.times_played(&"warning_beep"), beeps + 2, "and again after the interval")
	hull.restore()
	main.audio._update_warning(5.0)
	assert_eq(main.audio.times_played(&"warning_beep"), beeps + 2, "silent once repaired")


func test_sfx_volume_sets_the_bus_gain() -> void:
	var bus: int = AudioServer.get_bus_index(AudioBuses.SFX)
	assert_gte(bus, 0, "the SFX bus exists")
	Settings.set_value(&"sfx_volume", 1.0)
	assert_almost_eq(AudioServer.get_bus_volume_db(bus), 0.0, 1e-3)
	Settings.set_value(&"sfx_volume", 0.5)
	assert_almost_eq(AudioServer.get_bus_volume_db(bus), linear_to_db(0.5), 1e-3)
	Settings.set_value(&"sfx_volume", 0.0)
	assert_lte(AudioServer.get_bus_volume_db(bus), -60.0, "silent")


func test_the_console_surface() -> void:
	var registry: ConsoleRegistry = DebugConsole.registry
	assert_true(registry.has_provider(&"audio"))
	assert_true(registry.execute("sfx explosion")[0].ok)
	assert_eq(registry.format_path("audio.voices_active"), "audio.voices_active = 1")
	assert_true(registry.execute("set audio.volume 0.25")[0].ok)
	assert_eq(Settings.get_value(&"sfx_volume"), 0.25)
	assert_false(registry.execute("sfx nonsense")[0].ok)
	assert_eq(registry.format_path("audio.sounds").count("pulse_fire"), 1)


func test_a_ships_next_shot_fades_its_last_one_out() -> void:
	var owner: int = 7
	var first: AudioStreamPlayer3D = main.audio.play_shot(&"main_burst", Vector3(0.0, 0.0, -50.0), 0.0, 1.0, owner)  # 4 s: still ringing
	var other: AudioStreamPlayer3D = main.audio.play_shot(&"main_burst", Vector3(0.0, 0.0, -60.0), 0.0, 1.0, owner + 1)
	var second: AudioStreamPlayer3D = main.audio.play_shot(&"main_burst", Vector3(0.0, 0.0, -50.0), 0.0, 1.0, owner)
	assert_ne(first, second, "the new shot takes its own voice")
	assert_eq(main.audio.tails_fading(), 1, "only this ship's last shot fades")
	var level: float = second.volume_db
	main.audio._process(ShotTails.FADE_S * 0.5)
	assert_lt(first.volume_db, level - 5.0, "the tail is falling")
	var two_db: float = main.audio.voices.crowds[ShotVoices.Crowd.SMALL].level_db
	assert_between(two_db, SoundCrowd.level_for(2.0), 0.0, "two ships firing are each a little softer")
	assert_almost_eq(second.volume_db, level + two_db, 1e-3, "the new shot plays at its level")
	main.audio._process(ShotTails.FADE_S)
	assert_false(first.playing, "the tail is gone within the fade")
	assert_true(second.playing)
	assert_true(other.playing, "another ship's shot rings on")
	assert_almost_eq(other.volume_db, second.volume_db, 1e-3)


func test_a_cannon_firing_again_fades_its_last_shot() -> void:
	var cmd := CombatCommand.new()
	cmd.fire = true
	main.cannon.set_combat_command(cmd)
	main.cannon.step(SimClock.now() + 1.0)
	main.cannon.step(SimClock.now() + 2.0)
	assert_eq(main.audio.tails_fading(), 1, "the player's second shot fades the first")


func test_a_capital_gun_plays_its_size_of_the_shot_and_a_ship_is_one_voice() -> void:
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	assert_not_null(guns, "main attaches the capitals' guns")
	var heavy: int = main.audio.times_played(&"gun_heavy")
	guns.shot_fired.emit(Vector3(0.0, 0.0, -80.0), "ea_plasma_heavy", 4242)
	assert_eq(main.audio.times_played(&"gun_heavy"), heavy + 1)
	var voices: Array[AudioStreamPlayer3D] = _voices_playing(&"gun_heavy")
	assert_eq(voices.size(), 1)
	assert_eq(voices[0].volume_db, SoundMix.level_db(&"gun_heavy") + GunSounds.volume_db(&"gun_heavy"))
	assert_eq(voices[0].max_db, voices[0].volume_db, "and may be as loud as that")
	assert_between(voices[0].pitch_scale, 0.96, 1.04, "a little off its pitch")
	var railgun: int = main.audio.times_played(&"gun_railgun")
	guns.shot_fired.emit(Vector3(0.0, 0.0, -80.0), "ea_railgun", 4242)
	assert_eq(main.audio.times_played(&"gun_railgun"), railgun + 1, "the railgun's own shot")
	assert_eq(main.audio.tails_fading(), 0, "another gun of hers cuts nothing off")
	var before: int = main.audio.shots_played
	guns.shot_fired.emit(Vector3(0.0, 0.0, -80.0), "ea_particle_cannon", 4242)
	assert_eq(main.audio.shots_played, before, "a particle cannon keeps its beam sound")


func test_a_capital_battery_plays_its_hulls_pulse() -> void:
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var pulses: int = main.audio.times_played(&"interceptor_fire")
	guns.pulse_fired.emit(Vector3(0.0, 0.0, -80.0), "ea_interceptor", 0)
	guns.pulse_met.emit(Vector3(0.0, 0.0, -90.0), Color.RED, "", 0)
	assert_eq(main.audio.times_played(&"interceptor_fire"), pulses + 2, "at the muzzle and at the meeting")


## A copy of the catalogue whose raider names another shot (M10-T123): the director plays the hull's choice, not a rule.
const RENAMED_CATALOGUE: String = "user://test_audio_director_catalogue.json"


func test_a_ship_plays_the_shot_its_hull_names() -> void:
	var text: String = FileAccess.get_file_as_string(ShipCatalog.FILE)
	var parsed: Dictionary = JSON.parse_string(text)
	for entry: Dictionary in parsed["ships"]:
		if entry["id"] == String(ShipPool.DEFAULT_TYPE):
			entry["sounds"]["guns"]["raider_plasma"] = "gun_heavy"
	var file := FileAccess.open(RENAMED_CATALOGUE, FileAccess.WRITE)
	file.store_string(JSON.stringify(parsed))
	file.close()
	assert_eq(ShipCatalog.use_file(RENAMED_CATALOGUE), "")
	var raider: Combatant = ShipAssembly.build(ShipCatalog.spec_for(ShipPool.DEFAULT_TYPE), main.world, main.projectiles, {
		ShipAssembly.OPT_FACTION: Factions.RAIDERS, ShipAssembly.OPT_LEAN: true})
	main.world.spawn(raider.ship, main.world.to_universe(main.ship.global_position + Vector3(0.0, 0.0, -400.0)))
	main.audio.watch_ship(raider)
	await _ticks(1)
	var heavy: int = main.audio.times_played(&"gun_heavy")
	var raider_shots: int = main.audio.times_played(&"raider_fire")
	var cmd := CombatCommand.new()
	cmd.fire = true
	raider.cannon.set_combat_command(cmd)
	raider.cannon.step(SimClock.now() + 3.0)
	assert_eq(main.audio.times_played(&"gun_heavy"), heavy + 1, "the hull's own shot")
	assert_eq(main.audio.times_played(&"raider_fire"), raider_shots, "not its faction's")
	DirAccess.remove_absolute(RENAMED_CATALOGUE)


func test_a_sentri_plays_the_starfury_shot_three_semitones_up() -> void:
	var cmd := CombatCommand.new()
	cmd.fire = true
	var sentri: Combatant = ShipAssembly.build(ShipCatalog.spec_for(&"centauri_sentri"), main.world, main.projectiles, {
		ShipAssembly.OPT_FACTION: Factions.RAIDERS, ShipAssembly.OPT_LEAN: true})
	main.world.spawn(sentri.ship, main.world.to_universe(main.ship.global_position + Vector3(0.0, 0.0, -400.0)))
	main.audio.watch_ship(sentri)
	await _ticks(1)
	sentri.cannon.set_combat_command(cmd)
	sentri.cannon.step(SimClock.now() + 3.0)
	var voices: Array[AudioStreamPlayer3D] = _voices_playing(&"raider_fire")
	assert_false(voices.is_empty())
	var stream: AudioStreamWAV = voices[0].stream as AudioStreamWAV
	var starfury: AudioStreamWAV = load(AudioDirector.SOUND_DIR.path_join("pulse_fire.wav")) as AudioStreamWAV
	assert_almost_eq(stream.get_length(), starfury.get_length(), 0.001, "as long as the Starfury's (Q82)")
