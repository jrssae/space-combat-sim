extends Node
## Records what the game sounds like at the player's ears in a scripted scene, without playing anything aloud: the real main scene
## headless on the Dummy audio driver, the Master bus taken after its limiter and written as a wave file. Run `scripts/sound_probe.gd`.
##
## Arguments after `--`: scene=<name> out=<wav path>
## Scenes: `raid_<m>` 12 raiders and 24 Starfuries firing and thrusting that far ahead; `wingmen` three beside the player, who fires too
## in the second half; `gate_<m>` the jumpgate opening that far ahead; `carrier_beam`, `carrier_engines`, `carrier_launch` and
## `carrier_jump` the Drakh carrier flown from the farthest zoom; `trip_<ship type>` that capital through its own jump point and back with two
## wings (first the start of the launch, then the trip), each voice that starts printed with its level at the camera.


## Fires in bursts and pushes to and fro, so that a ship stays where it was put.
class Noisy extends PilotBrain:
	var phase_s: float = 0.0
	var age_s: float = 0.0

	func think(_p: Perception, dt: float) -> PilotCommand:
		age_s += dt
		var cmd := PilotCommand.new()
		var t: float = fposmod(age_s + phase_s, 2.0)
		cmd.combat.fire = t < 1.2
		if t < 1.0:
			cmd.flight.main_left = 1.0
			cmd.flight.main_right = 1.0
		else:
			cmd.flight.retro_left = 1.0
			cmd.flight.retro_right = 1.0
		return cmd


var main: Main = null
var options: Dictionary = {"scene": "wingmen", "out": ""}


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		var parts: PackedStringArray = arg.split("=", true, 1)
		if parts.size() == 2:
			options[parts[0]] = parts[1]
	_run.call_deferred()


func _run() -> void:
	var scene: String = options["scene"]
	Settings.set_value(&"chase_distance", &"farther")
	Settings.set_value(&"engine_voice_cap", 24)
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.waves_auto_start = false
	main.raider_pool_size = 12
	main.ally_pool_size = 24
	main.player_ship = &"drakh_carrier" if scene.begins_with("carrier") else &"starfury_aurora"
	if scene.begins_with("trip_"):
		main.player_ship = StringName(scene.trim_prefix("trip_"))
	add_child(main)
	await _ticks(5)
	DebugConsole.flags.invulnerable = true
	if not scene.begins_with("gate"):
		var ship: Ship = main.ship
		ship.reset_to(Transform3D(ship.global_basis, ship.global_position + ship.global_basis.z * 60000.0))
		await _ticks(5)
	main.camera_rig.snap_chase()
	var record := AudioEffectRecord.new()
	record.format = AudioStreamWAV.FORMAT_16_BITS
	AudioServer.add_bus_effect(0, record)
	var before: Callable = func() -> void: record.set_recording_active(true)
	if scene.begins_with("raid_"):
		_ships(ShipPool.DEFAULT_TYPE, 12, float(scene.trim_prefix("raid_")))
		_ships(ShipPool.ALLY_TYPE, 24, float(scene.trim_prefix("raid_")))
		await _ticks(60)
		before.call()
		await _ticks(360)
	elif scene == "wingmen":
		_ships(ShipPool.ALLY_TYPE, 3, 150.0)
		await _ticks(60)
		before.call()
		await _ticks(240)
		main.debug_fire = true
		await _ticks(240)
	elif scene.begins_with("gate_"):
		var gate: Jumpgate = main.gates.gate()
		DebugConsole.registry.execute("gate approach %.2f" % (float(scene.trim_prefix("gate_")) / 1000.0))
		await _ticks(10)
		main.camera_rig.snap_chase()
		print("probe: camera to gate %.0f m" % get_viewport().get_camera_3d().global_position.distance_to(gate.vortex.global_position))
		before.call()
		await _ticks(10)
		gate.vortex.open(JumpVortex.Direction.ARRIVAL, 5.0)
		await _ticks(900)
	elif scene.begins_with("trip_"):
		await _trip(record)
	else:
		await _carrier(scene, before)
	main.debug_fire = false
	print("probe: %s camera %.0f m from the ship, voices %d, engines %d, culled %d" % [scene,
			get_viewport().get_camera_3d().global_position.distance_to(main.ship.global_position), main.audio.voices_active(),
			main.audio.engine_voices_sounding(), main.audio.shots_culled])
	record.set_recording_active(false)
	var wav: AudioStreamWAV = record.get_recording()
	var error: Error = wav.save_to_wav(options["out"]) if wav != null else ERR_DOES_NOT_EXIST
	print("probe: %s %s" % [options["out"], error_string(error)])
	get_tree().quit(0 if error == OK else 1)


func _carrier(scene: String, record: Callable) -> void:
	var cap: CapitalShip = (main.ship as FlownCapital).capital
	record.call()
	await _ticks(20)
	match scene:
		"carrier_beam":
			main.debug_fire = true
			await _ticks(600)
		"carrier_engines":
			main.debug_throttle = 1.0
			await _ticks(420)
			main.debug_throttle = 0.0
			await _ticks(120)
		"carrier_launch":
			main.own_ship.order_wings(cap, CarrierWing.Order.DEFEND, WingPage.ALL)
			await _ticks(900)
		"carrier_jump":
			DebugConsole.registry.execute("shipcmd jump open")
			await _ticks(1200)


# Two wings out (the first seconds of it kept as a file of their own), formed up with a hostile near so that none docks, then through the
# ship's own point and back.
func _trip(record: AudioEffectRecord) -> void:
	var cap: CapitalShip = (main.ship as FlownCapital).capital
	var jump: OwnJumpPoint = main.own_ship.jump
	get_tree().process_frame.connect(_log_voices)
	var wings: CarrierWings = cap.hangar.wings if cap.hangar != null else null
	record.set_recording_active(true)
	_mark("wings ordered out")
	for k: int in 2:
		DebugConsole.registry.execute("shipcmd wings will %d" % (k + 1))
	await _ticks(600)
	record.set_recording_active(false)
	record.get_recording().save_to_wav(String(options["out"]).replace(".wav", "_launch.wav"))
	DebugConsole.registry.execute("spawn raider idle 6000")
	await _ticks(2)
	main.ships.alive(ShipPool.DEFAULT_TYPE)[0].damageable.invulnerable = true
	get_tree().process_frame.disconnect(_log_voices)
	await _fast(150.0, func() -> bool: return cap.hangar == null or not cap.hangar.is_launching())
	DebugConsole.registry.execute("shipcmd wings form")
	await _fast(90.0, func() -> bool:
		var close: Vector2i = wings.formed_up(CarrierLeave.CLOSE_M) if wings != null else Vector2i.ONE
		return close.y > 0 and close.x == close.y)
	get_tree().process_frame.connect(_log_voices)
	_t0 = SimClock.now()
	record.set_recording_active(true)
	_mark("fighters out: %d" % (cap.hangar.out_count() if cap.hangar != null else 0))
	DebugConsole.registry.execute("shipcmd jump open")
	if jump.stage == OwnJumpPoint.Stage.CALLED:
		DebugConsole.registry.execute("shipcmd jump open")
	var stage: int = -1
	var phase: String = ""
	var passing := Vector2i(-1, -1)
	var ended_s: float = INF
	while SimClock.now() < ended_s and SimClock.now() - _t0 < 120.0:
		if jump.stage != stage:
			stage = jump.stage
			_mark("jump %s" % OwnJumpPoint.STAGE_NAMES[stage])
		var now: String = ""
		for vortex: JumpVortex in get_tree().get_nodes_in_group(JumpVortex.GROUP):
			if vortex.is_active():
				now += " %s %s" % [vortex.direction_name(), vortex.phase_name()]
		if now != phase:
			phase = now
			_mark("vortex%s" % phase)
		var transits: VortexTransits = VortexTransits.attach(main.world)
		var counts := Vector2i(transits.departures_done, transits.arrivals_done)
		if counts != passing:
			passing = counts
			_mark("gone in %d, come out %d" % [passing.x, passing.y])
		if stage == OwnJumpPoint.Stage.SHUT and phase == "" and ended_s == INF:
			ended_s = SimClock.now() + 4.0
		await get_tree().physics_frame
	get_tree().process_frame.disconnect(_log_voices)


var _t0: float = 0.0
var _seen: Dictionary[AudioStreamPlayer3D, float] = {}  # a voice -> where it played the frame before, -1 silent
var _found_at: float = -INF


func _mark(what: String) -> void:
	print("trip %6.2f  %s" % [SimClock.now() - _t0, what])


# Prints each voice that began since the last frame, with its level at the camera as Godot works it out.
func _log_voices() -> void:
	if SimClock.now() - _found_at > 0.5:
		_found_at = SimClock.now()
		for node: Node in get_tree().root.find_children("*", "AudioStreamPlayer3D", true, false):
			if not _seen.has(node as AudioStreamPlayer3D):
				_seen[node as AudioStreamPlayer3D] = -1.0
	var camera: Vector3 = get_viewport().get_camera_3d().global_position
	for voice: Variant in _seen.keys():
		if not is_instance_valid(voice):
			_seen.erase(voice)
			continue
		var it := voice as AudioStreamPlayer3D
		var at_s: float = it.get_playback_position() if it.playing else -1.0
		var sound: String = it.stream.resource_path.get_file().get_basename() if it.stream != null else ""
		if it.playing and (_seen[it] < 0.0 or at_s < _seen[it] - 0.2) and not it.name.begins_with("Engine") and not it.name.begins_with("Rcs"):
			var far_m: float = camera.distance_to(it.global_position)
			var level: float = minf(it.volume_db + linear_to_db(it.unit_size / maxf(far_m, 0.01)), it.max_db)
			if it.max_distance > 0.0:
				level += linear_to_db(maxf(1.0 - far_m / it.max_distance, 1e-4))
			_mark("    sound %-22s %6.1f dB  camera %5.0f m  %s/%s" % [sound if sound != "" else it.stream.resource_name, level, far_m, it.get_parent().name, it.name])
		_seen[it] = at_s


# Lets the game run fast until `done`, at most `seconds` of its time.
func _fast(seconds: float, done: Callable) -> void:
	Engine.physics_ticks_per_second = 480
	Engine.time_scale = 8.0
	Engine.max_physics_steps_per_frame = 8
	var from: float = SimClock.now()
	while SimClock.now() - from < seconds and not bool(done.call()):
		await get_tree().physics_frame
	Engine.physics_ticks_per_second = 60
	Engine.time_scale = 1.0


# `count` ships of `type` in a loose crowd `ahead_m` before the player, all firing and thrusting.
func _ships(type: StringName, count: int, ahead_m: float) -> void:
	var spread_m: float = clampf(0.15 * ahead_m, 40.0, 400.0)
	for i: int in count:
		var angle: float = TAU * float(i) / float(count)
		var off := Vector3(cos(angle), 0.4 * sin(angle), 0.3 * sin(2.0 * angle)) * spread_m * (0.5 + 0.5 * float(i % 3) / 2.0)
		if ahead_m < 500.0:
			off = Vector3((60.0 + 40.0 * float(i)) * (1.0 if i % 2 == 0 else -1.0), 10.0, ahead_m - 60.0)
		var at: Vector3 = main.ship.global_position - main.ship.global_basis.z * ahead_m + main.ship.global_basis * off
		var brain := Noisy.new()
		brain.phase_s = 2.0 * float(i) / float(count)
		main.ships.acquire("PROBE %d" % i, main.world.to_universe(at), Basis(Vector3.UP, angle) if ahead_m > 500.0 else main.ship.global_basis,
				main.ship.linear_velocity, brain, type)


func _ticks(n: int) -> void:
	for _i: int in n:
		await get_tree().physics_frame


## The player's hands off the controls.
class FakeSource extends InputSource:
	pass
