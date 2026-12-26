class_name TierParking
extends RefCounted
## The bodies the `TierDirector` has parked in the low-attention tier (architecture §17.14), and the handovers that park and
## restore them: a demoted body's row is added to the core and the body hidden; a promoted one comes back where its row flies
## (or, with no row left, where it was parked, in the frame of now). Owned by the director; the core, the world and the pool
## come in per call, and the director counts the handovers.

const TIER_META: StringName = &"_scs_tier_row"

var _tiered_ships: Dictionary[int, Combatant] = {}
var _tiered_capitals: Dictionary[int, CapitalBody] = {}
## The world's origin when each body was parked, so a body restored with no row left lands in the frame of now.
var _park_origins: Dictionary[int, UniversePos] = {}
## The world's `boost_sum` when each body was parked: the velocity rebases it sat out are settled when it comes back.
var _park_boosts: Dictionary[int, PackedFloat64Array] = {}
var _types: Dictionary[ShipSpec, int] = {}
var _types_core: Object = null
# The `SimCore.removals` count at the last prune.
var _pruned_removals: int = -1


## Fighters parked now.
func fighters() -> int:
	return _tiered_ships.size()


## Capitals parked now.
func capitals() -> int:
	return _tiered_capitals.size()


## Whether capital body `body_id` is parked.
func has_capital(body_id: int) -> bool:
	return _tiered_capitals.has(body_id)


## Registers `spec` with `layout` as a tier type on `core` once and returns its index (-1 when it cannot fly).
func type_of(core: Object, spec: ShipSpec, layout: ThrusterLayout) -> int:
	if core != _types_core:
		_types.clear()
		_types_core = core
	if _types.has(spec):
		return _types[spec]
	if spec == null or layout == null or not layout.valid:
		return -1
	var a: Array = FlightBatch.type_arrays(spec, layout)
	var index: int = int(core.tier_register_type(a[0], a[1], a[2], a[3], a[4], a[5], layout.center_of_mass))
	if index >= 0:
		_types[spec] = index
	return index


## A ship's held command as the tier takes it: its row command when it flies one, else the command and trigger it holds.
static func held_command(sim: SimCore, c: Combatant) -> PackedFloat64Array:
	var row: PackedFloat64Array = sim.core.row_command(c.ship.get_instance_id())
	if row.size() >= 12:
		return row.slice(1)
	var cmd: FlightCommand = c.ship.flight_command()
	return PackedFloat64Array([cmd.main_left, cmd.main_right, cmd.retro_left, cmd.retro_right, cmd.strafe.x, cmd.strafe.y,
			cmd.rot.x, cmd.rot.y, cmd.rot.z, 1.0 if cmd.brake else 0.0, 1.0 if c.ship.get_combat_command().fire else 0.0])


## Parks pooled ship `c` as a tier row. False when it cannot go now (hidden, exempt, its pilot not hosted, the core refused).
func demote_ship(sim: SimCore, c: Combatant, world: WorldFrame, ships: ShipPool) -> bool:
	var ship: Ship = c.ship
	if not is_instance_valid(ship) or not ship.is_inside_tree() or not ship.can_process() or not ship.visible:
		return false
	if ship.tier_exempt or _waits_for_host(c):
		return false
	var type_ix: int = type_of(sim.core, ship.flown_spec(), ship.get_layout())
	if type_ix < 0:
		return false
	var body_id: int = ship.get_instance_id()
	var command: PackedFloat64Array = held_command(sim, c)
	var handle: int = int(sim.core.tier_add(SimCore.KIND_SHIP, body_id, c.damageable.get_instance_id(), type_ix,
			ship.global_position, ship.linear_velocity, ship.global_basis, ship.angular_velocity))
	if handle == 0:
		return false
	sim.core.tier_set_attrs(body_id, c.targetable.get_instance_id(), c.faction, c.display_name, c.damageable.bounding_radius,
			c.targetable.broadcast_range_m, c.damageable.hull.fraction())
	sim.core.tier_set_target_scale(body_id, ship.spec.tier_target_scale)
	sim.core.tier_set_control(body_id, Vector3.ZERO, command, ship.assist_state(), ship.assist_on)
	if ship.hulk:
		sim.core.tier_set_hulk(body_id, true)
	var hulls: FarHulls = FarHulls.attach(world)
	if hulls != null:
		_draw_ship(sim.core, ship, hulls)
	FarDots.attach(world)
	ships.park_in_tier(c)
	if c.driver != null:
		c.driver.set_tiered(true)
	_tiered_ships[body_id] = c
	_park_origins[body_id] = _origin(world)
	_park_boosts[body_id] = _boost_mark(world)
	return true


# Has `ship`'s row drawn as its hull looks now.
static func _draw_ship(core: Object, ship: Ship, hulls: FarHulls) -> void:
	core.tier_set_proxy(ship.get_instance_id(), hulls.class_of_ship(ship), FarDots.asset_paint(ship.spec.asset_id if ship.spec != null else ""))


## Has `body`'s row, if it has one, drawn again as its lights are now.
func relight(core: Object, body: Node3D, hulls: FarHulls) -> void:
	if hulls == null:
		return
	if _tiered_ships.has(body.get_instance_id()):
		_draw_ship(core, body as Ship, hulls)
	elif _tiered_capitals.has(body.get_instance_id()):
		hulls.take_capital(core, body as CapitalBody, (body as CapitalBody).is_hulk())


## Has `ship`'s row, if it has one, fly with the mass the ship has now.
func load_changed(core: Object, ship: Ship) -> void:
	if _tiered_ships.has(ship.get_instance_id()):
		core.tier_set_type(ship.get_instance_id(), type_of(core, ship.flown_spec(), ship.get_layout()))


## Parks capital `cap` as a tier row. False when it cannot go now (hidden, exempt, the core refused).
func demote_capital(sim: SimCore, cap: CapitalBody, world: WorldFrame) -> bool:
	if not is_instance_valid(cap) or not cap.is_inside_tree() or not cap.can_process() or not cap.visible \
			or cap.tier_exempt or cap.tier_held:
		return false
	var body_id: int = cap.get_instance_id()
	var handle: int = int(sim.core.tier_add(SimCore.KIND_CAPITAL, body_id, cap.damageable.get_instance_id(), 0,
			cap.global_position, cap.linear_velocity, cap.global_basis, cap.angular_velocity))
	if handle == 0:
		return false
	sim.core.tier_set_attrs(body_id, cap.targetable.get_instance_id(), cap.faction, cap.targetable.display_name,
			cap.damageable.bounding_radius, cap.targetable.broadcast_range_m, cap.damageable.hull.fraction())
	sim.core.tier_set_control(body_id, cap.cruise_velocity, PackedFloat64Array(), 0.0, false)
	var ship := cap as CapitalShip
	if ship != null and not ship.is_hulk():
		sim.core.capital_tier_helm(body_id, ship.tier_type(sim.core))  # its helm and brain steer it live out there
	sim.core.tier_set_box(body_id, cap.half_extents())  # cleared of rocks by its hull, not its bounding sphere
	if cap.is_hulk():
		sim.core.tier_set_hulk(body_id, true)
		cap.settle_as_hulk()
	var hulls: FarHulls = FarHulls.attach(world)
	if hulls != null:
		hulls.take_capital(sim.core, cap, cap.is_hulk())
	FarDots.attach(world)
	cap.park_for_tier()
	_tiered_capitals[body_id] = cap
	_park_origins[body_id] = _origin(world)
	_park_boosts[body_id] = _boost_mark(world)
	return true


## The body back from its row: where the row says (or, with no row left, where the body was parked, in today's frame).
func restore(body_id: int, state: Dictionary, world: WorldFrame, ships: ShipPool) -> void:
	var parked_origin: UniversePos = _park_origins.get(body_id)
	_park_origins.erase(body_id)
	var missed: Vector3 = _boosts_missed(body_id, world)
	var c: Combatant = _tiered_ships.get(body_id)
	if c != null:
		_tiered_ships.erase(body_id)
		if c.driver != null:
			c.driver.set_tiered(false)
		if is_instance_valid(c.ship):
			if state.is_empty():
				_reframe(c.ship, parked_origin, world)
				c.ship.linear_velocity -= missed
			ships.return_from_tier(c, state)
			if bool(state.get("hulk", false)):
				_make_hulk(c)
		return
	var cap: CapitalBody = _tiered_capitals.get(body_id)
	if cap != null:
		_tiered_capitals.erase(body_id)
		if is_instance_valid(cap):
			_turn_on(cap)
			cap.cruise_velocity -= missed  # the row's cruise was boosted with the rows; the body's copy was parked
			if state.is_empty():
				_reframe(cap, parked_origin, world)
				cap.linear_velocity -= missed
				cap.unpark_from_tier(cap.global_transform, cap.linear_velocity, cap.angular_velocity)
			else:
				cap.unpark_from_tier(Transform3D(state["basis"], state["position"]), state["velocity"], state["angular"])


## Restores every parked body, its state taken from `core` (null: the core is gone, the bodies come back where they stand).
## Returns how many came back.
func restore_all(core: Object, world: WorldFrame, ships: ShipPool) -> int:
	var restored: int = 0
	for body_id: int in _tiered_ships.keys():
		var state: Dictionary = core.tier_take(body_id) if core != null else {}
		restore(body_id, state, world, ships)
		restored += 1
	for body_id: int in _tiered_capitals.keys():
		var state: Dictionary = core.tier_take(body_id) if core != null else {}
		restore(body_id, state, world, ships)
		restored += 1
	_tiered_ships.clear()
	_tiered_capitals.clear()
	_park_origins.clear()
	_park_boosts.clear()
	return restored


## Pooled ship `c` leaves play while parked: its row goes with it (`core` null when the core is gone).
func forget(c: Combatant, core: Object) -> void:
	if c == null or not is_instance_valid(c.ship):
		return
	var body_id: int = c.ship.get_instance_id()
	if not _tiered_ships.erase(body_id):
		return
	_park_origins.erase(body_id)
	_park_boosts.erase(body_id)
	if c.driver != null:
		c.driver.set_tiered(false)
	if core != null:
		core.tier_remove(body_id)  # leaves play, not a promotion
	ShiftableRegistry.set_out(c.ship, TIER_META, false)


## Capital `cap` leaves play while parked (destroyed): its row goes with it (`core` null when the core is gone).
func forget_capital(cap: CapitalBody, core: Object) -> void:
	if cap == null:
		return
	var body_id: int = cap.get_instance_id()
	if not _tiered_capitals.erase(body_id):
		return
	_park_origins.erase(body_id)
	_park_boosts.erase(body_id)
	if core != null:
		_turn_on(cap)  # it breaks up as it was drawn
		core.tier_remove(body_id)  # dies, not a promotion


# Turns `cap`'s rotating sections to where they were drawn: the core turned them on while its row flew.
static func _turn_on(cap: CapitalBody) -> void:
	if cap is CapitalShip:
		var ship: CapitalShip = cap
		CapitalRotorRows.take_turns(ship.surfaces.core, ship.get_instance_id(), ship.rotors)


## Rows whose body is gone (a capital freed by the bench's clear) leave the tier.
func prune(sim: SimCore) -> void:
	if sim.removals == _pruned_removals:
		return  # nothing left the tree since the last walk
	_pruned_removals = sim.removals
	for body_id: int in _tiered_capitals.keys():
		var cap: CapitalBody = _tiered_capitals[body_id]
		if not is_instance_valid(cap) or not cap.is_inside_tree():
			_tiered_capitals.erase(body_id)
			_park_origins.erase(body_id)
			_park_boosts.erase(body_id)
			sim.core.tier_remove(body_id)
	for body_id: int in _tiered_ships.keys():
		var c: Combatant = _tiered_ships[body_id]
		if not is_instance_valid(c.ship) or not c.ship.is_inside_tree():
			_tiered_ships.erase(body_id)
			_park_origins.erase(body_id)
			_park_boosts.erase(body_id)
			sim.core.tier_remove(body_id)


# A parked body skipped every rebase since it was parked; this puts it back at the same universe position in the frame of now.
func _reframe(body: Node3D, parked_origin: UniversePos, world: WorldFrame) -> void:
	if parked_origin == null or world == null or not is_instance_valid(world):
		return
	body.global_position = world.universe_to_local(parked_origin.plus_local(body.global_position))


func _origin(world: WorldFrame) -> UniversePos:
	return world.origin if world != null and is_instance_valid(world) else null


func _boost_mark(world: WorldFrame) -> PackedFloat64Array:
	return world.boost_sum.duplicate() if world != null and is_instance_valid(world) else PackedFloat64Array()


# What the velocity rebases since body `body_id` was parked took off every velocity: a parked body sat them out.
func _boosts_missed(body_id: int, world: WorldFrame) -> Vector3:
	var mark: PackedFloat64Array = _park_boosts.get(body_id, PackedFloat64Array())
	_park_boosts.erase(body_id)
	return world.boost_since(mark) if world != null and is_instance_valid(world) else Vector3.ZERO


# A promoted hulk: no pilot, no thrust, no assist, its trigger released; it coasts under Jolt as it drifted in the tier.
func _make_hulk(c: Combatant) -> void:
	if c.driver != null:
		c.driver.brain = null
	c.ship.set_hulk(true)
	c.cannon.set_combat_command(CombatCommand.new())


# A native AI pilot the host does not step yet would never think in the tier: it stays in Jolt until it is hosted.
func _waits_for_host(c: Combatant) -> bool:
	var pilot := c.driver.brain as AiPilot if c.driver != null else null
	return pilot != null and pilot.native_capable() and not c.driver.is_hosted()
