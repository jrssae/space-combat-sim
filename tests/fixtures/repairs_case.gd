class_name RepairsCase
extends TestSteps
## Test fixture: a capital ship off Babylon 5 on the real main scene, hurt, brought alongside, and repaired.

const SPEED_UP: float = 8.0

var main: Main = null
var cap: CapitalShip = null
var repairs: StationRepairs = null


func before_each() -> void:
	get_tree().paused = false


func _start(type: StringName = &"ea_warlock") -> bool:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.player_ship = type
	add_child_autofree(main)
	await _ticks(3)
	_exec("encounters off")
	for c: Combatant in main.ships.alive():
		if c != main.combatant:
			main.ships.release(c)
	repairs = main.services.repairs
	cap = (main.ship as FlownCapital).capital if main.ship is FlownCapital else null
	return main.far_props.station != null


func _fly(seconds: float, done: Callable = Callable(), each: Callable = Callable()) -> void:
	var before: Array = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds and not (done.is_valid() and bool(done.call())):
		await get_tree().physics_frame
		if each.is_valid():
			each.call()
	Engine.physics_ticks_per_second = before[0]
	Engine.time_scale = before[1]
	Engine.max_physics_steps_per_frame = before[2]


# Sections hurt and lost, guns shot off (and an engine section, the only one of some hulls), no round left, and half a wing gone.
func _wreck(engine: bool = false) -> void:
	var names: Array = cap.damage.sections.keys()
	for k: int in names.size():
		var s: CapitalSection = cap.damage.sections[names[k]]
		if s.kind == CapitalSection.HANGAR or k % 3 == 0:
			s.hp = 0.3 * s.max_hp
			s.state = CapitalSection.State.DAMAGED
	for s: CapitalSection in cap.damage.sections.values():
		if engine and s.kind == CapitalSection.ENGINE and not s.lost():
			cap.damage.hit_part(s.name, s.hp + 1.0)
			break
	var mounts: Array = cap.damage.mounts.keys()
	cap.damage.hit_mount(mounts[0], 1e6)
	cap.damage.hit_mount(mounts[-1], 1e6)
	cap.damageable.hull.hp = 0.4 * cap.damageable.hull.max_hp
	cap.damage.hull_hp = cap.damageable.hull.hp
	var guns: CapitalGuns = CapitalGuns.of(cap.get_parent())
	var none: PackedInt32Array = guns.tubes.rounds(cap)
	none.fill(0)
	guns.tubes.put(cap, none)


func _lose_fighters(count: int) -> void:
	var type: StringName = cap.hangar.growth.type
	cap.hangar.stock[type] = int(cap.hangar.stock[type]) - count
	for w: CarrierWing in cap.hangar.wings.list:
		var gone: int = mini(count, w.strength)
		w.strength -= gone
		w.lost += gone
		count -= gone


func _put_alongside(off: Vector3 = Vector3.ZERO) -> void:
	var s: Station = main.far_props.station
	var at := Transform3D(s.global_basis, s.global_transform * (repairs.berth + off))
	(main.ship as FlownCapital).reset_to(at)
	await _ticks(2)


func _working() -> bool:
	return repairs.state == StationRepairs.State.WORKING


func _over() -> bool:
	return not repairs.is_on()


func _ask_and_come() -> void:
	assert_eq(repairs.ask(), &"repairs_come")
	assert_eq(main.ship.targeting.selected_id(), repairs.mark.targetable.get_instance_id(), "the place is the pilot's target")
	await _put_alongside()
	await _fly(3.0, _working)
	assert_true(_working(), "she lies still there: the crews come")


func _enemy() -> Combatant:
	var pool: ShipPool = ShipPool.for_tree(get_tree())
	pool.prepare(&"raider_fighter", 1)
	var where: UniversePos = main.world.to_universe(cap.global_position + Vector3(0.0, 4000.0, 0.0))
	var made: Dictionary = BrainFactory.from_behaviour({"type": "idle"}, where, 3)
	return pool.acquire("Bandit", where, Basis.IDENTITY, cap.linear_velocity, made["brain"] as PilotBrain, &"raider_fighter")


## The nearest any craft of the repair crews came to the ship and to the station so far, less the craft's own size, m, and who it was.
var nearest_ship: Array = [INF, ""]
var nearest_station: Array = [INF, ""]
var most_welding: int = 0
var _watched: int = 0
var places_seen: Dictionary = {}


func _watch_craft() -> void:
	_watched += 1
	if _watched % 6 != 0:
		return
	var to_station: Transform3D = main.far_props.station.global_transform.affine_inverse()
	for c: RepairCraft in repairs.craft_out():
		var size: float = 5.6 if c.is_tender else 2.9
		var text: String = "%s %s %s" % [c.name, RepairCraft.State.find_key(c.state), to_station * c.global_position]
		if is_instance_valid(cap) and c.global_position.distance_to(cap.global_position) < cap.half_extents().length() + 50.0:
			for hull: Damageable in WeldWork.hulls_of(cap):
				var at: Vector3 = hull.body().global_transform.affine_inverse() * c.global_position
				for shape: HitShape in hull.shapes:
					var d: float = shape.nearest_point(at).distance_to(at) - size
					if d < float(nearest_ship[0]):
						nearest_ship = [d, text]
		var local: Vector3 = to_station * c.global_position
		if absf(local.x) < 1700.0 and local.z > -10600.0 and absf(local.y) < 1700.0:
			var skin: float = main.far_props.station.nearest_hull(c.global_position).distance_to(c.global_position) - size
			if skin < float(nearest_station[0]):
				nearest_station = [skin, text]
		if c.is_welding():
			places_seen[c.spot.point] = true
	most_welding = maxi(most_welding, repairs.crew.working() if repairs.crew != null else 0)


func _assert_nothing_touched() -> void:
	assert_gt(float(nearest_ship[0]), 0.0, "no craft touches the ship: %s" % [nearest_ship])
	assert_gt(float(nearest_station[0]), 0.0, "no craft touches the station: %s" % [nearest_station])
	gut.p("nearest to the ship %s, to the station %s; %d welding at once, %d places" % [nearest_ship, nearest_station, most_welding, places_seen.size()])
