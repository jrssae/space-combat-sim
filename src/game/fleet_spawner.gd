class_name FleetSpawner
extends Node
## Puts whole fleets into the flight scene and sends them away again: one spawner for the scenario's `fleets`, the console's
## `fleet` and whoever else asks. A child of `World`, stepped with it. The fleets are data (`FleetData`).
##
## Everything is built when a fleet is asked for (`add`): at load, behind the loading screen. A fleet that comes later waits out
## of play, as the pooled raid carriers do.
##
## How it comes in (`FleetData.ARRIVALS`):
## - `placed`: every ship stands in its place.
## - `jump`: the whole fleet out of one jump point, opened by its largest ship that can, the hulls that cannot beside her
##   (`FleetLanes`); then each ship flies on to its place. A fleet with no such ship takes the gate, or is placed.
## - `gate`: through the scene's jumpgate and its traffic control, one warship at a time; a hull the gate does not take opens a
##   point of its own, or is placed. With no gate in the scene it comes by jump point.
## Until a ship is whole and out of its funnel it launches nobody, and its helm is held until it is at its place.
##
## Leaving (`leave`): each warship by the way its brain would withdraw (`CapitalBrains.withdraw`), its fighters with it; the loose
## wings through the point one of the fleet's ships holds open.

const NODE_NAME: StringName = &"FleetSpawner"
const POOL_POINTS: int = 3
const FIGHTER_MPS: float = 150.0
## A warship out of the gate flies on to its place at most this fast, and for at most this long before its brain takes over.
const FROM_GATE_MPS: float = 200.0
const FROM_GATE_S: float = 60.0
## The next ship asks for the gate once the last is this far past it, more its own length, m.
const GATE_CLEAR_M: float = 800.0
## How often leaving wings look for a way out, s.
const LOOK_S: float = 0.5

var services: GameServices = null
var groups: Array[FleetGroup] = []

var _points: JumpPointPool = null
var _named: Dictionary[StringName, int] = {}  # hull type -> how many of its names are given
var _craft: FleetWings = null
var _look_s: float = 0.0


## The spawner of the scene's World, made on first use.
static func attach(p_services: GameServices) -> FleetSpawner:
	var found := p_services.world.get_node_or_null(NodePath(NODE_NAME)) as FleetSpawner
	if found != null:
		return found
	var made := FleetSpawner.new()
	made.name = NODE_NAME
	made.services = p_services
	made._craft = FleetWings.new(p_services)
	p_services.world.add_child(made)
	FleetConsole.new(made).register()
	return made


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


## Builds the fleet of `entry` and brings it in as it says, at `entry.at_s` seconds from now. `entry` is a scenario's `fleets` line as
## read: `{fleet, faction, at, forward, arrive, at_s, helm}` with `at` a `UniversePos`.
func add(entry: Dictionary) -> FleetGroup:
	var group := FleetGroup.new()
	group.fleet = entry["fleet"]
	group.faction = entry.get("faction", group.fleet["faction"])
	group.label = _free_label(String(group.fleet["name"]))
	group.at = entry["at"]
	group.basis = ScenarioLoader.basis_facing(entry["forward"])
	group.held = StringName(entry.get("helm", ScenarioWings.HELM_FREE)) == ScenarioWings.HELM_HOLD
	group.due_s = SimClock.now() + float(entry.get("at_s", 0.0))
	for i: int in (group.fleet["capitals"] as Array).size():
		var line: Dictionary = group.fleet["capitals"][i]
		var ship: CapitalShip = _build(line, group, i)
		if ship != null:
			group.capitals.append(ship)
			group.types.append(line["type"])
			group.places.append(line["offset"])
	group.arrive = _way_in(group, StringName(entry.get("arrive", FleetData.PLACED)))
	var here: bool = group.arrive == FleetData.PLACED and float(entry.get("at_s", 0.0)) <= 0.0
	for i: int in group.capitals.size():
		_world().spawn(group.capitals[i], group.at.plus_local(group.basis * group.places[i]), group.basis)
		if not here:
			_stow(group.capitals[i])
	_craft.reserve(group)
	if group.arrive == FleetData.JUMP:
		_pool()
	groups.append(group)
	if here:
		_place(group)
	return group


## Brings `group` in now, whatever its time.
func arrive_now(group: FleetGroup) -> void:
	if group.state != FleetGroup.State.WAITING:
		return
	group.state = FleetGroup.State.ARRIVING
	match group.arrive:
		FleetData.JUMP:
			_open_point(group)
		FleetData.GATE:
			group.gate_queue = PackedInt32Array(range(group.capitals.size() + (group.fleet["wings"] as Array).size()))
		_:
			for i: int in group.capitals.size():
				_enter(group.capitals[i], _slot(group, i), _rest())
			_place(group)


## Sends `group` away. "" or why not.
func leave(group: FleetGroup) -> String:
	if group.state != FleetGroup.State.HERE:
		return "%s is not here yet" % group.label
	var sim: SimCore = SimCore.for_tree(get_tree())
	if CapitalBrains.of(_world()) == null or sim == null:
		return "no capital brains to fly them out"
	group.leaving = true
	group.sent.clear()
	for ship: CapitalShip in group.live_capitals():
		FleetWings.stay_real(ship)
		ship.release_helm()
		sim.core.capital_set_exit(ship.get_instance_id(), 0, 0.0, 0.0, 0.0)
		sim.core.capital_set_orders(ship.get_instance_id(), 0, 0, false, true)  # its brain finds the way out, as for a jump-out order
	return ""


## The fleet called `label`, or null; the newest for an empty one.
func find(label: String) -> FleetGroup:
	for i: int in range(groups.size() - 1, -1, -1):
		if label.is_empty() or groups[i].label.to_lower() == label.to_lower() or String(groups[i].fleet["id"]) == label:
			return groups[i]
	return null


func _physics_process(delta: float) -> void:
	_look_s -= delta
	var look: bool = _look_s <= 0.0
	if look:
		_look_s = LOOK_S
	for group: FleetGroup in groups:
		match group.state:
			FleetGroup.State.WAITING:
				if SimClock.now() >= group.due_s:
					arrive_now(group)
			FleetGroup.State.ARRIVING:
				_step_arrival(group)
			FleetGroup.State.SPREADING:
				_step_spread(group)
		if look and group.leaving:
			_craft.send_out(group)


# --- building ------------------------------------------------------------------------------------------------------------


# One warship of the file, for the group's side, with the fighters the file gives it. Null (with a warning) when its asset is missing.
func _build(line: Dictionary, group: FleetGroup, index: int) -> CapitalShip:
	var type: StringName = line["type"]
	var label: String = ShipNames.pick(type, group.faction, _named.get(type, 0))
	if not label.is_empty():
		_named[type] = _named.get(type, 0) + 1
	else:
		label = ShipNames.free_name(type, group.faction, hash([services.scenario_seed, group.label, index]), _names_taken())
	if label.is_empty():
		label = "%s %d" % [ShipCatalog.entry_text(type, "name").to_upper(), _count_of(type) + 1]
	var ship: CapitalShip = CapitalShip.create(type, group.faction, label, _rest())
	if ship == null:
		push_warning("FleetSpawner: %s is not generated (scripts/gen_assets.sh, then import)" % type)
		return null
	var fighters: int = line["fighters"]
	if fighters != FleetData.ALL_FIGHTERS:
		_trim(ship, fighters)
	return ship


# The names in play and those of the ships still waiting to come.
func _names_taken() -> Dictionary:
	var taken: Dictionary = ShipNames.names_in_play(get_tree())
	for group: FleetGroup in groups:
		for ship: CapitalShip in group.hulls():
			taken[ShipNames.bare_name(ship.targetable.display_name)] = true
	return taken


func _count_of(type: StringName) -> int:
	var n: int = 0
	for group: FleetGroup in groups:
		for ship: CapitalShip in group.hulls():
			n += 1 if ship.type_id == type else 0
	return n


# Leaves `fighters` fighters aboard `ship`; its shuttles stay.
static func _trim(ship: CapitalShip, fighters: int) -> void:
	var complement: CarrierComplement = CarrierComplement.of(ship)
	if complement != null and fighters == 0:
		complement.empty()
	if ship.hangar == null:
		return
	var left: int = fighters
	for type: Variant in ship.hangar.stock.keys():
		if HangarCraft.is_fighter(type):
			var kept: int = mini(int(ship.hangar.stock[type]), left)
			left -= kept
			if kept > 0:
				ship.hangar.stock[type] = kept
			else:
				ship.hangar.stock.erase(type)
	ship.hangar.wings.restock()


# How the group really comes in: what was asked, or the next way its ships and the scene allow.
func _way_in(group: FleetGroup, asked: StringName) -> StringName:
	var opener: bool = FleetData.opener(group.types) >= 0
	if asked == FleetData.JUMP and not opener:
		return FleetData.GATE if _gate() != null else FleetData.PLACED
	if asked == FleetData.GATE and _gate() == null:
		return FleetData.JUMP if opener else FleetData.PLACED
	return asked


# --- into play -----------------------------------------------------------------------------------------------------------


# Out of play (hidden, off the native rows, out of Jolt and the rebase) until `_enter`.
func _stow(ship: CapitalShip) -> void:
	ship.stow()
	ship.linear_velocity = Vector3.ZERO
	ShiftableRegistry.set_out(ship, WorldFrame.PARKED_META, true)


# Into play at `xform` (World-local), whole, its helm holding `velocity`.
func _enter(ship: CapitalShip, xform: Transform3D, velocity: Vector3) -> void:
	ShiftableRegistry.set_out(ship, WorldFrame.PARKED_META, false)
	ship.process_mode = Node.PROCESS_MODE_INHERIT
	ship.visible = true
	ship.tier_exempt = true  # a real body, however far from the player, until it is at its place
	ship.global_transform = xform
	ship.linear_velocity = velocity
	ship.angular_velocity = Vector3.ZERO
	ship.enter_play()
	ship.set_course(Vector3.ZERO, velocity)
	ship.reset_physics_interpolation()


# The whole group stands in its places: helms to their brains (or held), the wings beside them.
func _place(group: FleetGroup) -> void:
	for ship: CapitalShip in group.hulls():
		_hand_over(group, ship)
	for w: int in (group.fleet["wings"] as Array).size():
		var places: PackedVector3Array = FleetData.wing_places(group.fleet["wings"][w])
		var ships: Array[Combatant] = _craft.take(group, w, func(k: int) -> Transform3D:
			return Transform3D(group.basis, group.local_of(_world(), places[k])), _rest())
		_craft.form(group, ships)
	group.state = FleetGroup.State.HERE


# `ship` is at its place: its brain has the helm, or it stands still there.
func _hand_over(group: FleetGroup, ship: CapitalShip) -> void:
	ship.tier_exempt = false
	if not FleetGroup.is_in_play(ship):
		return
	if group.held:
		ship.set_course(group.basis * Vector3.FORWARD, _rest())
	else:
		ship.release_helm()


# --- by jump point ---------------------------------------------------------------------------------------------------------


# The whole group out of one point behind its places.
func _open_point(group: FleetGroup) -> void:
	_bring_out(group, FleetLanes.order(group.places, FleetData.opener(group.types)), true)


# The capitals of `order` (the opener first) and, `with_wings`, the wings, side by side out of a point the opener opens.
func _bring_out(group: FleetGroup, order: PackedInt32Array, with_wings: bool) -> void:
	var plan: Dictionary = FleetLanes.plan(group.types, group.places, order, group.fleet["wings"] if with_wings else [])
	var lanes: PackedVector2Array = plan["lanes"]
	var basis: Basis = group.basis
	var mouth: Vector3 = group.local_of(_world(), plan["mouth"])
	var lead: CapitalShip = group.capitals[order[0]]
	var out_s: float = plan["spread_s"]
	var velocities := PackedVector3Array()
	for k: int in order.size():
		var lane := Vector3(lanes[k].x, lanes[k].y, 0.0)
		var way: Vector3 = group.places[order[k]] - ((plan["mouth"] as Vector3) + lane)
		velocities.append(_rest() + basis * way / out_s)
		_enter(group.capitals[order[k]], Transform3D(basis, mouth + basis * lane), velocities[k])
	var point: JumpVortex = _pool().open_with(Transform3D(basis, mouth), plan["fit"], JumpVortex.Direction.ARRIVAL, JumpPointPool.BY_RULE, lead)
	if point == null:
		push_warning("FleetSpawner: %s could not open its jump point; the fleet stands where it would have come out" % lead.name)
	else:
		group.point = point
		group.points_opened += 1
	var transits: VortexTransits = VortexTransits.attach(_world())
	for k: int in order.size():
		var ship: CapitalShip = group.capitals[order[k]]
		_keep_aboard(ship, true)
		_fly_out(group, ship, basis * Vector3.FORWARD, velocities[k])
		group.there_s[ship] = SimClock.now() + VortexTransit.MAX_TRANSIT_S + out_s
		if point != null:
			transits.begin_arrival(ship, point, ship.global_position, velocities[k], true)
	if not with_wings:
		return
	for w: int in (group.fleet["wings"] as Array).size():
		var lane: Vector2 = lanes[order.size() + w]
		var middle: Vector3 = group.fleet["wings"][w]["offset"]
		var places: PackedVector3Array = FleetData.wing_places(group.fleet["wings"][w])
		var velocity: Vector3 = _rest() + basis * Vector3.FORWARD * FIGHTER_MPS
		var ships: Array[Combatant] = _craft.take(group, w, func(k: int) -> Transform3D:
			var off: Vector3 = places[k] - middle
			return Transform3D(basis, mouth + basis * Vector3(lane.x + off.x, lane.y - off.z, 0.0)), velocity)
		for c: Combatant in ships:
			if point != null:
				transits.begin_arrival(c.ship, point, c.ship.global_position, velocity)
		_craft.form(group, ships)


# A ship still in a funnel launches nobody, whatever is near.
func _keep_aboard(ship: CapitalShip, keep: bool) -> void:
	if ship.hangar != null:
		ship.hangar.auto = not keep
	var complement: CarrierComplement = CarrierComplement.of(ship)
	if complement != null:
		complement.jumping = keep


# While its ships come out: their clamped fighters are spared with them, and each ship out of its funnel may launch.
func _step_arrival(group: FleetGroup) -> void:
	var transits: VortexTransits = VortexTransits.attach(_world())
	var passing: bool = false
	for ship: CapitalShip in group.hulls():
		if not group.there_s.has(ship):
			continue
		if transits.is_passing(ship):
			passing = true
			if ship.pads != null and is_instance_valid(group.point) and group.point.is_active():
				for c: Combatant in services.ships.alive(FleetData.fighter_of(ship.type_id)):
					if ship.pads.is_docked(c.ship):
						group.point.spare(c.ship)
		elif ship.hangar != null and not ship.hangar.auto or CarrierComplement.of(ship) != null and CarrierComplement.of(ship).jumping:
			_keep_aboard(ship, false)
	if group.arrive == FleetData.GATE:
		_step_gate(group)
		passing = passing or group.gate_asked or not group.gate_queue.is_empty()
	if not passing:
		group.state = FleetGroup.State.SPREADING
	_step_places(group)


func _step_spread(group: FleetGroup) -> void:
	_step_places(group)
	if group.there_s.is_empty():
		group.state = FleetGroup.State.HERE


# `ship` takes this course once it is out of the funnel.
func _fly_out(group: FleetGroup, ship: CapitalShip, heading: Vector3, velocity: Vector3) -> void:
	group.courses[ship] = PackedVector3Array([heading, velocity - _rest()])


# In a funnel a ship keeps its nose and the speed the funnel gives it: a hull that brakes by turning round would come out broadside,
# across its neighbor's lane.
func _step_courses(group: FleetGroup) -> void:
	for ship: Variant in group.courses.keys():
		if not is_instance_valid(ship):
			group.courses.erase(ship)
			continue
		var capital := ship as CapitalShip
		if VortexTransits.attach(_world()).is_passing(capital):
			capital.set_course(-capital.global_basis.z, capital.linear_velocity)
		else:
			capital.set_course(group.courses[capital][0], group.courses[capital][1] + _rest())
			group.courses.erase(ship)


# Each ship whose way out of the point or the gate is behind it gets its helm.
func _step_places(group: FleetGroup) -> void:
	_step_courses(group)
	for ship: Variant in group.there_s.keys():
		if not is_instance_valid(ship):
			group.there_s.erase(ship)
		elif SimClock.now() >= group.there_s[ship] and not VortexTransits.attach(_world()).is_passing(ship as Node):
			group.there_s.erase(ship)
			_hand_over(group, ship as CapitalShip)


# --- by the gate -----------------------------------------------------------------------------------------------------------


# One warship or wing at a time: the next asks the gate's traffic control once the last is well clear of it.
func _step_gate(group: FleetGroup) -> void:
	var gate: Jumpgate = _gate()
	if gate == null or group.gate_asked or group.gate_queue.is_empty():
		return
	var last: CapitalShip = group.gate_last
	if last != null and is_instance_valid(last) and FleetGroup.is_in_play(last) and (VortexTransits.attach(_world()).is_passing(last) \
			or last.global_position.distance_to(gate.arrival_transform().origin) < GATE_CLEAR_M + last.length_m()):
		return
	var index: int = group.gate_queue[0]
	group.gate_queue.remove_at(0)
	if index >= group.capitals.size():
		_ask_for_wing(group, gate, index - group.capitals.size())
		return
	var ship: CapitalShip = group.capitals[index]
	if not GateFit.of_capital(ship).refusal(gate.vortex.fit).is_empty():
		if ship.can_open_jump_point():
			_bring_out(group, PackedInt32Array([index]), false)
		else:
			_enter(ship, _slot(group, index), _rest())
			_hand_over(group, ship)
		return
	group.gate_asked = true
	gate.traffic.ask_arrival(func() -> void:
		group.gate_asked = false
		if not is_instance_valid(ship) or not is_inside_tree():
			return
		var at: Transform3D = gate.arrival_transform()
		var way: Vector3 = _slot(group, index).origin - at.origin
		_enter(ship, at, _rest() - at.basis.z * FROM_GATE_MPS)
		_keep_aboard(ship, true)
		gate.bring_through(ship, true)
		var fly_s: float = clampf(way.length() / FROM_GATE_MPS, 1.0, FROM_GATE_S)
		_fly_out(group, ship, way if way.length() > GATE_CLEAR_M else Vector3.ZERO, _rest() + way.normalized() * minf(way.length() / fly_s, FROM_GATE_MPS))
		group.there_s[ship] = SimClock.now() + fly_s
		group.gate_last = ship, false, "fleet %s" % ship.name)


func _ask_for_wing(group: FleetGroup, gate: Jumpgate, w: int) -> void:
	group.gate_asked = true
	group.gate_last = null
	var middle: Vector3 = group.fleet["wings"][w]["offset"]
	var places: PackedVector3Array = FleetData.wing_places(group.fleet["wings"][w])
	gate.traffic.ask_arrival(func() -> void:
		group.gate_asked = false
		if not is_inside_tree():
			return
		var ships: Array[Combatant] = _craft.take(group, w, func(k: int) -> Transform3D:
			var off: Vector3 = places[k] - middle
			return gate.arrival_transform(Vector3(off.x, -off.z, 0.0)), gate.arrival_velocity() + _rest())
		for c: Combatant in ships:
			gate.bring_through(c.ship)
		_craft.form(group, ships), false, "fleet %s" % group.label)


# --- helpers ---------------------------------------------------------------------------------------------------------------


func _world() -> WorldFrame:
	return services.world


func _rest() -> Vector3:
	return services.world.rest_velocity()


func _gate() -> Jumpgate:
	return services.gates.gate() if services.gates != null else null


func _pool() -> JumpPointPool:
	if _points == null or not is_instance_valid(_points):
		_points = JumpPointPool.new()
		_points.name = "FleetJumpPoints"
		_points.world = _world()
		_world().add_child(_points)
		_points.prepare(POOL_POINTS)
	return _points


func _slot(group: FleetGroup, index: int) -> Transform3D:
	return Transform3D(group.basis, group.local_of(_world(), group.places[index]))


# The fleet's name, numbered when one of that name is in the scene already.
func _free_label(wanted: String) -> String:
	var n: int = 1
	var label: String = wanted
	while groups.any(func(g: FleetGroup) -> bool: return g.label == label):
		n += 1
		label = "%s %d" % [wanted, n]
	return label
