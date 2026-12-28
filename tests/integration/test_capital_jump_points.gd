extends FleetCase
## A warship goes round a jump point as round a station (`capital_brain/points.rs`), in the real scene: one after an enemy that jumps keeps
## out of its funnel and takes up the fight again, while the enemy and an ally that goes with it are through.

const AT: Vector3 = Vector3(30000.0, 9000.0, 0.0)
const CHASE_MPS: float = 130.0

var brains: CapitalBrains
var _backup: Dictionary = {}


func before_each() -> void:
	super.before_each()
	for key: StringName in [&"perf_threads", &"tier_radius_m"]:
		_backup[key] = Settings.get_value(key)
	Settings.set_value(&"tier_radius_m", 0.0)  # full ships this far from the player too


func after_each() -> void:
	for key: StringName in _backup:
		Settings.set_value(key, _backup[key])
	Factions.reset()
	super.after_each()


func _begin(threads: int) -> void:
	Settings.set_value(&"perf_threads", threads)
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	Factions.apply_overrides([{"a": Factions.EARTH_ALLIANCE, "b": &"centauri", "relation": Factions.Relation.HOSTILE}])
	brains = CapitalBrains.of(main.world)
	for gate: Node in get_tree().get_nodes_in_group(Jumpgate.GROUP):
		gate.remove_from_group(Jumpgate.GROUP)


# One warship by itself at `off` from the place, already on its way along -z, its fighters left at home.
func _ship(type: StringName, off: Vector3, faction: StringName) -> CapitalShip:
	var ship: CapitalShip = _add({"faction": String(faction), "capitals": [{"type": String(type), "offset": [0, 0, 0], "fighters": 0}]},
			FleetData.PLACED, AT + off).capitals[0]
	ship.linear_velocity = main.world.rest_velocity() + Vector3(0.0, 0.0, -CHASE_MPS)
	return ship


# How near `ship` comes to the funnel of an open point that is not its own, m past the reach its wall kills at.
func _room_m(ship: CapitalShip) -> float:
	var least: float = INF
	for node: Node in get_tree().get_nodes_in_group(JumpVortex.GROUP):
		var point := node as JumpVortex
		if point.is_active() and not point.spares(ship):
			var at: Vector3 = point.true_frame().affine_inverse() * ship.global_position
			var radius: float = ship.damageable.bounding_radius
			least = minf(least, 0.0 if VortexHazard.inside(point.fit, at, radius) else at.length() - point.fit.mouth_radius_m - radius)
	return least


func test_a_warship_after_one_that_jumps_keeps_out_of_its_point() -> void:
	var seen: Array[String] = []
	for threads: int in [1, 1, 6]:  # a process's first scene starts a tick off from the later ones
		await _begin(threads)
		var prey: CapitalShip = _ship(&"ea_omega", Vector3.ZERO, Factions.EARTH_ALLIANCE)
		var hunter: CapitalShip = _ship(&"centauri_primus", Vector3(200.0, 400.0, 2600.0), &"centauri")
		prey.damageable.invulnerable = true
		var core: Object = SimCore.for_tree(get_tree()).core
		core.capital_set_orders(hunter.get_instance_id(), prey.get_instance_id(), 0, false, false)
		await _fly(1.0)
		assert_eq(int(brains.brain_state(hunter)["target"]), prey.get_instance_id(), "it is after it")
		core.capital_set_orders(prey.get_instance_id(), 0, 0, false, true)
		var room: Array[float] = [INF]
		var aside_mps: Array[float] = [0.0]
		await _fly(60.0, func() -> bool:
			room[0] = minf(room[0], _room_m(hunter))
			aside_mps[0] = maxf(aside_mps[0], (hunter.linear_velocity - main.world.rest_velocity()).slide(Vector3.FORWARD).length())
			return hunter.damageable.hull.destroyed)
		assert_eq(brains.gone, 1, "its prey is through")
		assert_gt(aside_mps[0], 20.0, "it went round, and did not just coast behind")
		assert_false(hunter.damageable.hull.destroyed, "it is not lost at the point")
		assert_between(room[0], 1.0, 20000.0, "it kept out of the funnel, of which it was near enough to matter")
		seen.append("%s, %.3f m, %.3f m/s" % [hunter.global_position - main.world.universe_to_local(UniversePos.new()), room[0], aside_mps[0]])
		gut.p(seen[-1])
		main.free()
	assert_eq(seen[2], seen[1], "the same with 1 and 6 threads")
