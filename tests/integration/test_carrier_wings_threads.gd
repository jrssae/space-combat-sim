extends GutTest
## Two carriers' wings under changing orders either side of the seeded battle keep every ship's place and every wing's state,
## byte for byte, with one thread and six and between the threaded step and the delayed one.

const TICKS: int = 900
const GAP_M: float = 2600.0
const Order = CarrierWing.Order

var _backup: Dictionary = {}


func before_each() -> void:
	for key: StringName in [&"perf_threads", &"sim_step"]:
		_backup[key] = Settings.get_value(key)


func after_each() -> void:
	for key: StringName in _backup:
		Settings.set_value(key, _backup[key])


func test_ordered_wings_fly_the_same_with_one_thread_and_six() -> void:
	_same(await _battle(1, &"threaded"), await _battle(6, &"threaded"))


func test_ordered_wings_fly_the_same_threaded_and_delayed() -> void:
	_same(await _battle(6, &"threaded"), await _battle(6, &"delayed"))


func _same(a: Dictionary, b: Dictionary) -> void:
	assert_gt(int(a["sent"]), 6, "they launched")
	assert_eq(int(a["sent"]), int(b["sent"]))
	assert_eq(a["orders"], b["orders"], "the same wings at the end")
	var first: int = -1
	for t: int in TICKS:
		if a["ships"][t] != b["ships"][t]:
			first = t
			break
	assert_eq(first, -1, "every ship's place alike each tick (first at %d)" % first)


# What both carriers are told as the fight goes on.
func _order(t: int, caps: Array[CapitalShip]) -> void:
	for k: int in caps.size():
		var wings: CarrierWings = caps[k].hangar.wings
		match t:
			60:
				wings.give(0, Order.DEFEND)
			420:
				wings.give(0, Order.FORM_UP)
			540:
				wings.give(0, Order.ATTACK, caps[1 - k].targetable.get_instance_id())
			720:
				wings.give(0, Order.RECALL)
			800:
				wings.give(0, Order.AT_WILL)


func _battle(threads: int, step: StringName) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	Settings.set_value(&"sim_step", step)
	var fight: Dictionary = await SeededBattle.start(self)
	var ships: Array[Combatant] = fight["ships"]
	var world: WorldFrame = fight["world"]
	var pool := ShipPool.new()
	pool.name = "ShipPool"
	pool.world = world
	pool.projectiles = world.get_node("Projectiles") as Node3D
	world.add_child(pool)
	var centre: Vector3 = ships[0].ship.global_position
	var caps: Array[CapitalShip] = []
	for p: Array in [[&"ea_hyperion", Factions.EARTH_ALLIANCE, 1.0], [&"ea_omega", Factions.RAIDERS, -1.0]]:
		var basis: Basis = Basis.IDENTITY if float(p[2]) > 0.0 else Basis(Vector3.UP, PI)
		var cap: CapitalShip = CapitalShip.create(p[0], p[1], String(p[0]), Vector3.ZERO)
		assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % p[0])
		world.spawn(cap, world.to_universe(centre + Vector3(0.0, 0.0, GAP_M * float(p[2]))), basis)
		cap.damageable.invulnerable = true
		cap.hangar.auto = false
		cap.hangar.stock_from_loadout()
		cap.hangar.prepare_pool()
		caps.append(cap)
	var places: Array[int] = []
	for t: int in TICKS:
		_order(t, caps)
		await get_tree().physics_frame
		var text: String = ""
		for c: Combatant in pool.all_ships() + ships:
			if is_instance_valid(c.ship) and c.ship.visible:
				text += str(c.ship.global_position)
		for cap: CapitalShip in caps:
			text += str(cap.hangar.sent) + str(cap.hangar.recoveries)
		places.append(text.hash())
	var out: Dictionary = {"ships": places, "sent": caps[0].hangar.sent + caps[1].hangar.sent,
			"orders": caps.map(func(cap: CapitalShip) -> Dictionary: return cap.hangar.wings.state(0))}
	await SeededBattle.finish(fight)
	return out
