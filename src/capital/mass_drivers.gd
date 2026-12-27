class_name MassDrivers
extends Node
## Every ship with a mass driver in the world, and the rocks they threw (`MassDriver`: one ship's; `MassDriverRock`: one on its way). A child
## of `World`. Each tick a driver's loading and chase go on; a chase that has run its time throws the rock at the planet or moon the bow's line
## meets, off by a draw from the session's seed, the ship's name and the shot's number, so two ships never land alike and a replay lands the
## same. A rock crushes the ships in its way (`RamResolver.strike_with`) for its thrower's account, and shows where it struck (`PlanetHits`).
##
## A pilot fires with the trigger (`FlownWeapons.Mode.DRIVER`). A crew fires only by order, a mission's or the console's (`order`): each ship
## then begins up to `STAGGER_S` later, by its name, so that a fleet does not fire as one.
##
## Console: provider `mass_driver`, command `driver` (`MassDriverConsole`).

signal chase_began(ship: CapitalShip)
signal fired(ship: CapitalShip, rock: MassDriverRock)
signal load_began(ship: CapitalShip)
## A rock struck `body` in the direction `way` from its middle.
signal landed(rock: MassDriverRock, body: StringName, way: Vector3)

const NODE_NAME: StringName = &"MassDrivers"
## After the ram resolver (210): what a rock hits is read from the rows the resolver has just used.
const PHYSICS_PRIORITY: int = 212
## How often a driver at rest looks ahead and round for a field, s; during a chase every tick.
const LOOK_S: float = 0.25
const STAGGER_S: float = 20.0
## A thrown rock meets ships over this much of its way, m: beyond it nothing of the world near by is left.
const MEETS_OVER_M: float = 200000.0
## How a driver that is shot off, and the rock that lay in it, part from the ship.
const OFF_MPS: float = 9.0
const OFF_SPIN: float = 0.03

## Set by the scene: the session's seed.
var seed_value: int = 0
var hits := PlanetHits.new()
var landed_count: int = 0
var ships_struck: int = 0
## How far the last rock landed from the point aimed at, m (-1: none yet).
var last_off_m: float = -1.0

var _drivers: Dictionary = {}  # CapitalShip -> MassDriver
var _looks: Dictionary = {}  # CapitalShip -> MassDriverLook
var _links: Dictionary = {}  # CapitalShip -> [[signal, callable]]
var _rocks: Array[MassDriverRock] = []
var _look_in_s: float = 0.0
var _rock_hull: Damageable = null


static func of(world: Node) -> MassDrivers:
	return world.get_node_or_null(NodePath(NODE_NAME)) as MassDrivers if world != null and is_instance_valid(world) else null


static func attach(world: Node) -> MassDrivers:
	var found: MassDrivers = of(world)
	if found == null and world != null:
		found = MassDrivers.new()
		found.name = NODE_NAME
		world.add_child(found)
	return found


## Joins `ship` when it has a mass driver.
static func join_ship(ship: CapitalShip, world: WorldFrame) -> void:
	if world != null and not MassDriver.block_of(ship.hardpoints()).is_empty():
		attach(world)._join(ship)


func _ready() -> void:
	process_physics_priority = PHYSICS_PRIORITY
	MassDriverConsole.new(self).register()


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rock_hull != null:
		_rock_hull.free()


func driver_of(ship: CapitalShip) -> MassDriver:
	return _drivers.get(ship)


func look_of(ship: CapitalShip) -> MassDriverLook:
	return _looks.get(ship)


## The ships with a driver, as they joined.
func ships() -> Array[CapitalShip]:
	var out: Array[CapitalShip] = []
	for ship: Variant in _drivers:
		if is_instance_valid(ship):
			out.append(ship)
	return out


## The rocks under way, oldest first.
func rocks() -> Array[MassDriverRock]:
	return _rocks


## The pilot of `ship` holds the trigger: a shot begins if one can.
func trigger(ship: CapitalShip) -> void:
	var driver: MassDriver = driver_of(ship)
	if driver != null and not driver.is_chasing():
		_look(driver)
		if driver.waits == MassDriver.Wait.NONE:
			_begin(driver)


## The crew of `ship` is to fire one shot at what lies ahead of its bow, at the first chance from up to `STAGGER_S` on; `at_once`: from now.
func order(ship: CapitalShip, at_once: bool = false) -> bool:
	var driver: MassDriver = driver_of(ship)
	if driver == null or driver.is_off:
		return false
	var later: float = 0.0 if at_once else STAGGER_S * MassDriverRules.unit(seed_value, _name_of(ship), driver.shots, "stagger")
	driver.ordered_at = SimClock.now() + later
	return true


func cancel_order(ship: CapitalShip) -> void:
	if driver_of(ship) != null:
		driver_of(ship).ordered_at = INF


## Takes `ship` out (it left play). A rock in the cradle of one that was destroyed drifts on.
func leave(ship: CapitalShip) -> void:
	var driver: MassDriver = _drivers.get(ship)
	if driver == null:
		return
	if ship.damage.is_destroyed and not driver.is_off and ship.is_inside_tree():
		_set_adrift(driver, false)
	for link: Array in _links[ship]:
		(link[0] as Signal).disconnect(link[1])
	var look: MassDriverLook = _looks[ship]
	if is_instance_valid(look):
		look.queue_free()
	_drivers.erase(ship)
	_looks.erase(ship)
	_links.erase(ship)


func _join(ship: CapitalShip) -> void:
	if _drivers.has(ship):
		return
	var driver: MassDriver = MassDriver.make(ship)
	_drivers[ship] = driver
	var look: MassDriverLook = MassDriverLook.make(driver, hash([_name_of(ship), 0]))
	_looks[ship] = look
	ship.add_child(look)
	var links: Array = [[ship.section_changed, _on_section_changed.bind(ship)], [ship.damageable.restored, _on_restored.bind(ship)]]
	for link: Array in links:
		(link[0] as Signal).connect(link[1])
	_links[ship] = links
	_settle_section(driver)


func _physics_process(delta: float) -> void:
	var now: float = SimClock.now()
	_look_in_s -= delta
	var looks: bool = _look_in_s <= 0.0
	if looks:
		_look_in_s = LOOK_S
	for ship: Variant in _drivers.keys():
		if not is_instance_valid(ship):
			_drivers.erase(ship)
			_looks.erase(ship)
			_links.erase(ship)
			continue
		_step(_drivers[ship], now, looks)
	for rock: MassDriverRock in _rocks.duplicate():
		_fly(rock, now, delta)


# One driver's tick.
func _step(driver: MassDriver, now: float, looks: bool) -> void:
	if driver.is_off:
		driver.waits = MassDriver.Wait.SHOT_OFF
		return
	if looks or driver.is_chasing():
		_look(driver)
	if driver.load_on(now):
		_looks[driver.ship].pick_rock(hash([_name_of(driver.ship), driver.shots]))
		load_began.emit(driver.ship)
	if driver.is_chasing():
		if driver.waits != MassDriver.Wait.CHASES:
			driver.break_off(now)
		elif now - driver.chase_at >= MassDriverRules.rule("fires_s"):
			_throw(driver, now)
	elif now >= driver.ordered_at and driver.waits == MassDriver.Wait.NONE:
		_look(driver)
		if driver.waits == MassDriver.Wait.NONE:
			_begin(driver)


func _begin(driver: MassDriver) -> void:
	driver.begin(SimClock.now())
	driver.waits = MassDriver.Wait.CHASES
	chase_began.emit(driver.ship)


# Looks what lies ahead and whether anything keeps the driver from firing.
func _look(driver: MassDriver) -> void:
	var ship: CapitalShip = driver.ship
	var pose: Transform3D = pose_of(ship)
	driver.in_field = MassDriverRules.in_field(pose.origin, StaticRows.field_boxes())
	var seen: Dictionary = ahead_of(pose * driver.cradle, -pose.basis.z.normalized())
	driver.ahead = seen.get("body", &"")
	driver.ahead_name = (get_parent() as WorldFrame).star_system.display_name(driver.ahead) if not seen.is_empty() else ""
	driver.ahead_m = seen.get("away_m", 0.0)
	var own: MassDriver.Wait = driver.own_wait(SimClock.now())
	if own != MassDriver.Wait.NONE and own != MassDriver.Wait.CHASES:
		driver.waits = own
	elif seen.is_empty():
		driver.waits = MassDriver.Wait.NO_PLANET
	elif _lane_taken(ship):
		driver.waits = MassDriver.Wait.DOCKING
	elif _friend_ahead(ship, pose * driver.cradle, -pose.basis.z.normalized()):
		driver.waits = MassDriver.Wait.IN_THE_WAY
	else:
		driver.waits = own


## Where `ship` stands: one far off, in the low-attention tier, where the core has it.
static func pose_of(ship: CapitalShip) -> Transform3D:
	var core: Object = ship.surfaces.core
	var far: Variant = core.far_pose(ship.get_instance_id()) if core != null and is_instance_valid(core) else null
	return far if far != null else ship.global_transform


## The planet or moon the line from `from` along `bow` (World) meets well inside its rim and in reach, the nearest of them: `{body, away_m,
## from, drift, radius_m}`, the place and the frame's motion relative to its middle in 64 bits; empty for none.
func ahead_of(from: Vector3, bow: Vector3) -> Dictionary:
	var world := get_parent() as WorldFrame
	var system: StarSystem = world.star_system if world != null else null
	var best: Dictionary = {}
	for id: StringName in system.body_ids if system != null and system.is_valid() else ([] as Array[StringName]):
		var info: Dictionary = system.info(id)
		var state: PackedFloat64Array = world.body_state(id)
		if info["kind"] == &"star" or state.size() < 6:
			continue
		var radius_m: float = info["radius_m"]
		var off := PackedFloat64Array([from.x - state[0], from.y - state[1], from.z - state[2]])
		if MassDriverRules.inside_deg(off, bow, radius_m) < MassDriverRules.rule("edge_deg"):
			continue
		var away_m: float = MassDriverRules.meets(off, bow, radius_m)
		if away_m < 0.0 or away_m > minf(MassDriverRules.rule("reach_m"), float(best.get("away_m", INF))):
			continue
		best = {"body": id, "away_m": away_m, "from": off, "drift": PackedFloat64Array([-state[3], -state[4], -state[5]]), "radius_m": radius_m}
	return best


# Whether a craft flies in to a berth of the ship or out of one: the rock passes right under its way.
static func _lane_taken(ship: CapitalShip) -> bool:
	if ship.dock == null:
		return false
	for visit: DockVisit in ship.dock.visits():
		if visit.state == DockVisit.State.LANE or visit.state == DockVisit.State.LAUNCHING:
			return true
	return false


# Whether a ship that is no enemy of `ship` is in the rock's way.
func _friend_ahead(ship: CapitalShip, from: Vector3, bow: Vector3) -> bool:
	var sim: SimCore = SimCore.for_tree(get_tree())
	if sim == null or sim.core == null:
		return false
	var own: Dictionary[int, bool] = {}
	for id: int in _own_bodies(ship):
		own[id] = true
	var hulls: Array = sim.core.hull_columns()
	var bodies: PackedInt64Array = hulls[0]
	var nodes: PackedInt64Array = hulls[1]
	var positions: PackedVector3Array = hulls[3]
	var radii: Array = Array(hulls[5])
	for i: int in bodies.size():
		if own.has(bodies[i]) or not MassDriverRules.in_the_way(from, bow, positions[i], float(radii[i])):
			continue
		var hull := instance_from_id(nodes[i]) as Damageable
		if hull != null and not hull.hull.destroyed and not Factions.is_hostile(ship.faction, hull.faction):
			return true
	return false


static func _own_bodies(ship: CapitalShip) -> PackedInt64Array:
	var out := PackedInt64Array([ship.get_instance_id()])
	for rotor: CapitalRotor in ship.rotors:
		out.append(rotor.get_instance_id())
	return out


static func _name_of(ship: CapitalShip) -> String:
	return ship.targetable.display_name if ship.targetable != null else String(ship.name)


# The rock leaves the cradle.
func _throw(driver: MassDriver, now: float) -> void:
	var ship: CapitalShip = driver.ship
	var pose: Transform3D = pose_of(ship)
	var bow: Vector3 = -pose.basis.z.normalized()
	var seen: Dictionary = ahead_of(pose * driver.cradle, bow)
	var rock := MassDriverRock.new()
	var drift: PackedFloat64Array = seen["drift"]
	for k: int in 3:
		drift[k] += ship.linear_velocity[k]
	var way: Vector3 = MassDriverRules.scattered(bow, seed_value, _name_of(ship), driver.shots)
	if not rock.throw(seen["from"], drift, bow, way, float(seen["radius_m"]), now):
		rock.free()
		driver.break_off(now)
		return
	rock.thrower_id = ship.get_instance_id()
	rock.thrower = _name_of(ship)
	rock.faction = ship.faction
	rock.shot = driver.shots
	rock.target = seen["body"]
	rock.radius_m = driver.rock_half[driver.rock_half.min_axis_index()]
	var look: MassDriverLook = _looks[ship]
	rock.dress(look.rock_mesh, look.rock_material, pose.basis * look.rock_lies)
	add_child(rock)
	_rocks.append(rock)
	driver.shoot(now)
	fired.emit(ship, rock)


# One tick of a rock under way: the ships it meets, and the ground.
func _fly(rock: MassDriverRock, now: float, delta: float) -> void:
	var world := get_parent() as WorldFrame
	if rock.has_landed(now):
		hits.strike(rock.target, rock.lands_at, now)
		landed_count += 1
		last_off_m = rock.off_m
		landed.emit(rock, rock.target, rock.lands_at)
		_rocks.erase(rock)
		rock.queue_free()
		return
	var resolver: RamResolver = RamResolver.current()
	if resolver == null or rock.way_done(now) > MEETS_OVER_M:
		return
	var to: Vector3 = rock.local_at(world, now)
	var from: Vector3 = rock.local_at(world, now - delta)
	if not to.is_finite() or from == to:
		return
	var struck: Array[Damageable] = resolver.strike_with(_as_hull(rock, from, to, delta), rock.radius_m, _spared(rock), delta)
	ships_struck += struck.size()


# The bodies a rock passes: its thrower's.
static func _spared(rock: MassDriverRock) -> PackedInt64Array:
	var thrower := instance_from_id(rock.thrower_id) as CapitalShip if is_instance_id_valid(rock.thrower_id) else null
	return _own_bodies(thrower) if thrower != null else PackedInt64Array()


# `rock` as the ram resolver sees a hull: a ball nothing breaks, in its thrower's name.
func _as_hull(rock: MassDriverRock, from: Vector3, to: Vector3, delta: float) -> Dictionary:
	if _rock_hull == null:
		var ball := CapsuleShape3D.new()
		ball.radius = rock.radius_m
		ball.height = 2.0 * rock.radius_m
		_rock_hull = Damageable.new()
		_rock_hull.setup([{"name": "rock", "shape": ball, "transform": Transform3D.IDENTITY}] as Array[Dictionary], StaticRows.SOLID_HULL, rock.faction)
		_rock_hull.hit_by_anyone = true
		_rock_hull.invulnerable = true
		_rock_hull.ram_mass_kg = MassDriverRules.rule("rock_kg")
	_rock_hull.faction = rock.faction
	return {"damageable": _rock_hull, "body": null, "id": rock.thrower_id, "rigid": false, "basis": Basis.IDENTITY, "to_body": Basis.IDENTITY,
			"mass": _rock_hull.ram_mass_kg, "velocity": (to - from) / delta, "start": from, "end": to}


func _process(_delta: float) -> void:
	if _rocks.is_empty():
		return
	var camera: Camera3D = get_viewport().get_camera_3d()
	var eye: Vector3 = FarProp.drawn_pose(camera).origin if camera != null else Vector3.ZERO
	var now: float = SimClock.now() + (Engine.get_physics_interpolation_fraction() - 1.0) * SimClock.tick_s()
	for rock: MassDriverRock in _rocks:
		rock.draw(get_parent() as WorldFrame, eye, now)


func _on_section_changed(section: String, _state: int, ship: CapitalShip) -> void:
	var driver: MassDriver = driver_of(ship)
	if driver != null and section == driver.section:
		_settle_section(driver)


# Whole again: the driver back on, a rock in its cradle.
func _on_restored(ship: CapitalShip) -> void:
	var driver: MassDriver = driver_of(ship)
	if driver != null:
		driver.reset()
		_settle_section.call_deferred(driver)  # its section is restored by the same signal


# Takes the driver off the ship when its section is lost, and puts it back when that stands again.
func _settle_section(driver: MassDriver) -> void:
	if not is_instance_valid(driver.ship):
		return
	var section: CapitalSection = driver.ship.damage.sections.get(driver.section)
	var lost: bool = section != null and section.state >= CapitalSection.State.DISABLED
	if lost == driver.is_off:
		return
	if lost:
		driver.break_off(SimClock.now())
		if not driver.ship.damage.is_destroyed:  # a ship that dies this instant takes it along in its own break-up
			_set_adrift(driver, true)
	driver.is_off = lost
	for rotor: CapitalRotor in driver.ship.rotors:
		if rotor.piece_name == driver.piece:
			rotor.come_off(lost)
	if lost:
		driver.loaded = false
		driver.load_at = MassDriver.NEVER


# What was on the ship drifts off as wreckage: the driver itself when it was shot off (`with_frame`), and the rock on it.
func _set_adrift(driver: MassDriver, with_frame: bool) -> void:
	var ship: CapitalShip = driver.ship
	var world := get_parent() as WorldFrame
	var loose: Array[CapitalChunk] = []
	var pose: Transform3D = pose_of(ship)
	var from_ship: Transform3D = world.global_transform.affine_inverse() * pose
	if with_frame:
		var part: CapitalWreckPart = CapitalWreckPart.of_section(ship, driver.section)
		if part != null:
			loose.append(_chunk(driver.section, part, ship, from_ship))
	var look: MassDriverLook = _looks[ship]
	if driver.rock_way(SimClock.now()) >= 0.0 and look.rock_mesh != null:
		var rock := CapitalWreckPart.new()
		rock.pose = look.rock_pose(SimClock.now()).orthonormalized()
		rock.mass_kg = MassDriverRules.rule("rock_kg")
		var ball := SphereShape3D.new()
		ball.radius = driver.rock_half[driver.rock_half.min_axis_index()]
		rock.shapes = [{"name": "rock", "shape": ball, "transform": Transform3D.IDENTITY}] as Array[Dictionary]
		var picture: Mesh = look.rock_mesh
		var chunk: CapitalChunk = _chunk("rock", rock, ship, from_ship)
		var drawn := MeshInstance3D.new()
		drawn.mesh = picture
		drawn.material_override = look.rock_material
		drawn.transform = Transform3D(rock.pose.basis.inverse() * look.rock_pose(SimClock.now()).basis, Vector3.ZERO)
		chunk.add_child(drawn)
		loose.append(chunk)
	if loose.is_empty():
		return
	CapitalWrecks.attach(world).take_loose(_name_of(ship), loose)
	for chunk: CapitalChunk in loose:
		chunk.add_collision_exception_with(ship)
		for rotor: CapitalRotor in ship.rotors:
			chunk.add_collision_exception_with(rotor)
		var arm: Vector3 = chunk.global_position - pose.origin
		var turn: float = MassDriverRules.unit(seed_value, _name_of(ship), driver.shots, chunk.section)
		var down: Vector3 = -pose.basis.y * OFF_MPS * (1.0 if chunk.section != "rock" else 0.7) + pose.basis.x * lerpf(-1.0, 1.0, turn)
		chunk.release(ship.linear_velocity + ship.angular_velocity.cross(arm) + down, ship.angular_velocity + pose.basis.x * OFF_SPIN * lerpf(0.5, 1.5, turn))


func _chunk(section: String, part: CapitalWreckPart, ship: CapitalShip, from_ship: Transform3D) -> CapitalChunk:
	var chunk: CapitalChunk = CapitalChunk.create(section, part, ship.skin_variant, CollisionLayers.layer_of(&"capital"), CollisionLayers.mask_of(&"capital"))
	chunk.ship_name = _name_of(ship)
	chunk.transform = from_ship * part.pose
	return chunk
