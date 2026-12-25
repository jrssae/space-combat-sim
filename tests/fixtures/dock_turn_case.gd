class_name DockTurnCase
extends RefCounted
## The shared setup of the tests of carriers that turn hard while their recalled fighters come in: many of one type in one scene, all
## with their fighters called home at once, each beginning its turn at a moment of its own.

const DT: float = 1.0 / 60.0
const SPEED_UP: int = 8
## The carriers stand this far apart on a square, m.
const APART_M: float = 12000.0
const ABREAST: int = 6


## Carriers of `type`, one for each of `turns` (`[turn of CarrierTurnCase.TURNS, its first moment in s after the recall, how far round in rad]`,
## and every how many s it turns so again, else once), fly until every fighter is home, `seconds` at most; `parallel` has the core's passes in
## parallel however small. Returns by carrier how many fighters were `out`, were `lost` and came `home`, how many were `in_hand` (being drawn in)
## as it began to turn, when the last was home (`home_s`, -1: not all) and its collisions (`rams`); each tick's `places` as a hash; and how many
## still have somebody they do not touch (`apart`).
static func fly(host: Node, type: StringName, turns: Array, seconds: float, parallel: bool = false) -> Dictionary:
	var fight: Dictionary = await SeededBattle.start(host, {SeededBattle.OPT_SHIPS: 0, SeededBattle.OPT_RAMS: true, SeededBattle.OPT_PARALLEL: parallel})
	var world: WorldFrame = fight["world"]
	var pool := ShipPool.new()
	pool.name = "ShipPool"
	pool.world = world
	pool.projectiles = world.get_node("Projectiles") as Node3D
	world.add_child(pool)
	var tree: SceneTree = host.get_tree()
	var n: int = turns.size()
	var before: Array = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = 60 * SPEED_UP
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = SPEED_UP
	var caps: Array[CapitalShip] = []
	for k: int in n:
		var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, "%s %d" % [type, k], Vector3.ZERO)
		world.spawn(cap, world.to_universe(Vector3(APART_M * (k % ABREAST), 0.0, APART_M * (k / ABREAST))), Basis.IDENTITY)
		cap.damageable.invulnerable = true
		if not on_pads(cap):
			cap.hangar.auto = false
			cap.hangar.prepare_pool()
		caps.append(cap)
	await tree.physics_frame
	for cap: CapitalShip in caps:
		cap.set_course(Vector3.ZERO, Vector3.ZERO, true)
	await _send_out(tree, caps)
	for again: int in 2:
		caps.map(_seat)
		for t: int in 60:
			await tree.physics_frame
	var out: Dictionary = {"out": caps.map(func(cap: CapitalShip) -> int: return crew(cap).size()), "rams": [], "home_s": [], "in_hand": [], "places": []}
	for k: int in n:
		out["rams"].append([])
		out["home_s"].append(-1.0)
		out["in_hand"].append(0)
	var clock: Array[float] = [0.0]
	var doing: Dictionary = {}  # ship id -> what it did a tick ago
	(fight["rams"] as RamResolver).ram_resolved.connect(func(info: HitInfo) -> void:
		var near: Array = range(n).map(func(k: int) -> float: return caps[k].global_position.distance_to(info.point))
		(out["rams"][near.find(near.min())] as Array).append("%.1f s: %s (%s) <- %s (%s), %.0f m/s" % [clock[0],
				HitResolver.name_of(info.target_id), doing.get(_ship_of(info.target_id), "-"), HitResolver.name_of(info.shooter_id), doing.get(_ship_of(info.shooter_id), "-"),
				info.relative_speed_mps]))
	var first: Array = caps.map(func(cap: CapitalShip) -> int: return dock_of(cap).dockings)
	for cap: CapitalShip in caps:
		if not on_pads(cap):
			cap.hangar.recall_all()
		else:
			for ship: Ship in crew(cap):
				cap.pads.recall(ship)
	var turned := PackedFloat32Array()
	var rates := PackedFloat32Array()
	turned.resize(n)
	rates.resize(n)
	for t: int in roundi(seconds / DT):
		clock[0] = t * DT
		for k: int in n:
			if (turns[k] as Array).size() > 3 and turned[k] > 0.0 and rates[k] == 0.0 and fmod(clock[0] - float(turns[k][1]), float(turns[k][3])) < DT:
				turned[k] = 0.0  # and once more
			if clock[0] < float(turns[k][1]) or (turned[k] > 0.0 and rates[k] == 0.0):
				continue
			if turned[k] == 0.0:
				out["in_hand"][k] = dock_of(caps[k]).held_entries().filter(func(e: Dictionary) -> bool: return not bool(e["flying"])).size()
			var axis: Vector3 = CarrierTurnCase.TURNS[turns[k][0]]
			rates[k] = CarrierTurnCase.next_rate(caps[k].spec, axis.abs().max_axis_index(), rates[k], turned[k], float(turns[k][2]))
			turned[k] += rates[k] * DT
			caps[k].angular_velocity = caps[k].global_basis * axis * rates[k]
		await tree.physics_frame
		var text: String = ""
		for k: int in n:
			var left: Array[Ship] = crew(caps[k])
			for ship: Ship in left:
				text += str(ship.global_position)
				doing[ship.get_instance_id()] = _doing(caps[k], ship)
			if left.is_empty() and float(out["home_s"][k]) < 0.0:
				out["home_s"][k] = clock[0]
		out["places"].append(text.hash())
		if not (out["home_s"] as Array).has(-1.0) and range(n).all(func(k: int) -> bool: return turned[k] > 0.0 and rates[k] == 0.0):
			break
	out["home"] = range(n).map(func(k: int) -> int: return dock_of(caps[k]).dockings - int(first[k]))
	out["lost"] = range(n).map(func(k: int) -> int: return int(out["out"][k]) - int(out["home"][k]) - crew(caps[k]).size())
	out["apart"] = pool.all_ships().filter(func(c: Combatant) -> bool: return not c.ship.get_collision_exceptions().is_empty()).size()
	Engine.physics_ticks_per_second = before[0]
	Engine.time_scale = before[1]
	Engine.max_physics_steps_per_frame = before[2]
	await SeededBattle.finish(fight)
	return out


## The dock `cap` takes its fighters in with: its hangar, or the pads of a carrier with cradles.
static func dock_of(cap: CapitalShip) -> CarrierDock:
	return cap.pads if on_pads(cap) else cap.hangar


## `cap`'s fighters that are out.
static func crew(cap: CapitalShip) -> Array[Ship]:
	if not on_pads(cap):
		return Array(cap.hangar.craft_out().map(func(e: Dictionary) -> Ship: return e["ship"]), TYPE_OBJECT, &"RigidBody3D", Ship)
	return Array(CarrierComplement.of(cap).craft_out().map(func(c: Combatant) -> Ship: return c.ship), TYPE_OBJECT, &"RigidBody3D", Ship)


# Every wing out: a hangar's at once, those on cradles by a launch.
static func _send_out(tree: SceneTree, caps: Array[CapitalShip]) -> void:
	for cap: CapitalShip in caps:
		if not on_pads(cap):
			CarrierTurnCase.man(cap, 9)
	if not on_pads(caps[0]):
		await tree.physics_frame
		return
	for t: int in 5:
		await tree.physics_frame
	for cap: CapitalShip in caps:
		cap.pads.scramble()
		CarrierComplement.of(cap).keep_near()
	for t: int in 180:
		await tree.physics_frame


static func _seat(cap: CapitalShip) -> void:
	if not on_pads(cap):
		CarrierTurnCase.seat(cap)
		return
	for c: Combatant in CarrierComplement.of(cap).craft_out():
		c.ship.global_transform = Transform3D(cap.global_basis, cap.global_transform * (WingBriefing.pilot_of(c).context.reach_place))
		c.ship.linear_velocity = cap.linear_velocity
		c.ship.angular_velocity = Vector3.ZERO


# The ship the body or marker `id` belongs to, by its id.
static func _ship_of(id: int) -> int:
	var body := instance_from_id(id) as Node
	while body != null and not body is Ship:
		body = body.get_parent()
	return body.get_instance_id() if body != null else 0


# What `ship` is doing at `cap`: its row's phase, whether cleared in, its lane, whether the hull swings, and where it is in the hull's frame.
static func _doing(cap: CapitalShip, ship: Ship) -> String:
	var dock: CarrierDock = dock_of(cap)
	if not dock.is_handling(ship):
		return "own pilot"
	var entry: Dictionary = dock._held[ship.get_instance_id()]
	return "phase %d%s lane %d%s at %s" % [dock._rows.phase_of(ship.get_instance_id()), " cleared" if bool(entry.get("cleared", false)) else "",
			entry["cradle"], " swinging" if dock._motion.swinging else "", (cap.global_transform.affine_inverse() * ship.global_position).round()]


## Whether `cap`'s fighters ride on cradles outside its hull.
static func on_pads(cap: CapitalShip) -> bool:
	return CarrierComplement.of(cap) != null


## A carrier for each of `count` moments from `first_s` on, `step_s` apart, turning half round to the right, and as many to the left.
static func half_turns(first_s: float, step_s: float, count: int) -> Array:
	var out: Array = []
	for way: StringName in [&"yaw_right", &"yaw_left"]:
		for k: int in count:
			out.append([way, first_s + step_s * k, PI])
	return out
