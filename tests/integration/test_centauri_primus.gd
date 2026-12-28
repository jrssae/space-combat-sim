extends GutTest
## The Centauri Primus (1 670 m) in the real main scene, on its generated assets: it spawns from its catalog entry with the model's
## eight twin turrets and nothing else, flies and brakes on a gravitic drive with its bow held, points its bow at what it fights,
## gives each turret a target of its own (the big ones capitals first, the small ones fighters first) that its own hull does not hide,
## stops bolts with its turrets' housings, takes the Brezebel and the Centauri shuttle into their berths without touching a wall,
## leaves by its own jump point and dies by its plan.

const PRIMUS: StringName = &"centauri_primus"
const CENTAURI: StringName = &"centauri"
const BIG: String = "turret_big"
const SMALL: String = "turret_small"
## What it is to do ahead, back and sideways, m/s2.
const AHEAD_MPS2: float = 7.0
const BACK_MPS2: float = 3.5
const ASIDE_MPS2: float = 2.62
## How far off its lane, and off its heading, a craft may be between the prongs: the build test sweeps both craft in at this much.
const OFF_LANE_M: float = 0.75
const OFF_HEADING_DEG: float = 2.0
const SPEED_UP: float = 4.0
const FAST: float = 8.0

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var _tier_backup: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	_tier_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 30000.0)  # every ship here a real body
	CapitalHangar.stocked_on_spawn = false  # its targets launch nothing
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	main.raider_pool_size = 6
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	_normal_speed()
	CapitalHangar.stocked_on_spawn = true
	Settings.set_value(&"tier_radius_m", _tier_backup)
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()


func _normal_speed() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup


func _fly(seconds: float, done: Callable = Callable(), speed_up: float = SPEED_UP) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * speed_up)
	Engine.time_scale = speed_up
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(speed_up))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	_normal_speed()


# A capital `ahead_m` along the player's nose and `side_m` to its right, its bow along the player's turned by `yaw_deg`. It holds
# still there, or is left to its brain.
func _spawn(type: StringName, faction: StringName, ahead_m: float, side_m: float = 0.0, yaw_deg: float = 0.0, brain: bool = false) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s %s" % [type, faction], rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap == null:
		return null
	var nose: Basis = main.ship.global_basis
	var basis: Basis = nose.rotated(nose.y, deg_to_rad(yaw_deg))
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * ahead_m + nose.x * side_m), basis)
	if not brain:
		cap.set_course(-basis.z, rest)
	return cap


# A silent hostile capital that cannot die, to be shot at.
func _target(type: StringName, ahead_m: float, side_m: float = 0.0, yaw_deg: float = 0.0) -> CapitalShip:
	var cap: CapitalShip = _spawn(type, Factions.RAIDERS, ahead_m, side_m, yaw_deg)
	if cap != null:
		cap.damageable.invulnerable = true
		_guns().hold(cap, true)
		_guns().hold_interceptors(cap, true)
		CapitalBeams.of(main.world).hold(cap, true)
	return cap


# A raider fighter that sits still and cannot die, at `at` in `cap`'s frame.
func _raider(cap: CapitalShip, at: Vector3) -> Combatant:
	var before: Array[Combatant] = main.ships.alive(ShipPool.DEFAULT_TYPE).duplicate()
	assert_true(DebugConsole.registry.execute("spawn raider idle 900")[0].ok)
	for c: Combatant in main.ships.alive(ShipPool.DEFAULT_TYPE):
		if not before.has(c):
			c.damageable.hull.max_hp = 1.0e6
			c.damageable.hull.hp = 1.0e6
			c.ship.global_transform = Transform3D(main.ship.global_basis, cap.global_transform * at)
			c.ship.linear_velocity = main.world.rest_velocity()
			c.ship.angular_velocity = Vector3.ZERO
			SimCore.touch_moved(c.ship)
			return c
	return null


func _guns() -> CapitalGuns:
	return CapitalGuns.of(main.world)


# The rows' state of each of `cap`'s guns, by its mount's name.
func _states(cap: CapitalShip) -> Dictionary[String, Dictionary]:
	var out: Dictionary[String, Dictionary] = {}
	for k: int in _guns().mounts_of(cap):
		var s: Dictionary = _guns().state(k)
		out[str((s["mount"] as Dictionary)["name"])] = s
	return out


# How many big turrets of `cap` hold each of `targets`.
func _shares(cap: CapitalShip, targets: Array[CapitalShip]) -> Array[int]:
	var held: Dictionary[int, int] = _held(cap, BIG)
	var out: Array[int] = []
	for t: CapitalShip in targets:
		out.append(held.get(t.get_instance_id(), 0))
	return out


# What the guns whose names start with `prefix` hold: a target's id to how many of them hold it.
func _held(cap: CapitalShip, prefix: String) -> Dictionary[int, int]:
	var out: Dictionary[int, int] = {}
	var states: Dictionary[String, Dictionary] = _states(cap)
	for mount: String in states:
		if mount.begins_with(prefix):
			var id: int = int(states[mount]["target"])
			out[id] = out.get(id, 0) + 1
	return out


func test_it_spawns_from_its_catalog_entry_with_the_models_eight_turrets_and_nothing_else() -> void:
	var cap: CapitalShip = _spawn(PRIMUS, CENTAURI, 5000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_eq(cap.faction, CENTAURI)
	assert_eq(cap.capital_class, &"destroyer")
	assert_eq(cap.spec.hull_max, float(CapitalData.hull_entry(String(PRIMUS))["hull"]), "the loadout's hull points")
	assert_eq(cap.damageable.hull.max_hp, cap.spec.hull_max)
	assert_eq(CapitalPropulsion.main_count(cap.layout), 4)
	assert_eq(cap.damage.sections.size(), 10, "its ten sections take damage")
	assert_eq([cap.linear_damp_mode, cap.linear_damp, cap.angular_damp], [RigidBody3D.DAMP_MODE_REPLACE, 0.0, 0.0], "no damping")
	var count: Dictionary = {}
	for m: Dictionary in CapitalGunMounts.of_hardpoints(cap.hardpoints(), PRIMUS):
		count[m["weapon"]] = int(count.get(m["weapon"], 0)) + 1
		assert_true(bool(m["spread"]), "%s finds a target of its own" % m["name"])
	assert_eq(count, {"centauri_ion_cannon": 4, "centauri_light_particle": 4}, "the model's eight twin turrets")
	assert_true(BeamMounts.of_hardpoints(cap.hardpoints(), PRIMUS).is_empty(), "no beams")
	assert_true(CapitalGunMounts.interceptors_of(cap.hardpoints(), PRIMUS).is_empty(), "no interceptors")
	assert_true(MineLayers.of_hardpoints(cap.hardpoints(), PRIMUS).is_empty(), "no mines")
	assert_eq(cap.hangar.stock_from_loadout(), 0, "its bay is for visitors: no craft of its own")
	assert_eq(cap.gun_pairs.size(), 16, "each turret a body that tilts, and its housing one that only turns")
	for pair: CapitalGunPair in cap.gun_pairs:
		assert_true(pair.held(pair.aimed).is_equal_approx(Transform3D(Basis.IDENTITY, pair.pivot)), "%s rests with the ship's axes" % pair.piece_name)
		assert_eq(cap.surfaces.volume_sections[pair.piece_name].size(), pair.shape_count, "%s: a hit volume for each shape" % pair.piece_name)
		assert_eq(pair.visual_pivot.find_children("*", "MeshInstance3D", true, false).is_empty(), pair.turns_only, "%s: the pair draws both" % pair.piece_name)


func test_it_pushes_ahead_back_and_aside_with_its_bow_held() -> void:
	var cap: CapitalShip = _spawn(PRIMUS, CENTAURI, 5000.0)
	if cap == null:
		return
	var rest: Vector3 = main.world.rest_velocity()
	var bow: Vector3 = -cap.global_basis.z
	var aside: Vector3 = cap.global_basis.x
	var least_bow: Array[float] = [1.0]
	for leg: Array in [[bow, AHEAD_MPS2], [-bow, BACK_MPS2], [aside, ASIDE_MPS2]]:
		var way: Vector3 = leg[0]
		cap.linear_velocity = rest
		cap.set_course(bow, rest + way * 400.0)
		var at: Array[Vector2] = []
		var t0: float = SimClock.now()
		await _fly(25.0, func() -> bool:
			at.append(Vector2(SimClock.now() - t0, (cap.linear_velocity - rest).dot(way)))
			least_bow[0] = minf(least_bow[0], (-cap.global_basis.z).dot(bow))
			return false)
		var a: Vector2 = at.filter(func(s: Vector2) -> bool: return s.x <= 5.0).back()  # the drive spun up
		var push: float = (at.back().y - a.y) / (at.back().x - a.x)
		assert_almost_eq(push, float(leg[1]), 0.05 * float(leg[1]), "%.2f m/s2 along %s" % [push, way.round()])
	assert_true(CapitalFlight.of(main.world).flown.has(cap), "the native step flew it")
	assert_gt(least_bow[0], 0.999, "it never turned about: a gravitic drive")


func test_each_turret_takes_a_target_of_its_own_capitals_for_the_big_fighters_for_the_small() -> void:
	var cap: CapitalShip = _spawn(PRIMUS, CENTAURI, 1000.0)
	var near: CapitalShip = _target(&"ea_hyperion", 3600.0, -900.0, 90.0)
	var far: CapitalShip = _target(&"ea_hyperion", 4000.0, 900.0, 90.0)
	if cap == null or near == null or far == null:
		return
	# Four fighters off the bow at the ship's own height, where every turret bears.
	var raiders: Array[int] = []
	for i: int in 4:
		raiders.append(_raider(cap, Vector3(-450.0 + 300.0 * i, 0.0, -1900.0)).ship.get_instance_id())
	var own_hits: Array[String] = []
	cap.section_hit.connect(func(section: String, _info: HitInfo) -> void: own_hits.append(section))
	var bolts: Dictionary[String, int] = {}
	var id: int = cap.get_instance_id()
	_guns().shot_fired.connect(func(_at: Vector3, weapon: String, ship_id: int) -> void:
		if ship_id == id:
			bolts[weapon] = bolts.get(weapon, 0) + 1)
	await _fly(14.0)
	var big: Dictionary[int, int] = _held(cap, BIG)
	assert_eq([big.get(near.get_instance_id(), 0), big.get(far.get_instance_id(), 0)], [2, 2], "two big turrets on each capital: %s" % big)
	var small: Dictionary[int, int] = _held(cap, SMALL)
	for raider: int in raiders:
		assert_eq(small.get(raider, 0), 1, "a small turret on each fighter: %s" % small)
	var states: Dictionary[String, Dictionary] = _states(cap)
	for mount: String in states:
		assert_gt(int(states[mount]["shots"]), 0, "%s fires" % mount)
	assert_eq(own_hits, [] as Array[String], "nothing it fires hits itself")
	for weapon: String in ["centauri_ion_cannon", "centauri_light_particle"]:
		var color: Color = WeaponSpec.of_weapon(StringName(weapon)).bolt_color
		assert_true(color.r > 2.0 * color.g and color.g > 2.0 * color.b, "%s's bolts are orange-red" % weapon)
	gut.p("bolts: %s" % bolts)
	# Every capital gone: the big turrets take a fighter each too.
	for gone: CapitalShip in [near, far]:
		gone.queue_free()
	await _fly(4.0)
	big = _held(cap, BIG)
	assert_false(big.has(0), "none of the big turrets idles while a fighter is in reach: %s" % big)


func test_ordered_onto_a_capital_all_its_big_turrets_take_it_and_spread_again_once_the_order_ends() -> void:
	var cap: CapitalShip = _spawn(PRIMUS, CENTAURI, 1000.0, 0.0, 0.0, true)
	var near: CapitalShip = _target(&"ea_hyperion", 3600.0, -900.0, 90.0)
	var far: CapitalShip = _target(&"ea_hyperion", 4000.0, 900.0, 90.0)
	if cap == null or near == null or far == null:
		return
	var raider: int = _raider(cap, Vector3(0.0, 0.0, -1900.0)).ship.get_instance_id()
	var core: Object = SimCore.for_tree(get_tree()).core
	var id: int = cap.get_instance_id()
	await _fly(6.0)
	assert_eq(_shares(cap, [near, far]), [2, 2], "no order: two big turrets on each")
	for ordered: CapitalShip in [far, near]:
		core.capital_set_orders(id, ordered.get_instance_id(), 0, true, false)  # as `CapitalOrders` hands an attack order on
		await _fly(4.0)
		assert_eq(_held(cap, BIG), {ordered.get_instance_id(): 4} as Dictionary[int, int], "all four on the one it is ordered onto")
		assert_true(_held(cap, SMALL).has(raider), "its small turrets keep to the fighter")
	core.capital_set_orders(id, 0, 0, false, false)
	await _fly(4.0)
	assert_eq(_shares(cap, [near, far]), [2, 2], "the order over: they spread again")


func test_a_pilots_on_my_target_gathers_its_big_turrets_too() -> void:
	var cap: CapitalShip = _spawn(PRIMUS, CENTAURI, 1000.0, 0.0, 0.0, true)
	var near: CapitalShip = _target(&"ea_hyperion", 3600.0, -900.0, 90.0)
	var far: CapitalShip = _target(&"ea_hyperion", 4000.0, 900.0, 90.0)
	if cap == null or near == null or far == null:
		return
	var orders := TurretOrders.new()
	assert_eq(TurretOrders.weapons_of(cap), 8, "every turret takes the pilot's orders")
	await _fly(6.0)
	assert_eq(_shares(cap, [near, far]), [2, 2], "at will: two big turrets on each")
	orders.give(cap, TurretOrders.Order.MY_TARGET, {"body": far.get_instance_id(), "part": 0})
	await _fly(4.0)
	assert_eq(_held(cap, BIG), {far.get_instance_id(): 4} as Dictionary[int, int], "on my target: all four on it")
	orders.forget(cap)
	await _fly(4.0)
	assert_eq(_shares(cap, [near, far]), [2, 2], "at will again: they spread")


func test_a_turret_whose_own_hull_hides_the_enemy_holds_its_fire() -> void:
	var cap: CapitalShip = _spawn(PRIMUS, CENTAURI, 3000.0)
	if cap == null:
		return
	# High over the ship: the hull stands between it and every turret below.
	var above: Combatant = _raider(cap, Vector3(0.0, 700.0, -1700.0))
	await _fly(8.0)
	var states: Dictionary[String, Dictionary] = _states(cap)
	for mount: String in states:
		if mount.contains("_top_"):
			assert_eq(int(states[mount]["target"]), above.ship.get_instance_id(), "%s holds it" % mount)
			assert_gt(int(states[mount]["shots"]), 0, "%s fires" % mount)
		else:
			assert_eq([int(states[mount]["target"]), int(states[mount]["shots"])], [0, 0], "%s cannot see it" % mount)


func test_a_turrets_housing_stops_a_bolt_and_turns_with_it() -> void:
	var cap: CapitalShip = _spawn(PRIMUS, CENTAURI, 3000.0)
	if cap == null:
		return
	cap.damageable.invulnerable = true
	await wait_physics_frames(3)
	var housing: CapitalGunPair = null
	for pair: CapitalGunPair in cap.gun_pairs:
		if pair.turns_only and pair.mount == "turret_big_top_r":
			housing = pair
	assert_not_null(housing)
	if housing == null:
		return
	var hits: Array[String] = []
	cap.section_hit.connect(func(_section: String, info: HitInfo) -> void: hits.append(str(info.get_meta(CapitalShip.PIECE_META, "hull"))))
	# Down on the middle of its shapes, from right above.
	var box := AABB()
	for node: Node in housing.get_children():
		if node is CollisionShape3D:
			var shape: CollisionShape3D = node
			var part: AABB = shape.transform * shape.shape.get_debug_mesh().get_aabb()
			box = part if box.size == Vector3.ZERO else box.merge(part)
	var over: Vector3 = housing.global_transform * Vector3(box.get_center().x, box.end.y + 200.0, box.end.z - 1.0)
	SimCore.current().add_bolt(over, cap.linear_velocity - cap.global_basis.y * 1500.0, Factions.RAIDERS, 0, WeaponSpec.of_weapon(&"ea_pulse_medium"), SimClock.now())
	await _fly(0.6, func() -> bool: return not hits.is_empty())
	assert_eq(hits, [housing.piece_name] as Array[String], "the housing stops it")
	var turned: Transform3D = housing.held(Vector2(housing.rest + PI / 2.0, 0.3))
	assert_eq(turned.origin, housing.pivot, "it turns about its pivot")
	assert_almost_eq(turned.basis.y, Vector3.UP, Vector3.ONE * 1e-5, "and never tilts")


func test_left_to_its_brain_it_brings_its_bow_onto_a_capital_abeam_and_keeps_it_there() -> void:
	var cap: CapitalShip = _spawn(PRIMUS, CENTAURI, 3000.0, 0.0, 0.0, true)
	var target: CapitalShip = _target(&"ea_hyperion", 3000.0, 3500.0)
	if cap == null or target == null:
		return
	var off_bow: Callable = func() -> float:
		return rad_to_deg((-cap.global_basis.z).angle_to(target.global_position - cap.global_position))
	assert_almost_eq(float(off_bow.call()), 90.0, 2.0, "the target starts abeam")
	await _fly(60.0, func() -> bool: return float(off_bow.call()) < 1.0, FAST)
	assert_lt(float(off_bow.call()), 1.0, "its bow came round onto it, though its flank turrets bore on it already")
	var widest: Array[float] = [0.0]
	await _fly(30.0, func() -> bool:
		widest[0] = maxf(widest[0], float(off_bow.call()))
		return false, FAST)
	assert_lt(widest[0], 5.0, "and stays on it")


func test_the_brezebel_and_the_shuttle_fly_in_between_the_prongs_to_their_berths_and_out_again() -> void:
	var cap: CapitalShip = _spawn(PRIMUS, CENTAURI, 5000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	var dock: ShipDock = cap.dock
	assert_not_null(dock, "it has a dock")
	if dock == null:
		return
	assert_eq([dock.ports.collar_count(), dock.free_berths()], [0, 2], "two berths, no collars")
	assert_string_contains(dock.refusal_for("ea_shuttle", true, 0), "takes centauri_brezebel", "a berth is for its own craft")
	var contacts: Array[String] = []
	var off: Dictionary[StringName, Vector2] = {}
	var seen: Dictionary[StringName, int] = {}
	var crafts: Dictionary[StringName, Combatant] = {}
	for type: StringName in [&"centauri_brezebel", &"centauri_shuttle"]:
		var why: Array[String] = []
		var craft: Combatant = main.ship_docks.send_craft(dock, type, -1, why)
		assert_not_null(craft, "the %s is sent in: %s" % [type, why])
		if craft == null:
			return
		crafts[type] = craft
		off[type] = Vector2.ZERO
		craft.damageable.hit_taken.connect(func(_info: HitInfo) -> void: contacts.append(String(type)))
	var berth_side: Array[float] = [dock.ports.positions[0].x, dock.ports.positions[1].x]
	assert_true(berth_side[0] < 0.0 and berth_side[1] > 0.0, "the Brezebel to port, the shuttle to starboard")
	# How far each strays off its lane, and off its heading, wherever it is abreast of the prongs.
	var tips_z: float = (MeshAssets.read_manifest(String(PRIMUS))["aabb_min"] as Array)[2]
	var watch: Callable = func() -> void:
		var to_ship: Transform3D = cap.global_transform.affine_inverse()
		for type: StringName in crafts:
			var ship: Ship = crafts[type].ship
			var visit: DockVisit = dock.visit_of(ship)
			if visit == null:
				continue
			var box: AABB = ship.hull_mesh().get_aabb()
			var stands: Transform3D = to_ship * ship.global_transform
			var middle: Vector3 = stands * box.get_center()
			if middle.z < tips_z - 0.5 * box.size.z:
				continue
			var place: Vector3 = dock.ports.positions[dock.port_of(ship)]
			seen[type] = seen.get(type, 0) + 1
			off[type] = Vector2(maxf(off[type].x, Vector2(middle.x - place.x, middle.y - place.y).length()),
					maxf(off[type].y, rad_to_deg(Quaternion(stands.basis.orthonormalized()).get_angle())))
	await _fly(280.0, func() -> bool:
		watch.call()
		return dock.docked_count() == 2)
	assert_eq(dock.docked_count(), 2, "both lie in the bay: %s" % [dock.describe_visits()])
	for type: StringName in crafts:
		var ship: Ship = crafts[type].ship
		if dock.port_of(ship) < 0:
			continue
		var middle: Vector3 = cap.global_transform.affine_inverse() * (ship.global_transform * ship.hull_mesh().get_aabb().get_center())
		assert_almost_eq(middle, dock.ports.positions[dock.port_of(ship)], Vector3.ONE * 0.05, "the %s's middle on its place" % type)
		assert_gt((-ship.global_basis.z).dot(-cap.global_basis.z), 0.999, "nose out")
		assert_eq(main.ship_docks.undock_ship(crafts[type].display_name), "")
	await _fly(200.0, func() -> bool:
		watch.call()
		return dock.undockings == 2)
	assert_eq([dock.dockings, dock.undockings, dock.given_up], [2, 2, 0], "in and out again")
	for type: StringName in crafts:
		assert_gt(seen.get(type, 0), 1000, "the %s was watched all the way in and out" % type)
		assert_lt(off[type].x, OFF_LANE_M, "the %s kept to its lane between the prongs (%.2f m off)" % [type, off[type].x])
		assert_lt(off[type].y, OFF_HEADING_DEG, "and to its heading (%.2f deg off)" % off[type].y)
		assert_eq(crafts[type].damageable.hull.fraction(), 1.0, "without a scratch")
		var at: Vector3 = cap.global_transform.affine_inverse() * crafts[type].ship.global_position
		assert_lt(at.z, tips_z, "let go ahead of the prongs' tips")
	assert_eq(contacts, [] as Array[String], "nothing touched")
	gut.p("off the lane, off the heading: %s" % off)


func test_its_bay_takes_every_side_not_hostile_to_it() -> void:
	var cap: CapitalShip = _spawn(PRIMUS, CENTAURI, 5000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	var dock: ShipDock = cap.dock
	main.ships.prepare(&"centauri_shuttle", 1)
	var at: UniversePos = main.world.to_universe(cap.global_transform * Vector3(0.0, 400.0, -1500.0))
	var brain: PilotBrain = BrainFactory.from_behaviour({"type": "idle", "hold": true}, at, 3)["brain"]
	var visitor: Combatant = main.ships.acquire("VISITOR", at, Basis.IDENTITY, main.world.rest_velocity(), brain, &"centauri_shuttle")
	assert_not_null(visitor, "a shuttle from the pool")
	if visitor == null:
		return
	for faction: StringName in [CENTAURI, Factions.NEUTRAL, Factions.EARTH_ALLIANCE, Factions.RAIDERS]:
		var hostile: bool = Factions.is_hostile(faction, CENTAURI)
		assert_eq(hostile, faction == Factions.RAIDERS, "of these the raiders alone are hostile to it")
		HangarCraft.give_faction(visitor, faction)
		HangarCraft.give_faction(main.combatant, faction)
		await _fly(1.5)
		assert_eq(dock.refusal(visitor.ship), "%s takes no hostile craft" % cap.targetable.display_name if hostile else "", "a craft of %s" % faction)
		assert_eq(dock.bay_nav.visible, not hostile, "a player of %s is shown the bay, or not" % faction)
	assert_ne(dock.start(visitor.ship), "", "the raiders' shuttle is not let in")
	HangarCraft.give_faction(visitor, Factions.NEUTRAL)
	assert_eq(dock.start(visitor.ship), "", "a neutral one is on its way")
	assert_eq(dock.visits().size(), 1)


func test_it_opens_its_own_point_fifteen_hundred_meters_ahead_and_leaves_by_it() -> void:
	var cap: CapitalShip = _spawn(PRIMUS, CENTAURI, 5000.0, 0.0, 0.0, true)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_true(cap.can_open_jump_point())
	assert_almost_eq(cap.jump_drive.recharge_s, CapitalData.jump_recharge_s(&"destroyer"), 1e-6)
	assert_almost_eq(cap.jump_drive.recharge_s, 90.0, 1e-6)
	var bow: float = float((MeshAssets.read_manifest(String(PRIMUS))["aabb_min"] as Array)[2])
	assert_almost_eq(bow - (cap.jump_anchor["position"] as Vector3).z, 1500.0, 1.0, "its point stands 1 500 m ahead of the bow")
	cap.damageable.hull.hp = 0.25 * cap.damageable.hull.max_hp
	SimCore.for_tree(get_tree()).core.note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	var gone: Array[bool] = [false]
	brains.withdrew.connect(func(ship: CapitalShip, _via: StringName) -> void: gone[0] = gone[0] or ship == cap)
	await _fly(90.0, func() -> bool: return not brains.withdrawing_via(cap).is_empty())
	assert_eq(brains.withdrawing_via(cap), CapitalWithdraw.VIA_OWN_POINT, "it opened its own point")
	for node: Node in main.find_children("*", "JumpVortex", true, false):
		var point := node as JumpVortex
		if point.opener == cap:
			assert_almost_eq(point.fit.mouth_radius_m, 2.0 * cap.widest_m(), 0.1, "four times as wide as its wings")
	await _fly(600.0, func() -> bool: return gone[0], FAST)
	assert_true(gone[0], "it went through and left play")


# Console hits on `section` until it is lost: a hit next to one of its mounts takes the mount first.
func _blow(cap: CapitalShip, section: String) -> void:
	assert_true(DebugConsole.registry.execute("capital focus %s" % cap.name)[0].ok)
	var s: CapitalSection = cap.damage.sections[section]
	for i: int in 12:
		if s.lost() or cap.damageable.hull.destroyed:
			return
		assert_true(DebugConsole.registry.execute("capital damage %s %.0f" % [section, s.hp + 1.0])[0].ok)
	assert_true(s.lost(), "%s is lost" % section)


func test_it_dies_by_its_plan_its_reactor_lost_and_its_chunks_carry_the_turrets() -> void:
	var cap: CapitalShip = _spawn(PRIMUS, CENTAURI, 5000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	var destroyed: Array[CapitalBody] = []
	main.director.capital_destroyed.connect(func(c: CapitalBody, _info: HitInfo) -> void: destroyed.append(c))
	for section: String in cap.damage.sections:
		assert_not_null(cap.chunk_mesh(section), "a break-up chunk for %s" % section)
	var core: CapitalSection = cap.damage.sections["core"]
	assert_gt(core.max_hp, cap.damage.hull_max, "with all the main guns its core holds more than the whole ship")
	core.hp = 0.1 * cap.damage.hull_max  # so nearly shot through already
	_blow(cap, "core")
	await wait_physics_frames(2)
	assert_false(cap.damageable.hull.destroyed, "it lives on without its core")
	for end: String in ["top_r", "top_l", "low_r", "low_l"]:
		assert_false(cap.mount_works("turret_big_%s" % end), "the core took its big turrets")
		assert_true(cap.mount_works("turret_small_%s" % end))
	_blow(cap, "reactor")
	await wait_physics_frames(3)
	assert_true(cap.damageable.hull.destroyed, "its reactor lost, it blows up")
	assert_eq(destroyed, [cap] as Array[CapitalBody], "the destruction director took its death")
	assert_false(cap.visible, "it left play")
	assert_false(CapitalFlight.of(main.world).flown.has(cap), "out of the flight step")
	var pictures: Dictionary[String, int] = {}
	for chunk: CapitalChunk in main.world.find_children("*", "CapitalChunk", true, false):
		pictures[chunk.section] = pictures.get(chunk.section, 0) + chunk.find_children("*", "MeshInstance3D", true, false).size()
	assert_eq(pictures.get("bay", 0), 1 + 4 * 2, "the block of the bridge that stays with the bay carries the four small turrets, each what turns and what tilts: %s" % [pictures])
	assert_eq(pictures.get("bridge", 0), 4, "and its horns break off in four pieces, with no gun")
