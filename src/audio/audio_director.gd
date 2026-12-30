class_name AudioDirector
extends Node3D
## The game's sound (architecture §15.1 D29, M2-T12). It plays the procedurally generated `sfx_combat` sounds through a pool of
## `VOICES` `AudioStreamPlayer3D`s (when all are busy the oldest voice is stolen), engine voices on the ships, and a few 2D
## players for warnings. Space is audible, as in the show (Q5): shots, hits and explosions play positionally, outside the ship.
##
## Hooks (`connect_combat`, `watch_ship`): cannon fire, a defensive turret's shot, a capital's bolt guns, the station grid's guns
## (`StationGrid.SOUND_NAME`), the interceptors' pulse (`interceptor_fire`), hits (`hit_hull`), destruction (`explosion`; a capital's
## `explosion_capital` where its `death` slot names it; a mine's own `mine_detonate`, M7-T64), the player's hull below 25 %
## (`warning_beep`, repeating) and a new selection (`target_blip`); a capital's beams, missiles, mines, drive, launches, bay doors and
## break-up are `CapitalSounds`', a jump vortex's are its own (`VortexSound`). The sounds of `sfx_picks` were picked by ear and
## are mostly clips of the show; `mine_detonate` and the squelches are ElevenLabs sounds (`docs/third-party.md`).
##
## Which of these a hull plays is its own choice (M10-T123): the `sounds` block of its catalogue entry (`HullSounds`), the
## rules above recorded per hull. A hull with no block (not built yet) plays the library's sound for each part.
##
## Engines (M5-T19, D60): each ship gets a looping voice per pod and the player's ship one per
## RCS cluster, children of the ship at their nozzles, so they follow it and a rebase. `EngineVoices` decides which sound
## (at most `settings.engine_voice_cap`: the player's first, then the nearest ships in range, re-ranked every
## `ENGINE_REALLOCATE_S`) and shapes each voice's attack and release on the frame's delta; a frame touches only those voices.
## The re-rank asks the native core for the ships near the listener (`SimCore.ships_near`, M5-T28: the rows the main thread
## holds after the tick's sync, tier rows never), so its work follows the ships in earshot, not the ships in play. A ship
## gets its voices whether or not it has a cannon (a civilian has none); `unwatch_ship` takes a ship's voices away for good,
## and a ship the pool parks drops out of the rows by itself.
##
## The menus' sounds (`ui_move`, `ui_accept`, `ui_back`) and the comms squelches (`radio_open`, `radio_close`; M5-T06) load
## beside these and play through `play_ui`. The front end has an `AudioDirector` of its own for them; they keep sounding while
## the tree is paused, because the pause menu is where they are heard.
##
## Four buses (M5-T03, D57; `AudioBuses`): `Master` over `SFX`, `UI` and `Comms`, in `default_bus_layout.tres` (created at run
## time if one is missing). Menu sounds play on `UI` (`play_ui`), the radio on `Comms` (`play_comms`, and `play_ui` of a radio
## sound), everything else on `SFX`. `settings.master_volume`, `sfx_volume`, `ui_volume` and `comms_volume` (0..1) are the buses'
## gains and apply the moment they change.
## The Dummy audio driver of a headless run plays silently, and nothing here errors without sound files.
##
## Console: provider `audio` (`sounds`, `voices_active`, `tails_fading`, `volume`, `engine_voices`, `engine_sounding`, `engine_frame_work`,
## `engine_rank_work`) and
## `sfx <name>` (play at the player; a burst plays once).

const SOUND_DIR: String = "res://assets/generated/sfx_combat"
const UI_SOUND_DIR: String = "res://assets/generated/sfx_ui"
const UI_SOUND_NAMES: Array[StringName] = [&"radio_open", &"radio_close"]
## The sounds picked by ear for the hulls, weapons, engines, jump points, bays and menus (`docs/third-party.md`).
const PICK_DIR: String = "res://assets/generated/sfx_picks"
const PICK_NAMES: Array[StringName] = [
		&"claw_grip", &"claw_release", &"cobra_bay_arm_retracts", &"cobra_bay_doors_close", &"cobra_bay_doors_open",
		&"cobra_bay_fighter_launch", &"drakh_beam", &"drakh_pulse_gun", &"drazi_beam", &"earth_beam", &"engine_capital_burning",
		&"engine_falkosi", &"engine_frazi", &"engine_freighter", &"engine_gravitic_large", &"engine_gravitic_medium",
		&"engine_gravitic_small", &"engine_maneuvering_jets", &"engine_minbari_fighter", &"engine_raider_fighter",
		&"engine_sentri", &"engine_shadow_battlecrab", &"engine_shadow_fighter", &"engine_shuttle",
		&"engine_sky_serpent_vorlon_fighter", &"engine_starfury", &"engine_victory", &"engine_whitestar",
		&"exile_heavy_plasma_gun", &"exile_light_gun", &"explosion", &"explosion_capital", &"frazi_gun", &"freighter_turret_gun",
		&"hangar_bay_doors", &"hangar_fighter_launch", &"hit_hull", &"hyperion_heavy_plasma_gun", &"hyperspace_enter",
		&"hyperspace_leave", &"interceptor_fire", &"jump_point_close", &"jump_point_held_open", &"jump_point_open",
		&"jumpgate_lights", &"mass_driver_charge", &"minbari_fighter_gun", &"missile_launch", &"narn_heavy_laser",
		&"narn_particle_gun", &"nova_pulse_gun", &"omega_heavy_gun", &"primus_gun", &"raider_fighter_gun", &"shadow_fighter_gun",
		&"shadow_scout_gun", &"shadow_slicer_beam", &"sharlin_beam", &"sky_serpent_gun", &"station_grid_heavy_gun",
		&"station_grid_light_gun", &"target_blip", &"ui_accept", &"ui_back", &"ui_move", &"victory_fusion_beam",
		&"victory_main_gun_charge", &"victory_main_gun_fire", &"vorchan_gun", &"vorlon_fighter_gun", &"vorlon_lightning_beam",
		&"warlock_beam", &"warlock_railgun", &"warning_beep", &"whitestar_neutron_laser", &"whitestar_pulse_gun", &"xill_gun"]
const SOUND_NAMES: Array[StringName] = [&"pulse_fire", &"raider_fire", &"turret_fire", &"gun_light", &"gun_medium",
		&"gun_railgun", &"gun_heavy", &"mine_detonate", &"main_burst", &"rcs_burst", &"weld_arc"]
## Looped for as long as it goes on: the engine bursts while their thrusters fire, the welder while it burns.
const LOOPS: Array[StringName] = [&"main_burst", &"rcs_burst", &"weld_arc"]
const BUS: StringName = AudioBuses.SFX  ## the bus the 3D voices and the engines play on
const VOICES: int = 16
const VOICE_RANGE_M: float = 6000.0  ## a 3D voice is not heard beyond this
const UI_VOICES: int = 4
const WARNING_HULL: float = 0.25
const WARNING_INTERVAL_S: float = 1.5
const CLUMP_S: float = 0.09  ## shots of a raining battery this close together are one sound

## The ship whose position the console's `sfx` and the distance checks refer to (the player's).
var player: Combatant = null

var _streams: Dictionary = {}  # StringName -> AudioStreamWAV
var _ui_voices: Array[AudioStreamPlayer] = []
var _warn_in_s: float = 0.0
var _played: Dictionary = {}  # StringName -> times played (tests and the console)
var _loops: Dictionary = {}  # StringName -> a looping copy of the stream
## The pooled 3D voices.
var voices: ShotVoices = null
## Engine-voice work of the last frame (tests, console): voices stepped and applied, and their ships checked and read.
var engine_frame_work: int = 0
## Shots and capitals' event sounds that took a voice, and those skipped as out of earshot (work-count readouts, tests).
var shots_played: int = 0
var shots_culled: int = 0
var _rains: Dictionary[String, bool] = {}  # by weapon: its battery rains in clumps
var _rain_heard: Dictionary[int, float] = {}  # by ship: when the last clump of its rain was heard
var _engines := EngineAudio.new()
var _capitals := CapitalSounds.new(self)
var _voice_cap: int = EngineVoices.DEFAULT_CAP  # the engines' and the capitals' drives' together
var _drives_granted: int = 0


func _ready() -> void:
	_ensure_buses()
	apply_all_volumes()
	_set_voice_cap(int(Settings.get_value(&"engine_voice_cap")))
	_engines.sim_of = _sim
	_engines.listener_at = listener_position
	Settings.changed.connect(_on_setting_changed)
	_load_sounds()
	voices = ShotVoices.new(self, VOICES, BUS, VOICE_RANGE_M)
	for i: int in UI_VOICES:
		var ui := AudioStreamPlayer.new()
		ui.name = "UiVoice%d" % i
		ui.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(ui)
		_ui_voices.append(ui)
	DebugConsole.registry.register_provider(&"audio", ConsoleVars.new({
		&"sounds": {"get": func() -> PackedStringArray: return sound_names(), "doc": "Sounds loaded"},
		&"voices_active": {"get": voices_active, "doc": "3D voices playing now (at most %d)" % VOICES},
		&"volume": {"get": func() -> float: return float(Settings.get_value(&"sfx_volume")),
				"set": func(value: Variant) -> void: Settings.set_value(&"sfx_volume", clampf(float(value), 0.0, 1.0)),
				"type": TYPE_FLOAT, "min": 0.0, "max": 1.0, "doc": "SFX gain 0..1 (settings.sfx_volume)"},
		&"engine_voices": {"get": engine_voices_granted, "doc": "Engine voices granted now (at most settings.engine_voice_cap)"},
		&"engine_sounding": {"get": engine_voices_sounding, "doc": "Engine voices playing now"},
		&"engine_frame_work": {"get": func() -> int: return engine_frame_work,
				"doc": "Engine voices and voiced ships touched in the last frame"},
		&"shots_culled": {"get": func() -> int: return shots_culled, "doc": "Gun shots and capitals' event sounds skipped as beyond earshot"},
		&"tails_fading": {"get": tails_fading, "doc": "Voices fading out as a ship's cut-off shot (T87)"},
		&"master_peak_db": {"get": bus_peak_db.bind(AudioBuses.MASTER),
				"doc": "Master bus peak now, dBFS (the limiter holds it under %.1f)" % SoundMix.LIMITER_CEILING_DB},
		&"sfx_peak_db": {"get": bus_peak_db.bind(AudioBuses.SFX), "doc": "SFX bus peak now, dBFS (above 0: the limiter is working)"},
		&"capital_weapon_voices": {"get": func() -> int: return _capitals.weapons.count(),
				"doc": "Capitals' beams, missiles and mines heard now (at most %d)" % CapitalWeaponSounds.VOICES},
		&"capital_drives": {"get": func() -> int: return _capitals.drives.granted(),
				"doc": "Capitals whose drive has a voice now (out of settings.engine_voice_cap)"},
		&"engine_rank_work": {"get": engine_allocate_work,
				"doc": "Ships the last engine-voice re-rank walked (the ones in earshot, not all in play)"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"sfx", "Play a sound at the player",
			[ConsoleArg.enum_required(&"name", SOUND_NAMES + PICK_NAMES)] as Array[ConsoleArg]), _cmd_sfx, self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	# A voice still sounding at quit would keep its stream alive past the scene ("resources still in use at exit").
	voices.stop_all()
	for ui: AudioStreamPlayer in _ui_voices:
		ui.stop()
		ui.stream = null
	_engines.stop_all()
	_capitals.drives.stop_all()


func _process(delta: float) -> void:
	voices.update(delta)
	_capitals.update(delta)
	if _capitals.drives.granted() != _drives_granted:
		_share_voices()
	_engines.update(delta, player)
	engine_frame_work = _engines.frame_work
	_update_warning(delta)


# --- sounds and voices ---------------------------------------------------------------------------------------------


## Names of the sounds that loaded.
func sound_names() -> PackedStringArray:
	var out := PackedStringArray()
	for sound_name: StringName in _streams:
		out.append(String(sound_name))
	out.sort()
	return out


func has_sound(sound_name: StringName) -> bool:
	return _streams.has(sound_name)


## How long `sound_name` is, s; 0 when it did not load.
func length_of(sound_name: StringName) -> float:
	return (_streams[sound_name] as AudioStream).get_length() if _streams.has(sound_name) else 0.0


## How many times `sound_name` has been played (tests).
func times_played(sound_name: StringName) -> int:
	return int(_played.get(sound_name, 0))


## 3D voices playing now.
func voices_active() -> int:
	return voices.active()


## A bus's peak level now (the louder channel), dBFS: the mix's headroom, read from the console and the tests.
func bus_peak_db(bus: StringName) -> float:
	var index: int = AudioServer.get_bus_index(bus)
	if index < 0:
		return AudioBuses.SILENT_DB
	return maxf(AudioServer.get_bus_peak_volume_left_db(index, 0), AudioServer.get_bus_peak_volume_right_db(index, 0))


## Plays `sound_name` at the World-local `at`, at its `SoundMix` level plus `volume_db`. With every voice busy the oldest is
## stolen. A gun's shot names its ship (`owner`, an instance id): that ship's previous shot then fades out (`ShotTails`).
## Returns the voice, or null when the sound is not loaded.
func play(sound_name: StringName, at: Vector3, volume_db: float = 0.0, pitch: float = 1.0, owner: int = 0) -> AudioStreamPlayer3D:
	if not _streams.has(sound_name):
		return null
	var voice: AudioStreamPlayer3D = voices.play(_streams[sound_name], at, SoundMix.level_db(sound_name) + volume_db,
			SoundMix.voice_unit_size_m(sound_name), pitch, owner)
	_played[sound_name] = times_played(sound_name) + 1
	return voice


## Whether `ship` is the one the player flies.
func is_own(ship: CapitalShip) -> bool:
	return player != null and is_instance_valid(player.ship) and player.ship.flown_body() == ship


## Voices fading out as a ship's cut-off shot (tests, console).
func tails_fading() -> int:
	return voices.tails.fading_count()


## Plays a gun's shot like `play`, unless it is beyond `range_m` of the listener: a shot that far cannot be heard,
## so it takes no voice (M5-T37, review L6). Returns the voice, or null when culled or not loaded.
func play_shot(sound_name: StringName, at: Vector3, volume_db: float = 0.0, pitch: float = 1.0, owner: int = 0,
		range_m: float = ShotCull.SOUND_RANGE_M) -> AudioStreamPlayer3D:
	var from: Variant = ShotCull.listener(self)
	if from != null and not ShotCull.within(from as Vector3, at, range_m):
		shots_culled += 1
		return null
	shots_played += 1
	return play(sound_name, at, volume_db, pitch, owner)


## Plays `sound_name` in 2D (menu sounds, warnings, the target blip) on the bus `AudioBuses.bus_of_sound` gives it: `UI` for a
## menu sound, `Comms` for a radio click, else `SFX`.
func play_ui(sound_name: StringName, volume_db: float = 0.0) -> AudioStreamPlayer:
	return _play_2d(sound_name, volume_db, AudioBuses.bus_of_sound(sound_name))


## Plays `sound_name` in 2D on the `Comms` bus, for the radio: a line of dialog, its open and close clicks (M5-T06).
func play_comms(sound_name: StringName, volume_db: float = 0.0) -> AudioStreamPlayer:
	return _play_2d(sound_name, volume_db, AudioBuses.COMMS)


func _play_2d(sound_name: StringName, volume_db: float, bus: StringName) -> AudioStreamPlayer:
	if not _streams.has(sound_name):
		return null
	var ui: AudioStreamPlayer = _ui_voices[0]
	for candidate: AudioStreamPlayer in _ui_voices:
		if not candidate.playing:
			ui = candidate
			break
	ui.stream = _streams[sound_name]
	ui.bus = bus
	ui.volume_db = SoundMix.level_db(sound_name) + volume_db
	ui.play()
	_played[sound_name] = times_played(sound_name) + 1
	return ui


func _load_sounds() -> void:
	_load_set(PICK_DIR, PICK_NAMES)
	var names: Array[StringName] = SOUND_NAMES.duplicate()
	for sound_name: StringName in HullSounds.named_sounds():  # a hull may name a library sound of its own
		if not names.has(sound_name) and not PICK_NAMES.has(sound_name):
			names.append(sound_name)
	_load_set(SOUND_DIR, names)
	_load_set(UI_SOUND_DIR, UI_SOUND_NAMES)
	for loop_name: StringName in LOOPS:
		loop_of(loop_name)


## A looping copy of `sound_name` for an engine voice (made once), null without the sound. The voices loop the whole file;
## `play` keeps the plain stream, so a burst played by name ends.
func loop_of(sound_name: StringName) -> AudioStreamWAV:
	if _loops.has(sound_name):
		return _loops[sound_name]
	if not _streams.has(sound_name):
		return null
	_loops[sound_name] = looped(_streams[sound_name], sound_name)
	return _loops[sound_name]


## A copy of `stream` that loops over its whole length, named `sound_name`.
static func looped(stream: AudioStreamWAV, sound_name: StringName) -> AudioStreamWAV:
	var loop: AudioStreamWAV = stream.duplicate() as AudioStreamWAV
	loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
	loop.loop_begin = 0
	loop.loop_end = int(loop.get_length() * float(loop.mix_rate))
	loop.resource_name = String(sound_name)
	return loop


func _load_set(dir: String, names: Array[StringName]) -> void:
	for sound_name: StringName in names:
		var path: String = dir.path_join("%s.wav" % sound_name)
		if not ResourceLoader.exists(path):
			push_warning("AudioDirector: %s is missing or not imported (run scripts/gen_assets.sh, then import); no %s" % [path, sound_name])
			continue
		var stream := load(path) as AudioStreamWAV
		if stream != null:
			_streams[sound_name] = stream


# --- volume ----------------------------------------------------------------------------------------------------------


## Sets the SFX bus gain from a 0..1 value.
func apply_volume(linear: float) -> void:
	apply_bus_volume(BUS, linear)


## Sets `bus`'s gain from a 0..1 value.
func apply_bus_volume(bus: StringName, linear: float) -> void:
	var index: int = AudioServer.get_bus_index(bus)
	if index >= 0:
		AudioServer.set_bus_volume_db(index, AudioBuses.volume_db(linear))


## Sets every bus from its volume setting.
func apply_all_volumes() -> void:
	for bus: StringName in AudioBuses.NAMES:
		apply_bus_volume(bus, float(Settings.get_value(AudioBuses.setting_of(bus))))


# A layout without a bus (a project from before M5-T03) gets it here, sending to Master.
func _ensure_buses() -> void:
	for bus: StringName in AudioBuses.NAMES:
		if bus == AudioBuses.MASTER or AudioServer.get_bus_index(bus) >= 0:
			continue
		AudioServer.add_bus()
		var index: int = AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, bus)
		AudioServer.set_bus_send(index, AudioBuses.MASTER)


func _on_setting_changed(key: StringName, value: Variant) -> void:
	var bus: StringName = AudioBuses.bus_of_setting(key)
	if bus != &"":
		apply_bus_volume(bus, float(value))
	elif key == &"engine_voice_cap":
		_set_voice_cap(int(value))


func _set_voice_cap(value: int) -> void:
	_voice_cap = value
	_capitals.drives.voices = CapitalDrives.voices_for(value)
	_share_voices()


# The capitals' drives take their voices out of the engines' cap, so the mix never grows with them.
func _share_voices() -> void:
	_drives_granted = _capitals.drives.granted()
	_engines.set_cap(_voice_cap - _drives_granted)


# --- hooks -------------------------------------------------------------------------------------------------------------


## Wires the combat events: hits, explosions, the capitals' launches, bay doors and break-ups, the player's warnings and
## target blip.
func connect_combat(resolver: HitResolver, destruction: DestructionDirector, p_player: Combatant) -> void:
	if resolver != null:
		resolver.hit_resolved.connect(func(info: HitInfo) -> void: play(&"hit_hull", info.point, 0.0, randf_range(0.92, 1.08)))
	if destruction != null:
		destruction.ship_destroyed.connect(func(c: Combatant, _info: HitInfo) -> void:
			play(HullSounds.sound(HullSounds.hull_of(c), "death", &"explosion"), destruction.last_blast_position))
		destruction.buoy_destroyed.connect(func(buoy: NavBuoy, _info: HitInfo) -> void: play(&"explosion", buoy.global_position, -3.0, 1.15))
		destruction.player_destroyed.connect(func(_info: HitInfo) -> void:
			if player.ship.flown_body() != player.ship:
				return  # a capital's death is heard below
			play(HullSounds.sound(HullSounds.hull_of(player), "death", &"explosion"), destruction.last_blast_position))
		destruction.capital_destroyed.connect(func(cap: CapitalBody, _info: HitInfo) -> void:
			var hull: StringName = (cap as CapitalShip).type_id if cap is CapitalShip else &""
			play(HullSounds.sound(hull, "death", &""), destruction.last_blast_position))
		destruction.mine_exploded.connect(func(at: Vector3) -> void: play(&"mine_detonate", at))
		_capitals.connect_to(destruction)
	follow_player(p_player)


## Makes `p_player` the ship the warnings and the target blip are for (the first spawn, and a change of ship, M10-T98).
func follow_player(p_player: Combatant) -> void:
	player = p_player
	if player != null:
		player.ship.targeting.target_changed.connect(func(id: int) -> void:
			if id != TargetingSystem.NO_TARGET:
				play_ui(&"target_blip"))


## Gives a ship its gun sounds, its missiles', its turrets' and its engine voices, as its hull names them (`HullSounds`). A hull without a
## cannon (a civilian) still gets the last.
func watch_ship(combatant: Combatant) -> void:
	if combatant == null:
		return
	var hull: StringName = HullSounds.hull_of(combatant)
	var weapon: WeaponSpec = combatant.ship.spec.weapon if combatant.ship != null and combatant.ship.spec != null else null
	var shot: StringName = HullSounds.gun(hull, weapon.resource_path.get_file().get_basename() if weapon != null else "")
	if combatant.cannon != null and shot != &"":
		# `shot_fired` sounds on both bolt paths; `projectile_fired` is silent for the AI cannons' rows (M4-T35).
		var owner: int = combatant.get_instance_id()
		combatant.cannon.shot_fired.connect(func(_index: int, at: Vector3) -> void:
			play_shot(shot, at, 0.0, GunSounds.jitter(), owner))
	if combatant.ship.is_node_ready():
		_watch_mounts(combatant)
	else:
		combatant.ship.ready.connect(_watch_mounts.bind(combatant), CONNECT_ONE_SHOT)  # its mounts come with its hardpoints
	_add_engine_voices(combatant)


# A turret's shot sounds where it leaves the barrel (M5-T21), a missile where it hangs, as the hull names them.
func _watch_mounts(combatant: Combatant) -> void:
	var hull: StringName = HullSounds.hull_of(combatant)
	if combatant.missiles != null:
		var weapon: String = combatant.missiles.weapon.resource_path.get_file().get_basename()
		var owner: int = CapitalWeaponSounds.owner_of(combatant.get_instance_id(), weapon)  # apart from its guns' voice
		combatant.missiles.launched.connect(func(at: Vector3, _left: int) -> void:
			play_shot(HullSounds.gun(hull, weapon), at, 0.0, GunSounds.jitter(), owner))
	var shot: StringName = HullSounds.sound(hull, "turrets", &"turret_fire")
	if shot == &"":
		return
	for mount: TurretMount in combatant.turrets:
		var sound: Callable = _on_turret_fired.bind(shot, mount.get_instance_id())
		if not mount.shot_fired.is_connected(sound):
			mount.shot_fired.connect(sound)


func _on_turret_fired(at: Vector3, shot: StringName, mount_id: int) -> void:
	play_shot(shot, at, 0.0, GunSounds.jitter(), mount_id)


## Gives the station's defense grid its sounds (M7-T07): each kind's shot (`StationGrid.SOUND_NAME`, M10-T87) pitched and
## levelled per kind, at the muzzle for every shot (a battery's pulse too, M7-T41) and at the meeting when a pulse takes a
## projectile. Each mount is one voice: its next shot fades its last (`ShotTails`).
func watch_grid(grid: StationGrid) -> void:
	if grid == null:
		return
	for mount: TurretMount in grid.mounts:
		var kind: StationGrid.Kind = mount.grid_kind as StationGrid.Kind
		var args: Array = [StationGrid.SOUND_NAME[kind], StationGrid.SOUND_DB[kind], StationGrid.SOUND_PITCH[kind],
				mount.get_instance_id()]
		var sound: Callable = _on_grid_sound.bindv(args)
		if not mount.shot_fired.is_connected(sound):
			mount.shot_fired.connect(sound)
			mount.intercepted.connect(_on_grid_intercept.bindv(args))


## Gives the capitals' guns their sounds, as each hull names them (`HullSounds`): each bolt gun's shot by its weapon
## (`GunSounds` the library's, M10-T87; a ship is one voice, its next shot fading its last), and the interceptor batteries the
## grid battery's pulse at its pitch and level (M10-T13), at the muzzle for every pulse and at the meeting when a pulse takes
## a shot. What its launchers let go is `CapitalWeaponSounds`'.
func watch_capital_guns(guns: CapitalGuns) -> void:
	if guns == null:
		return
	_capitals.weapons.connect_guns(guns)
	if not guns.shot_fired.is_connected(_on_capital_shot):
		guns.shot_fired.connect(_on_capital_shot)
	if not guns.pulse_fired.is_connected(_on_capital_pulse):
		guns.pulse_fired.connect(_on_capital_pulse)
		guns.pulse_met.connect(func(at: Vector3, _color: Color, weapon: String, ship_id: int) -> void:
			_on_capital_pulse(at, weapon, ship_id))


func _on_capital_shot(at: Vector3, weapon: String, ship_id: int) -> void:
	var sound: StringName = HullSounds.gun(_capital_hull(ship_id), weapon)
	if sound != &"" and not _in_a_clump(weapon, ship_id):
		_capitals.weapons.shot(sound, at, GunSounds.volume_db(sound), GunSounds.jitter(), ship_id, ship_id)


# Whether a shot of a raining battery (`WeaponSpec.uneven_clumps`) falls together with one of its ship's already heard: a clump is one sound.
func _in_a_clump(weapon: String, ship_id: int) -> bool:
	if not _rains.has(weapon):
		var spec: WeaponSpec = WeaponSpec.of_weapon(StringName(weapon))
		_rains[weapon] = spec != null and spec.uneven_clumps > 0
	if not _rains[weapon]:
		return false
	var now: float = SimClock.now()
	var last: float = _rain_heard.get(ship_id, -INF)
	if absf(now - last) < CLUMP_S:
		return true
	_rain_heard[ship_id] = now
	return false


func _on_capital_pulse(at: Vector3, weapon: String, ship_id: int) -> void:
	var kind: StationGrid.Kind = StationGrid.Kind.INTERCEPTOR
	var sound: StringName = HullSounds.interceptor(_capital_hull(ship_id), weapon, StationGrid.SOUND_NAME[kind])
	if sound != &"":
		_capitals.weapons.shot(sound, at, StationGrid.SOUND_DB[kind], StationGrid.SOUND_PITCH[kind] * GunSounds.jitter(), ship_id, 0)


# The catalogue type of the capital `ship_id`, &"" when it is gone or not a capital.
func _capital_hull(ship_id: int) -> StringName:
	var ship := instance_from_id(ship_id) as CapitalShip if ship_id != 0 and is_instance_id_valid(ship_id) else null
	return ship.type_id if ship != null else &""


func _on_grid_sound(at: Vector3, sound: StringName, volume_db: float, pitch: float, owner: int) -> void:
	play_shot(sound, at, volume_db, pitch * GunSounds.jitter(), owner)


func _on_grid_intercept(at: Vector3, _color: Color, sound: StringName, volume_db: float, pitch: float, owner: int) -> void:
	_on_grid_sound(at, sound, volume_db, pitch, owner)


## Engine voices granted now.
func engine_voices_granted() -> int:
	return _engines.granted()


## Engine voices playing now.
func engine_voices_sounding() -> int:
	return _engines.sounding()


## Engine voices granted to `ship` now (tests).
func engine_voices_of(ship: Ship) -> int:
	return _engines.voices_of(ship)


## Ships with engine voices.
func engine_ship_count() -> int:
	return _engines.ship_count()


## Work of the last re-rank: the player and each ship the core listed that the walk looked at (not the ships in play).
func engine_allocate_work() -> int:
	return _engines.allocate_work()


## Takes `combatant`'s engine voices away for good: playing ones stop and are freed, and the ship is never heard again. For a
## ship that leaves for good (traffic despawned, not parked: a parked ship leaves the rows and falls silent by itself).
func unwatch_ship(combatant: Combatant) -> void:
	_engines.remove_ship(combatant)


## Re-ranks which ships are heard: the player's first, then the nearest in range, as the native core lists them. Runs every
## `EngineAudio.REALLOCATE_S` by itself.
func reallocate_engines() -> void:
	_engines.reallocate(player)


# --- engines and warnings --------------------------------------------------------------------------------------------


# Gives a ship its voice nodes once its layout exists.
func _add_engine_voices(combatant: Combatant) -> void:
	if combatant.ship.flown_body() != combatant.ship:
		return  # a capital's drive is `CapitalDrives`'
	if not combatant.ship.is_node_ready():
		combatant.ship.ready.connect(_add_engine_voices.bind(combatant), CONNECT_ONE_SHOT)  # its layout comes with its build
		return
	var hull: StringName = HullSounds.hull_of(combatant)
	var loops: Dictionary = {}  # the slots `EngineAudio` fills, each with the hull's sound
	for part: Array in [[&"main_burst", "main"], [&"rcs_burst", "rcs"]]:
		var loop: AudioStreamWAV = loop_of(HullSounds.engine(hull, part[1], part[0]))
		if loop != null:
			loops[part[0]] = loop
	_engines.add_voices(combatant, combatant == player, loops, BUS)


## Where the game is heard from: the camera, else the player's ship.
func listener_position() -> Vector3:
	var camera: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera != null:
		return camera.global_position
	return player.ship.global_position if player != null and is_instance_valid(player.ship) else Vector3.ZERO


func _sim() -> SimCore:
	return SimCore.for_tree(get_tree()) if is_inside_tree() else null


func _update_warning(delta: float) -> void:
	if player == null or not is_instance_valid(player.ship):
		return
	var life: ShipLife = ShipLife.of(player.ship.flown_body())
	var fraction: float = life.share if life != null else 1.0
	if fraction >= WARNING_HULL or player.damageable.hull.destroyed:
		_warn_in_s = 0.0
		return
	_warn_in_s -= delta
	if _warn_in_s <= 0.0:
		_warn_in_s = WARNING_INTERVAL_S
		play_ui(&"warning_beep")


# --- console ---------------------------------------------------------------------------------------------------------


func _cmd_sfx(args: Dictionary) -> ConsoleResult:
	var sound_name: StringName = StringName(args[&"name"])
	if not has_sound(sound_name):
		return ConsoleResult.failure("%s is not loaded (run scripts/gen_assets.sh, then import)" % sound_name)
	var at: Vector3 = player.ship.global_position if player != null and is_instance_valid(player.ship) else Vector3.ZERO
	play(sound_name, at)
	return ConsoleResult.line("playing %s" % sound_name)
