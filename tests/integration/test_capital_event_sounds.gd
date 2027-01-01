extends GutTest
## A capital's event sounds (`CapitalSounds`) in the real main scene: a Hyperion launching a Starfury asks for its hull's
## `launch` and `bay_doors` sounds once an event, where they happen; its break-up asks for `breakup` at each section's blast,
## leaving the first to a hull's `death` sound; a slot at `none` is silent; a ship that is gone is no
## error; a crowd of launches stays within the voices; beyond earshot takes none. The sounds here are the test's own.

const HULL: StringName = &"ea_hyperion"
const CATALOGUE: String = "user://test_capital_event_sounds.json"
const LAUNCH: StringName = &"test_launch"
const DOORS: StringName = &"test_bay_doors"
const BREAKUP: StringName = &"test_breakup"
const SPEED_UP: float = 4.0
const NEAR_M: float = 1500.0

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.waves_auto_start = false
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true
	for sound: StringName in [LAUNCH, DOORS, BREAKUP]:
		main.audio._streams[sound] = _silence()


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	DebugConsole.flags.invulnerable = false
	ShipCatalog.reset()
	if FileAccess.file_exists(CATALOGUE):
		DirAccess.remove_absolute(CATALOGUE)


# Ten seconds of nothing: long enough that every voice given it is still playing when it is looked at.
func _silence() -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_8_BITS
	wav.mix_rate = 8000
	var data := PackedByteArray()
	data.resize(80000)
	wav.data = data
	return wav


# The catalogue with the test's sounds in the hull's event slots, and `death` in its death's.
func _name_sounds(death: String = "none", launch: String = String(LAUNCH), doors: String = String(DOORS), breakup: String = String(BREAKUP)) -> void:
	var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ShipCatalog.FILE))
	for entry: Dictionary in parsed["ships"]:
		if entry["id"] == String(HULL):
			(entry["sounds"] as Dictionary).merge({"launch": launch, "bay_doors": doors,
					"breakup": breakup, "death": death}, true)
	var file := FileAccess.open(CATALOGUE, FileAccess.WRITE)
	file.store_string(JSON.stringify(parsed))
	file.close()
	assert_eq(ShipCatalog.use_file(CATALOGUE), "")


# A Hyperion `ahead_m` in front of the player, its bow across the player's nose, holding its course and its fire.
func _hyperion(ahead_m: float = NEAR_M) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(HULL, Factions.EARTH_ALLIANCE, "EAS Test", rest)
	assert_not_null(cap, "the Hyperion is generated (scripts/gen_assets.sh)")
	if cap == null:
		return null
	var player: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - player.z * ahead_m), Basis(player.z, player.y, -player.x))
	cap.set_course(Vector3.ZERO, rest)
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalBeams.of(main.world).hold(cap, true)
	cap.hangar.auto = false
	return cap


func _fly(seconds: float, done: Callable = Callable()) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup


# The voices playing the test's `sound`, the newest last.
func _voices(sound: StringName) -> Array[AudioStreamPlayer3D]:
	var found: Array[int] = []
	for i: int in main.audio.voices.all().size():
		if main.audio.voices._voices[i].playing and main.audio.voices._voices[i].stream == main.audio._streams[sound]:
			found.append(i)
	found.sort_custom(func(a: int, b: int) -> bool: return main.audio.voices._started[a] < main.audio.voices._started[b])
	var out: Array[AudioStreamPlayer3D] = []
	for i: int in found:
		out.append(main.audio.voices._voices[i])
	return out


# How far the newest voice of `sound` is from `at`, INF with none.
func _off(sound: StringName, at: Vector3) -> float:
	var playing: Array[AudioStreamPlayer3D] = _voices(sound)
	return playing[-1].global_position.distance_to(at) if not playing.is_empty() else INF


func test_a_launch_and_its_bay_door_are_heard_once_each_where_they_happen() -> void:
	_name_sounds()
	var cap: CapitalShip = _hyperion()
	if cap == null:
		return
	cap.hangar.prepare_pool()
	# These run after the director's own hook, in the same tick.
	var moves: Array[Dictionary] = []
	for bay: String in cap.bay_doors:
		var door := cap.bay_doors[bay] as BayDoorNode
		door.moving.connect(func(opening: bool, _at: Vector3) -> void:
			moves.append({"bay": bay, "opening": opening, "off": _off(DOORS, door.global_position)}))
	var launches: Array[Dictionary] = []
	cap.hangar.launched.connect(func(craft: Ship) -> void:
		launches.append({"off": _off(LAUNCH, craft.global_position), "at": craft.global_position}))
	assert_eq(cap.hangar.launch(&"starfury_ally", 1), 1)
	await _fly(20.0, func() -> bool: return not launches.is_empty())
	assert_eq(launches.size(), 1, "the Starfury left")
	assert_eq(moves.size(), 1, "one door moved, once")
	if launches.is_empty() or moves.is_empty():
		return
	assert_eq(main.audio.times_played(LAUNCH), 1, "one launch, one sound")
	assert_lt(float(launches[0]["off"]), 0.1, "at the craft")
	assert_eq(main.audio.times_played(DOORS), 1, "one sound as the door opens")
	assert_true(bool(moves[0]["opening"]))
	assert_lt(float(moves[0]["off"]), 0.1, "at the door")
	var door := cap.bay_doors[moves[0]["bay"]] as BayDoorNode
	assert_lt((launches[0]["at"] as Vector3).distance_to(door.global_position), 60.0, "the craft is in its bay's mouth")
	await _fly(float(HangarRules.DEFAULTS["door_idle_s"]) + 4.0, func() -> bool: return moves.size() > 1)
	assert_eq(main.audio.times_played(DOORS), 2, "and one as it shuts")
	assert_false(bool(moves[-1]["opening"]))
	assert_eq(main.audio.times_played(LAUNCH), 1)


func test_a_break_up_is_heard_at_each_sections_blast_the_first_as_the_death() -> void:
	for death: String in ["none", "explosion_capital"]:
		_name_sounds(death)
		var cap: CapitalShip = _hyperion(2500.0)
		if cap == null:
			return
		await wait_physics_frames(2)
		var before: int = main.audio.times_played(BREAKUP)
		var heard: Array[int] = []  # the sounds asked for by each blast's end
		var off: Array[float] = []
		var listen: Callable = func(at: Vector3, _spec: BlastSpec, _b: CapitalBreakup) -> void:
			heard.append(main.audio.times_played(BREAKUP) - before)
			off.append(_off(BREAKUP, at))
		var wrecks: CapitalWrecks = CapitalWrecks.of(main.world)
		wrecks.blast_set_off.connect(listen)
		cap.damageable.kill(HitInfo.CAUSE_CONSOLE)
		await _fly(8.0, func() -> bool: return heard.size() >= 3)
		wrecks.blast_set_off.disconnect(listen)
		wrecks._playing.clear()  # the next hull's blasts only
		assert_gte(heard.size(), 3, "it breaks up in steps (death %s)" % death)
		if heard.size() < 3:
			return
		var first: int = 0 if death != "none" else 1
		assert_eq(heard.slice(0, 3), [first, first + 1, first + 2], "a sound a blast (death %s)" % death)
		assert_lt(off[1], 0.1, "at the blast")
		assert_lt(off[2], 0.1, "at the blast")


func test_a_slot_at_none_is_silent() -> void:
	_name_sounds("none", "none", "none", "none")
	var cap: CapitalShip = _hyperion()
	if cap == null:
		return
	await wait_physics_frames(2)
	var breakup: CapitalBreakup = CapitalBreakup.from_ship(cap, cap.global_transform, Vector3.ZERO, Vector3.ZERO, null)
	var asked: int = main.audio.shots_played + main.audio.shots_culled
	var serial: int = main.audio.voices._serial
	cap.hangar.launched.emit(main.ship)
	assert_true(cap.set_bay_door(cap.bay_doors.keys()[0], true), "its door rolls")
	CapitalWrecks.of(main.world).blast_set_off.emit(cap.global_position, null, breakup)
	assert_eq(main.audio.shots_played + main.audio.shots_culled, asked, "nothing asked for")
	assert_eq(main.audio.voices._serial, serial, "no voice taken")


func test_a_ship_gone_mid_event_is_no_error() -> void:
	_name_sounds()
	var cap: CapitalShip = _hyperion()
	if cap == null:
		return
	await wait_physics_frames(2)
	var id: int = cap.get_instance_id()
	var breakup: CapitalBreakup = CapitalBreakup.from_ship(cap, cap.global_transform, Vector3.ZERO, Vector3.ZERO, null)
	assert_true(cap.set_bay_door(cap.bay_doors.keys()[0], true))
	assert_eq(main.audio.times_played(DOORS), 1)
	cap.queue_free()
	cap.hangar.launched.emit(main.ship)
	assert_eq(main.audio.times_played(LAUNCH), 1, "leaving this tick, still heard")
	await wait_physics_frames(2)
	assert_false(is_instance_valid(cap), "freed with its door rolling")
	assert_eq(_voices(DOORS).size(), 1, "the voice is the director's: it rings on")
	main.audio._capitals._on_launched(main.ship, id, 1)
	main.audio._capitals._on_door_moving(true, Vector3.ZERO, id, 2)
	assert_eq([main.audio.times_played(LAUNCH), main.audio.times_played(DOORS)], [1, 1], "a ship that is gone is silent")
	breakup.blasts = 2
	CapitalWrecks.of(main.world).blast_set_off.emit(main.ship.global_position, null, breakup)
	assert_eq(main.audio.times_played(BREAKUP), 1, "its wreck is heard without it")


func test_many_launches_at_once_stay_within_the_voices_and_earshot() -> void:
	_name_sounds()
	var cap: CapitalShip = _hyperion()
	if cap == null:
		return
	await wait_physics_frames(2)
	for i: int in 40:
		cap.hangar.launched.emit(main.ship)
		assert_lte(main.audio.voices_active(), AudioDirector.VOICES)
	assert_eq(main.audio.times_played(LAUNCH), 40, "each asked once")
	await wait_seconds(0.3)
	assert_eq(_voices(LAUNCH).size(), 1, "one hangar keeps one voice: its next launch fades its last")
	var door := cap.bay_doors.values()[0] as BayDoorNode
	door.global_position = main.ship.global_position + Vector3.RIGHT * (SoundReach.SILENT_M + 1000.0)
	var culled: int = main.audio.shots_culled
	door.set_open(true)
	assert_eq(main.audio.times_played(DOORS), 0, "a door beyond earshot takes no voice")
	assert_eq(main.audio.shots_culled, culled + 1)
