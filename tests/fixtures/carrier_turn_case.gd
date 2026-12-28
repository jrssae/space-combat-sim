class_name CarrierTurnCase
extends RefCounted
## The shared setup of the tests of a carrier that swings round among its fighters: its wings out and in their places without the
## minutes a launch takes, and half turns at the hull's full rate.

const DT: float = 1.0 / 60.0
## The hull's own axis each turn is about.
const TURNS: Dictionary[StringName, Vector3] = {&"yaw_right": Vector3.DOWN, &"yaw_left": Vector3.UP, &"pitch_up": Vector3.RIGHT,
		&"pitch_down": Vector3.LEFT, &"roll_right": Vector3.FORWARD}
## The carriers of one scene stand this far apart, m.
const APART_M: float = 12000.0


## The first `wings` of `cap`'s wings are out, told to form up.
static func man(cap: CapitalShip, wings: int) -> void:
	var h: CapitalHangar = cap.hangar
	var sizes: Array = h.options["wings"]
	for k: int in mini(wings, sizes.size()):
		h._wings_gone.append(k)
		for type: StringName in HangarCraft.next_fighters(h.stock, int(sizes[k])):
			var c: Combatant = HangarCraft.acquire(ShipPool.for_tree(h.get_tree()), h, WorldFrame.of(cap), cap, h.carrier(), h.cradles, 0, type, h.sent, k)
			c.ship.tier_exempt = true
			h.stock[type] = int(h.stock[type]) - 1
			h.sent += 1
			var key: int = c.ship.get_instance_id()
			var lost: Callable = h._on_craft_destroyed.bind(key)
			h._out[key] = {"ship": c.ship, "combatant": c, "type": type, "lost": lost}
			c.damageable.destroyed.connect(lost)
			h._rows.keep_clear_of(key, c.ship.get_rid())
			h.wings.joined(k, key, c)
			c.ship.global_position = h.carrier().to_global(Vector3(3000.0 + 60.0 * h.sent, 500.0, 0.0))
		h.wings.give(k, CarrierWing.Order.FORM_UP)
	h.wings.step()
	h.set_physics_process(true)  # a hangar with nobody out sleeps, and no launch woke it


## Every fighter out is in its place, at the carrier's speed.
static func seat(cap: CapitalShip) -> void:
	var body: RigidBody3D = cap.hangar.carrier()
	for w: CarrierWing in cap.hangar.wings.list:
		for c: Combatant in w.flying():
			c.ship.global_transform = Transform3D(body.global_basis, body.global_transform * cap.hangar.wings.place_of(w, c))
			c.ship.linear_velocity = body.linear_velocity
			c.ship.angular_velocity = Vector3.ZERO


## A carrier of `type` for each of `turns` (`[turn, wings out]`) comes half round at its full rate with its fighters in formation, and
## flies on for the rest of `seconds`. Returns by carrier how many were out, how many of them were lost and formed up again, every
## collision, each tick's places as a hash, and where the middle of each wing lay off its carrier, World, before the turn and at the end.
static func fly(host: Node, type: StringName, turns: Array, seconds: float) -> Dictionary:
	var fight: Dictionary = await SeededBattle.start(host, {SeededBattle.OPT_SHIPS: 0, SeededBattle.OPT_RAMS: true})
	var world: WorldFrame = fight["world"]
	var pool := ShipPool.new()
	pool.name = "ShipPool"
	pool.world = world
	pool.projectiles = world.get_node("Projectiles") as Node3D
	world.add_child(pool)
	var rams: PackedStringArray = []
	(fight["rams"] as RamResolver).ram_resolved.connect(func(info: HitInfo) -> void: rams.append("%s <- %s, %.0f m/s" % [
			HitResolver.name_of(info.target_id), HitResolver.name_of(info.shooter_id), info.relative_speed_mps]))
	var tree: SceneTree = host.get_tree()
	var caps: Array[CapitalShip] = []
	for k: int in turns.size():
		var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, "%s %s" % [type, turns[k][0]], Vector3.ZERO)
		world.spawn(cap, world.to_universe(Vector3(APART_M * k, 0.0, 0.0)), Basis.IDENTITY)
		cap.damageable.invulnerable = true
		cap.hangar.auto = false
		cap.hangar.prepare_pool()
		caps.append(cap)
	await tree.physics_frame
	for k: int in caps.size():
		caps[k].set_course(Vector3.ZERO, Vector3.ZERO, true)
		man(caps[k], turns[k][1])
	await tree.physics_frame
	for k: int in 2:
		caps.map(seat)
		for t: int in 60:
			await tree.physics_frame
	var out: Dictionary = {"out": caps.map(func(cap: CapitalShip) -> int: return cap.hangar.out_count()), "rams": rams, "places": [],
			"before": caps.map(middles)}
	var turned := PackedFloat32Array()
	var rates := PackedFloat32Array()
	turned.resize(caps.size())
	rates.resize(caps.size())
	for t: int in roundi(seconds / DT):
		var text: String = ""
		for k: int in caps.size():
			var axis: Vector3 = TURNS[turns[k][0]]
			var i: int = axis.abs().max_axis_index()
			rates[k] = next_rate(caps[k].spec, i, rates[k], turned[k])
			turned[k] += rates[k] * DT
			caps[k].angular_velocity = caps[k].global_basis * axis * rates[k]
		await tree.physics_frame
		for c: Combatant in pool.all_ships():
			if is_instance_valid(c.ship) and c.ship.visible:
				text += str(c.ship.global_position)
		out["places"].append(text.hash())
	out["turned"] = Array(turned)
	out["lost"] = range(caps.size()).map(func(k: int) -> int: return int(out["out"][k]) - caps[k].hangar.out_count())
	out["formed"] = caps.map(func(cap: CapitalShip) -> int: return cap.hangar.wings.formed_up().x)
	out["after"] = caps.map(middles)
	await SeededBattle.finish(fight)
	return out


## By wing of `cap`, the middle of its fighters off the ship, World; ZERO for a wing not out.
static func middles(cap: CapitalShip) -> PackedVector3Array:
	var out := PackedVector3Array()
	for w: CarrierWing in cap.hangar.wings.list:
		var sum := Vector3.ZERO
		for c: Combatant in w.flying():
			sum += c.ship.global_position - cap.global_position
		out.append(sum / maxf(w.flying().size(), 1.0))
	return out


## The rate a hull with `spec` turns at next about its axis `i`: up to its full rate as fast as it can, and to rest `angle` rad round.
static func next_rate(spec: ShipSpec, i: int, rate: float, turned: float, angle: float = PI) -> float:
	var gain: float = spec.rcs_torque_max[i] / spec.inertia[i]
	if turned < angle - rate * rate / (2.0 * gain):
		return minf(rate + gain * DT, deg_to_rad(spec.rate_max[i]))
	return maxf(rate - gain * DT, 0.0)
