class_name FleetCase
extends GutTest
## The shared setup of the fleet tests: the real main scene, its physics rate and time scale raised together, and fleets brought in
## at a place clear of the player.

const SEED: int = 5
const SPEED_UP: float = 6.0
const TIME_LIMIT_S: float = 90.0

var main: Main
var spawner: FleetSpawner
var _rate_backup: int = 60
var _scale_backup: float = 1.0


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	DebugConsole.flags.invulnerable = false
	get_tree().paused = false


# The main scene on `path`; `set_up` changes it before it is built.
func _start(path: String, set_up: Callable = Callable()) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = path
	main.scenario_seed = SEED
	if set_up.is_valid():
		set_up.call(main)
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true
	spawner = main.services.fleets


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute_tokens(line.split(" ", false))


func _fly(seconds: float, done: Callable = Callable()) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup


# A fleet from data, for `faction` ("" its own), gathering at `at` (World-local) and facing -z.
func _add(data: Dictionary, arrive: StringName, at: Vector3, faction: StringName = &"", helm: StringName = &"free",
		closing: bool = false) -> FleetGroup:
	var full: Dictionary = {"id": "t", "name": "Test fleet", "text": "A line.", "faction": "earth_alliance", "capitals": [], "wings": []}
	full.merge(data, true)
	var fleet: Variant = FleetData.from_data(full)
	assert_true(fleet is Dictionary, str(fleet))
	return spawner.add({"fleet": fleet, "faction": faction if not faction.is_empty() else StringName(full["faction"]),
			"arrive": arrive, "at": main.world.to_universe(at), "forward": Vector3.FORWARD, "helm": helm, "closing": closing})


func _is_here(group: FleetGroup) -> bool:
	return group.state == FleetGroup.State.HERE


# How far the fleet's warships are off their places, the first one's taken as right, m.
func _off_places(group: FleetGroup) -> float:
	var worst: float = 0.0
	var lead: Vector3 = TierDirector.flying_position(group.capitals[0])
	for i: int in group.capitals.size():
		if FleetGroup.is_in_play(group.capitals[i]):
			var place: Vector3 = lead + group.basis * (group.places[i] - group.places[0])
			worst = maxf(worst, TierDirector.flying_position(group.capitals[i]).distance_to(place))
	return worst


# A warship's velocity in its fleet's frame, against the World's rest.
func _way_of(group: FleetGroup, ship: CapitalShip) -> Vector3:
	return group.basis.inverse() * (TierDirector.flying_velocity(ship) - main.world.rest_velocity())


# Every warship that rammed something from now on. `hulls_only`: only where both are big hulls.
func _count_rams(hulls_only: bool = false) -> Array[String]:
	var out: Array[String] = []
	(main.find_child("RamResolver", true, false) as RamResolver).ram_resolved.connect(func(info: HitInfo) -> void:
		var by: Node = instance_from_id(info.shooter_id) as Node
		if by is CapitalShip and (not hulls_only or instance_from_id(info.target_id) is CapitalShip):
			out.append(String(by.name)))
	return out
