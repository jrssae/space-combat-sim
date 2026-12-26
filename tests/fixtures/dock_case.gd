class_name DockCase
extends GutTest
## The real main scene with one capital in it that holds still, for the tests of what its docking collars and bays let it do: which hulls
## have which is read from the data, craft are put on their places without the flight there, and `touches` asks the physics whether a
## craft and the ship share space, whatever collisions are switched off between them.

const SPEED_UP: float = 4.0

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var _tier_backup: Variant = null


## Every finished capital whose hull has docking collars.
static func collar_hulls() -> Array[StringName]:
	return _hulls(func(raw: Dictionary) -> bool: return ShipDockPorts.of(raw).count() > 0)


## Every finished capital with a bay its craft fly out of.
static func bay_hulls() -> Array[StringName]:
	return _hulls(func(raw: Dictionary) -> bool: return raw.get("bays") is Array and not (raw["bays"] as Array).is_empty())


## Every finished capital whose craft ride on pads outside the hull.
static func pad_hulls() -> Array[StringName]:
	return _with_cradles().filter(func(type: StringName) -> bool: return WarshipRacks.carried(type) == 0)


## Every capital whose cradles are racks for warships.
static func rack_hulls() -> Array[StringName]:
	return _with_cradles().filter(func(type: StringName) -> bool: return WarshipRacks.carried(type) > 0)


static func _with_cradles() -> Array[StringName]:
	return _hulls(func(raw: Dictionary) -> bool: return raw.get("cradles") is Array and not (raw["cradles"] as Array).is_empty())


static func _hulls(has: Callable) -> Array[StringName]:
	var out: Array[StringName] = []
	for type: StringName in ShipCatalog.types_where("role", "capital"):
		var loaded: Hardpoints = Hardpoints.load_file(ShipSpec.ASSET_ROOT.path_join("%s/hardpoints.json" % ShipCatalog.entry_text(type, "asset")))
		if loaded != null and bool(has.call(loaded.raw)):
			out.append(type)
	assert(not out.is_empty(), "no hull found")
	return out


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	_tier_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 30000.0)
	CapitalHangar.stocked_on_spawn = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	main.raider_pool_size = 6
	add_child_autofree(main)
	await wait_physics_frames(2)


func after_each() -> void:
	_normal_speed()
	main.debug_rot = Vector3.ZERO
	main.debug_throttle = 0.0
	CapitalHangar.stocked_on_spawn = true
	Settings.set_value(&"tier_radius_m", _tier_backup)
	ContactScan.invalidate()


func _normal_speed() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup


## Runs the scene for `seconds` of its own time, or until `done`, asked every tick.
func fly(seconds: float, done: Callable = Callable()) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	_normal_speed()


## A capital of `type`, still, 4 km ahead of the player.
func spawn_ship(type: StringName) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, ShipCatalog.data().faction(type), "Host", rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap == null:
		return null
	cap.tier_exempt = true
	var nose: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * 4000.0), nose)
	cap.set_course(Vector3.ZERO, rest)
	await wait_physics_frames(3)
	return cap


## A crew shuttle for place `port` of `cap`, `out_m` out on its lane at rest against the ship and lined up; at 0 it mates at once.
func put(cap: CapitalShip, port: int, out_m: float = 0.0, type: StringName = &"ea_shuttle") -> Combatant:
	var why: Array[String] = []
	var c: Combatant = main.ship_docks.send_craft(cap.dock, type, port, why)
	assert_not_null(c, "%s to place %d: %s" % [type, port, why])
	if c == null:
		return null
	var entry: Dictionary = cap.dock._entry_of(c.ship)
	var at: Transform3D = cap.global_transform * (entry["mate"] as Transform3D)
	at.origin += cap.global_basis * cap.dock.ports.outs[port] * out_m
	c.ship.global_transform = Transform3D(at.basis.orthonormalized(), at.origin)
	c.ship.linear_velocity = cap.linear_velocity
	c.ship.angular_velocity = Vector3.ZERO
	(entry["visit"] as DockVisit).enter(DockVisit.State.LANE)
	if out_m <= 0.0 and not cap.dock.ports.is_berth(port):
		cap.dock._mate(entry)
	return c


## A hit on `cap`, too weak to matter: it is in a fight now.
func hit(cap: CapitalShip) -> void:
	var info := HitInfo.new()
	info.damage = 0.01
	info.point = cap.global_position
	cap.damageable.apply_hit(info)


## Whether `craft` and any body of `cap` share space.
func touches(cap: CapitalShip, craft: Ship) -> bool:
	var space: PhysicsDirectSpaceState3D = craft.get_world_3d().direct_space_state
	for owner_id: int in craft.get_shape_owners():
		for i: int in craft.shape_owner_get_shape_count(owner_id):
			var query := PhysicsShapeQueryParameters3D.new()
			query.shape = craft.shape_owner_get_shape(owner_id, i)
			query.transform = craft.global_transform * craft.shape_owner_get_transform(owner_id)
			query.collision_mask = cap.collision_layer
			query.exclude = [craft.get_rid()]
			for found: Dictionary in space.intersect_shape(query, 8):
				if found["collider"] == cap or cap.is_ancestor_of(found["collider"] as Node):
					return true
	return false


## Hits section `section` of `cap` until it is lost.
static func blow(cap: CapitalShip, section: String) -> void:
	var s: CapitalSection = cap.damage.sections[section]
	for i: int in 12:
		if s.lost():
			return
		cap.damage.hit_part(section, s.max_hp + 1.0)


## How far `cap` has turned from `basis`, degrees.
static func turned_deg(cap: Node3D, basis: Basis) -> float:
	return rad_to_deg((basis.orthonormalized().inverse() * cap.global_basis.orthonormalized()).get_rotation_quaternion().get_angle())
