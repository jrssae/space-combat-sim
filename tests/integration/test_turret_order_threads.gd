extends GutTest
## A capital's turret orders with threads (architecture §17.13): an Omega across the seeded battle (`SeededBattle`) whose turrets
## go from at will to a target and a part of it, another target, a cease fire and at will again, against a hostile one, aims,
## fires and lands the same byte for byte with one thread and six, and with the AI job threaded and delayed.

const TYPE: StringName = &"ea_omega"
const GAP_M: float = 1600.0
const TICKS: int = 660
## When each order is given (a tick), and what it is.
const SCRIPT: Dictionary[int, StringName] = {60: &"part", 240: &"fighter", 360: &"cease", 520: &"will"}

var _backup: Dictionary = {}


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	for key: StringName in [&"perf_threads", &"sim_step"]:
		_backup[key] = Settings.get_value(key)


func after_each() -> void:
	for key: StringName in _backup:
		Settings.set_value(key, _backup[key])


func test_the_orders_run_the_same_with_one_thread_and_six_and_threaded_or_delayed() -> void:
	var one: Dictionary = await _battle(1, &"threaded")
	assert_gt(int(one["shots_before"]), 0, "it fires before the cease fire")
	assert_lt(int(one["shots_during"]), 40, "then only bursts already begun end (%d)" % int(one["shots_during"]))
	assert_eq(int(one["shots_late"]), 0, "and a second later nothing")
	assert_gt(int(one["shots_after"]), 0, "and again once released")
	assert_eq(int(one["beam_ticks_held"]), 0, "no beam under the cease fire")
	for other: Array in [[6, &"threaded"], [6, &"delayed"]]:
		var run: Dictionary = await _battle(other[0], other[1])
		var first: int = -1
		for t: int in TICKS:
			if one["digests"][t] != run["digests"][t]:
				first = t
				break
		assert_eq(first, -1, "%s: every mount alike each tick (first difference at %d)" % [other, first])
		assert_true(one["beams"] == run["beams"], "%s: the same beam hits" % [other])


func _battle(threads: int, step: StringName) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	Settings.set_value(&"sim_step", step)
	var fight: Dictionary = await SeededBattle.start(self)
	var world: WorldFrame = fight["world"]
	var ships: Array[Combatant] = fight["ships"]
	var centre: Vector3 = ships[0].ship.global_position
	var ours: CapitalShip = _omega(world, Factions.EARTH_ALLIANCE, "Omega A", centre + Vector3(0.0, 0.0, GAP_M), Basis.IDENTITY)
	var theirs: CapitalShip = _omega(world, Factions.RAIDERS, "Omega B", centre - Vector3(0.0, 0.0, GAP_M), Basis(Vector3.UP, PI))
	CapitalGuns.of(world).hold(theirs, true)
	CapitalBeams.of(world).hold(theirs, true)
	var fighter: Combatant = null
	for c: Combatant in ships:
		if fighter == null and Factions.is_hostile(Factions.EARTH_ALLIANCE, c.targetable.faction_seen_by(Factions.EARTH_ALLIANCE)):
			fighter = c
	var guns: CapitalGuns = CapitalGuns.of(world)
	var beams: CapitalBeams = CapitalBeams.of(world)
	beams.set_hit_log(true)
	var orders := TurretOrders.new()
	var target: Dictionary = {}
	var out: Dictionary = {"digests": [], "beams": [], "shots_before": 0, "shots_during": 0, "shots_late": 0, "shots_after": 0, "beam_ticks_held": 0}
	var phase: String = "shots_before"
	for t: int in TICKS:
		match SCRIPT.get(t, &""):
			&"part":
				target = {"body": theirs.get_instance_id(), "part": CapitalOrders.PARTS["engines"]}
				orders.give(ours, TurretOrders.Order.MY_TARGET, target)
			&"fighter":
				target = {"body": fighter.ship.get_instance_id(), "part": 0} if is_instance_valid(fighter.ship) else {}
			&"cease":
				orders.give(ours, TurretOrders.Order.CEASE_FIRE, target)
				phase = "shots_during"
			&"will":
				orders.give(ours, TurretOrders.Order.AT_WILL, target)
				phase = "shots_after"
		orders.step(target)
		var before: int = _shots(guns, ours)
		await get_tree().physics_frame
		var fired: int = _shots(guns, ours) - before
		out[phase] += fired
		out["digests"].append(guns.digest())
		var landed: Array = beams.hit_log().map(func(e: Array) -> Array: return [t, e[3], e[5]])
		out["beams"].append_array(landed)
		beams.set_hit_log(true)
		if phase == "shots_during" and t > 362:
			out["beam_ticks_held"] += landed.size()
		if phase == "shots_during" and t > 430:
			out["shots_late"] += fired
	await SeededBattle.finish(fight)
	return out


func _shots(guns: CapitalGuns, ship: CapitalShip) -> int:
	var n: int = 0
	for k: int in guns.mounts_of(ship):
		n += int(guns.state(k)["shots"])
	return n


func _omega(world: WorldFrame, faction: StringName, label: String, at: Vector3, basis: Basis) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(TYPE, faction, label, Vector3.ZERO)
	assert_not_null(cap, "the Omega is generated (scripts/gen_assets.sh)")
	world.spawn(cap, world.to_universe(at), basis)
	cap.set_course(-basis.z, Vector3.ZERO)
	cap.damageable.invulnerable = true
	return cap
