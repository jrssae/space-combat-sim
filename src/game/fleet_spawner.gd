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
## Until a ship is whole and out of its funnel it launches nobody, and its helm is held until the fleet has stopped in line at its
## places (`FleetGather`).
## A fleet that is `closing` is under way from the start, or keeps its speed out of the funnel, and its helms are held until it is
## near its fighting range (`FleetClosing`); one that comes through the gate gathers at rest.
##
## A warship that knows no jump points fades in at its place instead (`FADE`, `PhaseTransit`), whatever way was asked for.
##
## A fleet with `at_s` INF is only built: `call_in` says later where and when it comes.
##
## Leaving (`leave`): each warship by the way its brain would withdraw (`CapitalBrains.withdraw`), its fighters with it; the loose
## wings through the point one of the fleet's ships holds open.

const NODE_NAME: StringName = &"FleetSpawner"
const POOL_POINTS: int = 3
const FADE: StringName = &"fade"
## A warship comes out of the gate alone and once its way is clear of small ships (`TrafficControl.ask_big_arrival`). It flies on to its place at most this fast.
const FROM_GATE_MPS: float = 200.0
## The next ship asks for the gate once the last is this far past it, more its own length, m.
const GATE_CLEAR_M: float = 800.0
## How often leaving wings look for a way out, s.
const LOOK_S: float = 0.5

var services: GameServices = null
var groups: Array[FleetGroup] = []

var _points: JumpPointPool = null
var _named: Dictionary[StringName, int] = {}  # hull type -> how many of its names are given
var _craft: FleetWings = null
var _jump_in: FleetJumpIn = null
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
	made._jump_in = FleetJumpIn.new(made)
	p_services.world.add_child(made)
	FleetConsole.new(made).register()
	return made


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


## Builds the fleet of `entry` and brings it in as it says, at `entry.at_s` seconds from now. `entry` is a scenario's `fleets` line as
## read: `{fleet, faction, at, forward, arrive, at_s, helm, closing, mines}` with `at` a `UniversePos`.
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
			JumpCalls.tell(ship, entry.get("jump_call"))
			ship.targetable.transponder_on = bool(entry.get("transponder", false))
			group.capitals.append(ship)
			group.types.append(line["type"])
			group.places.append(line["offset"])
	group.lays_mines = bool(entry.get("mines", true))
	var now: bool = float(entry.get("at_s", 0.0)) <= 0.0
	group.arrive = _way_in(group, StringName(entry.get("arrive", FleetData.PLACED)), now)
	var here: bool = group.arrive == FleetData.PLACED and now
	for i: int in group.capitals.size():
		_world().spawn(group.capitals[i], group.at.plus_local(group.basis * group.places[i]), group.basis)
	if bool(entry.get("closing", false)) and group.arrive != FleetData.GATE:
		group.closing = FleetClosing.new()
		group.closing.take(group.capitals, CapitalBrains.of(_world()))  # while they are in play: a stowed ship has no brain
	if not here:
		for ship: CapitalShip in group.capitals:
			_stow(ship)
	_craft.reserve(group)
	if group.arrive == FleetData.JUMP:
		pool()
	groups.append(group)
	if here:
		_place(group)
	return group


## Brings a fleet that is only built in at `at`, facing `forward` (World), `in_s` from now.
func call_in(group: FleetGroup, at: UniversePos, forward: Vector3, in_s: float = 0.0) -> void:
	group.at = at
	group.basis = ScenarioLoader.basis_facing(forward)
	group.due_s = SimClock.now() + in_s


## Brings `group` in now, whatever its time.
func arrive_now(group: FleetGroup) -> void:
	if group.state != FleetGroup.State.WAITING:
		return
	group.state = FleetGroup.State.ARRIVING
	match group.arrive:
		FleetData.JUMP:
			_jump_in.bring_in(group)
		FleetData.GATE:
			group.gate_queue = PackedInt32Array(range(group.capitals.size() + (group.fleet["wings"] as Array).size()))
		_:
			for i: int in group.capitals.size():
				enter(group.capitals[i], _slot(group, i), _rest())
			_place(group)
			_set_off(group)
			if group.arrive == FADE:
				for ship: CapitalShip in group.hulls():
					PhaseTransit.attach(_world()).arrive(ship)


## Sets every placed fleet that is to be under way going, now that all of them stand in the scene.
func set_off() -> void:
	for group: FleetGroup in groups:
		if group.state == FleetGroup.State.HERE:
			_set_off(group)


## Sends `group` away, once: told again, it is on its way already. "" or why not.
func leave(group: FleetGroup) -> String:
	if group.state != FleetGroup.State.HERE:
		return "%s is not here yet" % group.label
	if group.leaving:
		return ""
	var sim: SimCore = SimCore.for_tree(get_tree())
	if CapitalBrains.of(_world()) == null or sim == null:
		return "no capital brains to fly them out"
	group.leaving = true
	group.closing = null
	group.sent.clear()
	var brains: CapitalBrains = CapitalBrains.of(_world())
	var together: Array[CapitalShip] = []
	for ship: CapitalShip in group.live_capitals():
		if not brains.withdrawing_via(ship) in [CapitalWithdraw.VIA_OWN_POINT, CapitalWithdraw.VIA_FRIENDLY_POINT, CapitalWithdraw.VIA_FADE]:
			brains.stay(ship)  # one that makes for a gate, or was to go with a friend, goes with its fleet
			ship.release_helm()
			together.append(ship)
		FleetWings.stay_real(ship)
		sim.core.capital_set_orders(ship.get_instance_id(), 0, 0, false, true)  # its brain finds the way out, as for a jump-out order
	group.party = brains.leave_together(together)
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
				_step_gather(group, look)
			FleetGroup.State.SPREADING:
				_step_spread(group, look)
			FleetGroup.State.HERE:
				if group.closing != null and group.closing.speed_mps == 0.0:
					_set_off(group)  # one brought in during play
				elif look and group.closing != null:
					_step_closing(group)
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
	WarshipRacks.allow(ship, int(line.get("out_at_once", 0)))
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
	if ship.hangar != null:
		ship.hangar.wings.keep_fighters(fighters)
	if fighters == 0:
		WarshipRacks.empty_of(ship)


# How the group really comes in: what was asked, or the next way its ships and the scene allow.
func _way_in(group: FleetGroup, asked: StringName, now: bool) -> StringName:
	if not group.types.is_empty() and group.types.all(CapitalData.fades) and not (now and asked == FleetData.PLACED):
		return FADE
	var opener: bool = FleetData.opener(group.types) >= 0
	if asked == FleetData.JUMP and not opener:
		return FleetData.GATE if _gate() != null else FleetData.PLACED
	if asked == FleetData.GATE and _gate() == null:
		return FleetData.JUMP if opener else FleetData.PLACED
	return asked


# --- into play -----------------------------------------------------------------------------------------------------------


# Out of play (hidden, off the native rows, out of Jolt and the rebase) until `enter`.
func _stow(ship: CapitalShip) -> void:
	ship.stow()
	ship.linear_velocity = Vector3.ZERO
	ShiftableRegistry.set_out(ship, WorldFrame.PARKED_META, true)


## Into play at `xform` (World-local), whole, its helm holding `velocity`.
func enter(ship: CapitalShip, xform: Transform3D, velocity: Vector3) -> void:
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
		_place_wing(group, w)
	group.state = FleetGroup.State.HERE
	if group.lays_mines and FleetMines.has_any(group.fleet, group.faction, group.arrive):
		FleetMines.lay(_world(), group)


func _place_wing(group: FleetGroup, w: int) -> void:
	var places: PackedVector3Array = FleetData.wing_places(group.fleet["wings"][w])
	var ships: Array[Combatant] = _craft.take(group, w, func(k: int) -> Transform3D:
		return Transform3D(group.basis, group.local_of(_world(), places[k])), _rest())
	_craft.form(group, ships)


# The ships out of their funnels fly on to their places, and get their helms once all are there.
func _step_gather(group: FleetGroup, look: bool) -> void:
	if not look or group.gather.is_empty():
		return
	for ship: CapitalShip in group.gather.step(group, groups, _world(), group.gate_asked or not group.gate_queue.is_empty()):
		_hand_over(group, ship)


# `ship` is at its place: its brain has the helm, or it stands still there.
func _hand_over(group: FleetGroup, ship: CapitalShip) -> void:
	ship.tier_exempt = false
	if not FleetGroup.is_in_play(ship):
		return
	if group.closing != null:
		var ahead: Vector3 = group.basis * Vector3.FORWARD
		ship.set_course(ahead, _rest() + group.closing.velocity_of(ship, ahead, group.closing.speed_mps))
	elif group.held:
		ship.set_course(group.basis * Vector3.FORWARD, _rest())
	else:
		ship.release_helm()


# --- under way toward the enemy ----------------------------------------------------------------------------------------------


# A placed fleet, its wings with it, is at its speed at once.
func _set_off(group: FleetGroup) -> void:
	if group.closing == null or group.closing.speed_mps > 0.0:
		return
	group.closing.choose(group, groups, _world())
	var velocity: Vector3 = _rest() + group.basis * Vector3.FORWARD * group.closing.speed_mps
	for ship: CapitalShip in group.live_capitals():
		_give_velocity(ship, velocity)
		ship.set_course(group.basis * Vector3.FORWARD, velocity)
	for c: Combatant in group.live_craft():
		_give_velocity(c.ship, velocity)


# A body in the tier flies on its row, not by its own velocity: out of it first.
static func _give_velocity(body: RigidBody3D, velocity: Vector3) -> void:
	if body.has_meta(TierDirector.TIER_META) and TierDirector.current() != null:
		TierDirector.current().promote_body(body.get_instance_id())
	body.linear_velocity = velocity


# Near its fighting range its brains take the helm; ships told to hold stand still there, or steam on with no enemy before them.
func _step_closing(group: FleetGroup) -> void:
	if not group.closing.step(group, groups, _world()):
		return
	var steams_on: bool = group.held and not group.closing.met
	group.closing = null
	if steams_on:
		return
	for ship: CapitalShip in group.live_capitals():
		_hand_over(group, ship)


# --- out of a funnel -------------------------------------------------------------------------------------------------------


## A ship still in a funnel launches nobody, whatever is near.
func keep_aboard(ship: CapitalShip, keep: bool) -> void:
	if ship.hangar != null:
		ship.hangar.auto = not keep
	var complement: CarrierComplement = CarrierComplement.of(ship)
	if complement != null:
		complement.jumping = keep
	WarshipRacks.hold_launches(ship, keep)


# While its ships come out: their clamped fighters are spared with them, and each ship out of its funnel may launch.
func _step_arrival(group: FleetGroup) -> void:
	var transits: VortexTransits = VortexTransits.attach(_world())
	var passing: bool = false
	for ship: CapitalShip in group.hulls():
		if not group.there_s.has(ship):
			continue
		if transits.is_passing(ship):
			passing = true
			if ship.pads != null:
				for c: Combatant in services.ships.alive(FleetData.fighter_of(ship.type_id)):
					if ship.pads.is_docked(c.ship):
						for point: JumpVortex in group.points:
							point.spare(c.ship)
		elif ship.hangar != null and not ship.hangar.auto or CarrierComplement.of(ship) != null and CarrierComplement.of(ship).jumping \
				or WarshipRacks.is_held(ship):
			keep_aboard(ship, false)
	if group.arrive == FleetData.GATE or not group.gate_queue.is_empty() or group.gate_asked:
		_step_gate(group)
		passing = passing or group.gate_asked or not group.gate_queue.is_empty()
	if not passing:
		group.state = FleetGroup.State.SPREADING
	_step_places(group)


func _step_spread(group: FleetGroup, look: bool) -> void:
	_step_places(group)
	_step_gather(group, look)
	if not group.there_s.is_empty():
		return
	if group.gather.is_empty():
		group.courses.clear()
		group.state = FleetGroup.State.HERE


## `ship` takes this course once it is out of the funnel.
func fly_out(group: FleetGroup, ship: CapitalShip, heading: Vector3, velocity: Vector3) -> void:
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
		elif group.closing != null:  # until the whole fleet is out and runs in
			group.closing.comes_out(capital)
			var ahead: Vector3 = group.courses[capital][0]
			capital.set_course(ahead, _rest() + group.closing.velocity_of(capital, ahead, group.closing.speed_mps))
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
			if group.closing != null:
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
			_jump_in.bring_one(group, index)
		else:
			enter(ship, _slot(group, index), _rest())
			_hand_over(group, ship)
		return
	group.gate_asked = true
	gate.traffic.ask_big_arrival(func() -> void:
		group.gate_asked = false
		if not is_instance_valid(ship) or not is_inside_tree() or not groups.has(group):
			return
		var at: Transform3D = gate.arrival_transform()
		var way: Vector3 = _slot(group, index).origin - at.origin
		var mps: float = FleetGather.pace(CapitalBrainSpec.helm_numbers(ship.flight_spec, ship.layout), way.length(), FROM_GATE_MPS)
		enter(ship, at, _rest() - at.basis.z * mps)
		keep_aboard(ship, true)
		gate.bring_through(ship, true)
		fly_out(group, ship, way if way.length() > GATE_CLEAR_M else Vector3.ZERO, ship.linear_velocity)
		group.gather.send(ship, group.places[index], mps, Vector3.ZERO, 0.0, way.length())
		group.there_s[ship] = SimClock.now()
		group.gate_last = ship, BigLane.first_leg(gate.local_of(_slot(group, index).origin)), GateLine.reach_m(ship), "fleet %s" % ship.name)


func _ask_for_wing(group: FleetGroup, gate: Jumpgate, w: int) -> void:
	group.gate_asked = true
	group.gate_last = null
	var middle: Vector3 = group.fleet["wings"][w]["offset"]
	var places: PackedVector3Array = FleetData.wing_places(group.fleet["wings"][w])
	gate.traffic.ask_arrival(func() -> void:
		group.gate_asked = false
		if not is_inside_tree() or not groups.has(group):  # taken back since it asked
			return
		var ships: Array[Combatant] = _craft.take(group, w, func(k: int) -> Transform3D:
			var off: Vector3 = places[k] - middle
			return gate.arrival_transform(Vector3(off.x, -off.z, 0.0)), gate.arrival_velocity() + _rest())
		for c: Combatant in ships:
			gate.bring_through(c.ship)
		_craft.form(group, ships), false, "fleet %s" % group.label)


## The warships and wings of `left` (`FleetGroup.gate_queue`'s indices), which no jump point had room or time for: one after another by
## the gate, or at their places at once with none.
func bring_by_gate(group: FleetGroup, left: PackedInt32Array) -> void:
	if _gate() != null:
		group.gate_queue = left
		return
	push_warning("FleetSpawner: %s has more ships than its jump points take, and there is no gate; they stand at their places" % group.label)
	for index: int in left:
		if index < group.capitals.size():
			enter(group.capitals[index], _slot(group, index), _rest())
			_hand_over(group, group.capitals[index])
		else:
			_place_wing(group, index - group.capitals.size())


# --- helpers ---------------------------------------------------------------------------------------------------------------


func wings() -> FleetWings:
	return _craft


func _world() -> WorldFrame:
	return services.world


func _rest() -> Vector3:
	return services.world.rest_velocity()


func _gate() -> Jumpgate:
	return services.gates.gate() if services.gates != null else null


## The jump points its fleets come out of.
func pool() -> JumpPointPool:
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
