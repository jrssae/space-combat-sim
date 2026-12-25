extends GutTest
## Two carriers' wings under changing orders either side of the seeded battle keep every ship's place and every wing's state,
## byte for byte, with one thread and six and between the threaded step and the delayed one. So do carriers leaving with theirs.

const TICKS: int = 900
const GAP_M: float = 2600.0
## How near its hull a wing keeps here: the fight goes on across the limit.
const REACH_M: float = 1200.0
## A battle the carriers leave: when they are told to, and how long it runs.
const LEAVE_AT: int = 780
const LEAVE_TICKS: int = 2700
const LEAVE_SHIPS: int = 40
## How far ahead they open their points: past the longer one's bow (844 m) by more than it flies at 80 m/s while the point forms.
const LEAVE_AHEAD_M: float = 1500.0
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


func test_carriers_leave_with_their_wings_the_same_with_one_thread_and_six_and_threaded_or_delayed() -> void:
	var one: Dictionary = await _battle(1, &"threaded", true)
	assert_gt(int(one["followed"]), 0, "fighters went through after them")
	for other: Array in [[6, &"threaded"], [6, &"delayed"]]:
		var again: Dictionary = await _battle(other[0], other[1], true)
		_same(one, again)
		assert_eq(one["followed"], again["followed"])


func _same(a: Dictionary, b: Dictionary) -> void:
	assert_gt(int(a["sent"]), 6, "they launched")
	assert_eq(int(a["sent"]), int(b["sent"]))
	assert_eq(a["orders"], b["orders"], "the same wings at the end")
	var first: int = -1
	for t: int in (a["ships"] as Array).size():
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


# Both carriers turn their sterns to each other and jump out, with whoever is close after a few seconds.
func _leave(t: int, caps: Array[CapitalShip], leaves: Array[CarrierLeave]) -> void:
	var brains: CapitalBrains = CapitalBrains.of(caps[0].get_parent())
	for cap: CapitalShip in caps:
		if t == 10:
			cap.hangar.wings.give(0, Order.DEFEND)
		elif t == LEAVE_AT:
			cap.jump_anchor["position"] = Vector3(0.0, 0.0, -LEAVE_AHEAD_M)
			var leave: CarrierLeave = brains.call_up(cap)
			leave.wait_s = 1.0
			leaves.append(leave)
			SimCore.for_tree(get_tree()).core.capital_set_orders(cap.get_instance_id(), 0, 0, false, true)
		elif t == LEAVE_AT + 30:
			cap.global_basis = cap.global_basis.rotated(Vector3.UP, PI)  # a captain opens no point toward its enemy
			cap.angular_velocity = Vector3.ZERO
			cap.linear_velocity = -cap.global_basis.z * 80.0  # up to speed: a heavy hull takes half a minute
			_astern(cap)


func _flying(cap: CapitalShip) -> Array[Combatant]:
	return CarrierLeave.new(cap).crew()


# Its fighters as they are after half a minute of forming up: behind it, at its speed.
func _astern(cap: CapitalShip) -> void:
	var i: int = 0
	for c: Combatant in _flying(cap):
		var spot := Vector3(-70.0 + 70.0 * (i % 3), 20.0, CarrierLeave.ASTERN_M + 80.0 * floorf(i / 3.0) + cap.length_m() * 0.5)
		c.ship.global_transform = Transform3D(cap.global_basis, cap.to_global(spot))
		c.ship.linear_velocity = cap.linear_velocity
		c.ship.angular_velocity = Vector3.ZERO
		i += 1


func _battle(threads: int, step: StringName, leaving: bool = false) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	Settings.set_value(&"sim_step", step)
	var fight: Dictionary = await SeededBattle.start(self, {SeededBattle.OPT_SHIPS: LEAVE_SHIPS} if leaving else {})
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
		if not leaving:
			cap.hangar.options["wing_reach_m"] = REACH_M
			cap.hangar.options["reach_margin_m"] = 200.0
		caps.append(cap)
	var places: Array[int] = []
	var leaves: Array[CarrierLeave] = []
	for t: int in LEAVE_TICKS if leaving else TICKS:
		if leaving:
			_leave(t, caps, leaves)
		else:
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
			"followed": leaves.reduce(func(n: int, leave: CarrierLeave) -> int: return n + leave.followed, 0),
			"orders": caps.map(func(cap: CapitalShip) -> Dictionary: return cap.hangar.wings.state(0))}
	await SeededBattle.finish(fight)
	return out
