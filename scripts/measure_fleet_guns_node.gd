extends Node
## How long the guns, launchers and beams of capitals in a tight fleet, and near Babylon 5, hold for one another and the station
## (`friend_lane.rs`), and how often they hit them: four EA capitals abreast with their foes ahead, then abeam where each stands in
## the next one's way; and two either side of the station's dock with their foes beyond it. Nobody dies.
## Started by scripts/measure_friend_fire.gd; it reports.

const SPEED_UP: float = 8.0
const SECONDS: float = 60.0
const ABREAST_M: float = 450.0
const UP_M: float = 9000.0
## `only=<case>:<seed>` runs one fight alone, so several processes share the work.
const ONLY_ARG: String = "only="
const SEEDS: Array[int] = [1, 2, 3]
const OURS: Array[StringName] = [&"ea_omega", &"ea_nova", &"ea_omega", &"ea_hyperion"]
const THEIRS: Array[StringName] = [&"ea_omega", &"centauri_primus", &"ea_nova"]

var main: Main
var ships: Array[CapitalShip] = []
var _sides: Dictionary = {}
var _count: Dictionary = {}


func _ready() -> void:
	await _run("ahead", _foes_ahead)
	await _run("abeam", _foes_abeam)
	await _run("station", _foes_beyond_the_station)
	get_tree().quit()


# The one fight asked for, or none for all of them.
static func _only() -> String:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with(ONLY_ARG):
			return arg.trim_prefix(ONLY_ARG)
	return ""


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _start(seed_value: int) -> void:
	get_tree().paused = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = seed_value
	main.waves_auto_start = false
	add_child(main)
	await _ticks(2)
	for c: Combatant in main.ships.alive():
		if c != main.combatant:
			main.ships.release(c)
	ships = []
	_sides = {}
	_count = {}
	(main.world.get_parent().find_child("HitResolver", true, false) as HitResolver).hit_resolved.connect(func(info: HitInfo) -> void:
		_note(info.shooter_id, info.target_id, info.damage))
	CapitalBeams.of(main.world).set_hit_log(true)


func _capital(type: StringName, faction: StringName, at: Vector3, basis: Basis) -> void:
	var made: CapitalShip = CapitalShip.create(type, faction, "%s %d" % [type, ships.size()], main.world.rest_velocity())
	main.world.spawn(made, main.world.to_universe(at), basis)
	made.damageable.invulnerable = true
	made.hangar.auto = false
	ships.append(made)
	for node: Node in [made, made.damageable] + (made.rotors as Array).reduce(func(all: Array, r: CapitalRotor) -> Array: return all + [r, Damageable.of(r)], []):
		_sides[node.get_instance_id()] = faction


# The side a hit hull is on: a ship's, or the station's for anything of Babylon 5.
func _side(id: int) -> StringName:
	if not _sides.has(id):
		var node: Node = instance_from_id(id) as Node
		while node != null and not node is Station:
			node = node.get_parent()
		_sides[id] = &"station" if node != null else &""
	return _sides[id]


func _note(shooter: int, target: int, damage: float) -> void:
	if not shooter in _sides:
		return
	var by: StringName = _sides[shooter]
	var on: StringName = _side(target)
	var what: String = "station" if on == &"station" and by == Factions.EARTH_ALLIANCE else "friend" if on == by else "foe" if not on.is_empty() else "other"
	_count[what] = int(_count.get(what, 0)) + 1
	_count[what + "_hp"] = snappedf(float(_count.get(what + "_hp", 0.0)) + damage, 0.1)


func _fight(seconds: float) -> void:
	var before: Array = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
	Engine.physics_ticks_per_second = before[0]
	Engine.time_scale = before[1]
	Engine.max_physics_steps_per_frame = before[2]


# One case's line: the hits by whom they were on, and for each ship its shots' share of time held and its longest hold, guns | beams.
func _report(name_: String) -> void:
	for hit: Array in CapitalBeams.of(main.world).hit_log():
		var on: int = int(hit[0]) if not _side(int(hit[0])).is_empty() else int(hit[1])
		var by: StringName = _sides.get(int(hit[2]), &"")
		var what: String = "beam_" + ("station" if _side(on) == &"station" and by == Factions.EARTH_ALLIANCE else "friend" if _side(on) == by else "foe")
		_count[what] = snappedf(float(_count.get(what, 0.0)) + float(hit[3]), 0.1)
	var held := PackedStringArray()
	for cap: CapitalShip in ships:
		if CapitalGuns.of(main.world).has_method(&"friend_waits"):
			held.append("%s %s | %s" % [cap.targetable.display_name, _share(CapitalGuns.of(main.world).friend_waits(cap)), _share(CapitalBeams.of(main.world).friend_waits(cap))])
	_count["shots"] = CapitalGuns.of(main.world).shots
	print("FLEET %s %s held %s" % [name_, JSON.stringify(_count), "; ".join(held)])


static func _share(waits: PackedInt64Array) -> String:
	return "%.1f%% %.1fs" % [100.0 * float(waits[0]) / maxf(float(waits[1]), 1.0), float(waits[2]) / 60.0]


func _run(case: String, place: Callable) -> void:
	var only: String = _only()
	for seed_value: int in SEEDS:
		if not only.is_empty() and only != "%s:%d" % [case, seed_value]:
			continue
		await _start(seed_value)
		place.call(seed_value)
		await _fight(SECONDS)
		_report("%s seed %d" % [case, seed_value])
		main.queue_free()
		await _ticks(3)


# Four of ours side by side, bows along -z, `foes_at` the middle of the foes', which face them.
func _abreast(seed_value: int, foes_at: Vector3, spread: Vector3) -> void:
	var middle: Vector3 = main.ship.global_position + Vector3(0.0, UP_M, 0.0)
	for k: int in OURS.size():
		_capital(OURS[(k + seed_value) % OURS.size()], Factions.EARTH_ALLIANCE, middle + Vector3(ABREAST_M * (k - 1.5), 0.0, 0.0), Basis.IDENTITY)
	for k: int in THEIRS.size():
		_capital(THEIRS[(k + seed_value) % THEIRS.size()], Factions.RAIDERS, middle + foes_at + spread * float(k - 1), Basis.looking_at(-foes_at))


func _foes_ahead(s: int) -> void:
	_abreast(s, Vector3(0.0, 100.0 * s, -3000.0), Vector3(700.0, 0.0, 0.0))


func _foes_abeam(s: int) -> void:
	_abreast(s, Vector3(3200.0, 50.0 * s, 0.0), Vector3(0.0, 0.0, 700.0))


# Two of ours on one side of the station's dock, their foes on the other.
func _foes_beyond_the_station(s: int) -> void:
	var b5: Station = main.find_child("Station", true, false) as Station
	if b5 == null:
		b5 = get_tree().root.find_children("*", "Station", true, false)[0] as Station
	var at: Transform3D = b5.global_transform
	var side: Vector3 = at.basis.x.normalized()
	var along: Vector3 = at.basis.z.normalized()
	for k: int in 2:
		_capital(OURS[(k + s) % 2], Factions.EARTH_ALLIANCE, at.origin + side * 2200.0 + along * (600.0 * k + 300.0 * s), Basis.looking_at(-side))
		_capital(THEIRS[(k + s) % 3], Factions.RAIDERS, at.origin - side * 2200.0 + along * (600.0 * k + 300.0 * s), Basis.looking_at(side))
