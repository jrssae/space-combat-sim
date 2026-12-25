class_name CapitalBrains
extends Node
## Every capital ship's helm and `capital` brain on the native core (M10-T16, D12.10, Q70): a child of `World` that joins each
## `CapitalShip` to the core's capital table (`ScsSimCore.capital_add`, from `CapitalBrainSpec`), pushes what changes per event
## (a mount, engine or bay lost, the reactor's share, a refitted drive), and once a tick hands on what the brains decided at
## the AI job's join: each ship's order to its guns and beams (`set_order_id`, a subsystem to aim at with it), and a withdraw's
## exit (`CapitalWithdraw`: its own point, a friendly one, a gate, or none). The helm flies every tick in `CapitalFlight`.
##
## A carrier's count of hostiles within reach goes to its hangar (`CapitalHangar.on_threat`), and its withdraw waits for its
## fighters: `CarrierLeave` says when it goes and takes them along. A flown carrier's pilot calls them up the same way
## (`call_up`) and decides alone. Ships told to leave together (`leave_together`) share the points they open: a `JumpParty` says who
## opens one and who goes in beside it.
##
## Priority -5: after `BrainBatch` (-9) joins the job, before the flight (-1) and the guns (`SimCore.step_now`).
## Console: command `capbrain`, provider `capital_brain` (`CapitalBrainConsole`); command `hangar`, provider `hangars`
## (`HangarConsole`).

## A ship went through its exit and left play (D12.10's withdraw).
signal withdrew(ship: CapitalShip, via: StringName)

const NODE_NAME: StringName = &"CapitalBrains"
const PRIORITY: int = -5
## How often a carrier on its way out looks at its fighters again, s.
const LEAVE_S: float = 0.5
## A ship turning to where its point has room flies for a place this far off that way, m.
const LOOK_M: float = 20000.0

## Withdrawals asked for, exits found by kind, ships that went through (readouts).
var withdraw_asks: int = 0
## Fighters that went out of a fight after their carrier so far, and those it left behind.
var craft_followed: int = 0
var craft_left: int = 0
var exits: Dictionary = {}
var gone: int = 0
## Ways out that were gone before their ship was through.
var exits_lost: int = 0
## When its captains give a fight up, and why each that wants out does not open its own point yet (ship -> `CapitalRetreat`'s reason).
var retreat := CapitalRetreat.new()
var refused: Dictionary = {}
var _runs_since: Dictionary = {}  # ship -> when it first wanted out, sim time

var _ships: Array[CapitalShip] = []
var _mount_names: Dictionary = {}  # ship -> PackedStringArray, in `capital_add`'s order
var _point_keys: Dictionary = {}  # ship -> PackedStringArray
var _links: Dictionary = {}  # ship -> [[signal, callable], ...]
var _via: Dictionary = {}  # ship -> how it is withdrawing
var _friendly: Dictionary = {}  # ship -> the friendly ship's point it flies to
var _hostility := NativeHostility.new()
var _tuned_core: Object = null
var _pool: JumpPointPool = null
var _console: CapitalBrainConsole = null
var _hangar_console: HangarConsole = null
var _leaves: Dictionary = {}  # ship -> its CarrierLeave, from the call to its crossing
var _asked: Dictionary = {}  # the ships of those whose withdraw waits for its fighters
var _leave_due_s: float = 0.0
var _brought: Dictionary = {}  # ship on its way out -> whether it was kept out of the low-attention tier before
var _turns: Dictionary = {}  # the ships turning to where their point has room
var _drive_due: Dictionary = {}  # the ships that found no way out while their own jump drive charged
var _parties: Array[JumpParty] = []
var _left_behind: Dictionary = {}  # those no point of their party took: they ask again once there is a way out


func _init() -> void:
	name = NODE_NAME
	process_physics_priority = PRIORITY


static func attach(world: Node) -> CapitalBrains:
	var found: CapitalBrains = of(world)
	if found != null:
		return found
	var made := CapitalBrains.new()
	world.add_child(made)
	return made


static func of(world: Node) -> CapitalBrains:
	if world == null or not is_instance_valid(world):
		return null
	return world.get_node_or_null(NodePath(NODE_NAME)) as CapitalBrains


func _ready() -> void:
	_console = CapitalBrainConsole.new(self)
	_console.register()
	_hangar_console = HangarConsole.new(self)
	_hangar_console.register()


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


## Takes `ship` into the table (again: a refitted drive keeps its course, memory and orders).
func join(ship: CapitalShip) -> void:
	var core: Object = _core()
	if ship == null or core == null:
		return
	_tune(core)
	var mounts: Dictionary = CapitalBrainSpec.mounts(ship)
	var points: Dictionary = CapitalBrainSpec.points(ship)
	core.capital_add(ship.get_instance_id(), CapitalBrainSpec.helm_numbers(ship.flight_spec, ship.layout),
			CapitalBrainSpec.brain_numbers(ship), mounts["packed"], points["packed"])
	core.capital_set_aims(ship.get_instance_id(), mounts["aims"], points["aims"], CapitalAimPoints.solid_in_the_middle(ship))
	_mount_names[ship] = mounts["names"]
	_point_keys[ship] = points["keys"]
	if not _ships.has(ship):
		_ships.append(ship)
		var changed: Callable = refresh.bind(ship)
		var links: Array = [[ship.mount_lost, changed.unbind(1)], [ship.section_changed, changed.unbind(2)],
				[ship.ship_disabled, changed], [ship.damageable.restored, changed], [ship.damageable.restored, _on_repaired.bind(ship)]]
		for link: Array in links:
			(link[0] as Signal).connect(link[1])
		_links[ship] = links
	refresh(ship)
	retreat.joined(ship, core)


func leave(ship: CapitalShip) -> void:
	var core: Object = _core()
	if core != null:
		core.capital_remove(ship.get_instance_id())
	_ships.erase(ship)
	_mount_names.erase(ship)
	_point_keys.erase(ship)
	_via.erase(ship)
	_drive_due.erase(ship)
	_left_behind.erase(ship)
	_leave_party(ship)
	retreat.forget(ship)
	_runs_since.erase(ship)
	call_off(ship)
	for link: Array in _links.get(ship, []):
		if (link[0] as Signal).is_connected(link[1]):
			(link[0] as Signal).disconnect(link[1])
	_links.erase(ship)


## Pushes what changed on `ship` since it joined: which mounts and subsystems work, its reactor and engines.
func refresh(ship: CapitalShip) -> void:
	var core: Object = _core()
	if core == null or not is_instance_valid(ship) or not _ships.has(ship):
		return
	var w: Array[PackedByteArray] = CapitalBrainSpec.works(ship, _mount_names[ship], _point_keys[ship])
	core.capital_set_works(ship.get_instance_id(), w[0], w[1])
	var s: Array = CapitalBrainSpec.status(ship)
	core.capital_set_status(ship.get_instance_id(), float(s[0]), int(s[1]), int(s[2]), _charge_of(ship))


## The capital ships in the table, in join order.
func ships() -> Array[CapitalShip]:
	return _ships


## How `ship` is withdrawing (`CapitalWithdraw.VIA_*`), empty when it is not.
func withdrawing_via(ship: CapitalShip) -> StringName:
	return _via.get(ship, &"")


## `ship`'s brain as the core holds it: `{state, target, aim, attitude, thinks, held, exit, withdraw_asked, order,
## clear_shot_m, leaving, drifts, stand_m}` (how far it has left to a place with a clear shot, 0 on no such move; whether its damage
## sent it out until it is repaired; whether it drifts in shock; how far off its target it fights from), empty when it has none.
func brain_state(ship: CapitalShip) -> Dictionary:
	var core: Object = _core()
	var raw: Array = core.capital_brain_state(ship.get_instance_id()) if core != null and ship != null else []
	if raw.size() < 9:
		return {}
	return {"state": StringName(raw[0]), "target": int(raw[1]), "aim": raw[2], "attitude": int(raw[3]), "thinks": int(raw[4]),
			"held": int(raw[5]) == 1, "exit": int(raw[6]), "withdraw_asked": bool(raw[7]), "order": int(raw[8]),
			"clear_shot_m": float(raw[16]), "leaving": bool(raw[18]), "drifts": bool(raw[19]), "stand_m": float(raw[20])}


func _physics_process(delta: float) -> void:
	var core: Object = _core()
	if core == null or _ships.is_empty():
		return
	_tune(core)
	for party: JumpParty in _parties.duplicate():
		if not party.step(delta, _rest()):
			_parties.erase(party)
	_leave_due_s -= delta
	if _leave_due_s <= 0.0:
		_leave_due_s = LEAVE_S
		_step_leaves(core)
		_ask_again(core)
		retreat.step(_ships, core, brain_state, _way_out)
		CapitalPoses.step_all(_ships, brain_state)
	var changes: Array = core.capital_take_changes()
	var bodies: PackedInt64Array = changes[0]
	if bodies.is_empty():
		return
	var targets: PackedInt64Array = changes[1]
	var aims: PackedVector3Array = changes[2]
	var flags: PackedByteArray = changes[3]
	var guns: CapitalGuns = CapitalGuns.of(get_parent())
	var beams: CapitalBeams = CapitalBeams.of(get_parent())
	for i: int in bodies.size():
		var ship: CapitalShip = CapitalShip.of_body(bodies[i])
		if ship == null:
			continue
		if flags[i] & 1:
			var has_aim: bool = flags[i] & 2 != 0
			if guns != null:
				guns.set_order_id(ship, targets[i], aims[i], has_aim, flags[i] & 16 != 0)
			if beams != null:
				beams.set_order_id(ship, targets[i], aims[i], has_aim)
		if flags[i] & 4:
			withdraw(ship, core)
		if flags[i] & 8 and changes.size() >= 6:
			var fighters: int = (changes[4] as PackedInt32Array)[i]
			var warships: int = (changes[5] as PackedInt32Array)[i]
			if ship.hangar != null:
				ship.hangar.on_threat(fighters, warships)
			var complement: CarrierComplement = CarrierComplement.of(ship)
			if complement != null:
				complement.on_threat(fighters, warships)


## `ship` wants out (its brain asked, or the console): the exit is booked and its place handed to the brain, or none (it
## fights on). A carrier's fighters are called up first, and it goes when their `CarrierLeave` says so; at once when it was
## `under_way` already and lost its exit.
func withdraw(ship: CapitalShip, core: Object, under_way: bool = false) -> void:
	_drive_due.erase(ship)
	_runs_since.get_or_add(ship, SimClock.now())
	_bring_into_play(ship)
	var world: WorldFrame = get_parent() as WorldFrame
	var party: JumpParty = _party_of(ship)
	if party != null:
		party.call_out(ship, _rest())
		if not party.has(ship):
			_left_behind[ship] = true
		elif not party.opens(ship):
			call_up(ship)
			_asked[ship] = true  # it is sent in once its point is open
			return
	var way: Dictionary = _way_out(ship)
	var leave: CarrierLeave = null
	if StringName(way["via"]) != CapitalWithdraw.VIA_NONE:
		leave = call_up(ship)
		var why: StringName = leave.reason if under_way else leave.verdict(float(way["exit_s"]), bool(way["far"]))
		if why == CarrierLeave.WAITS:
			_asked[ship] = true
			return
		if StringName(way["via"]) == CapitalWithdraw.VIA_OWN_POINT and not _may_open(ship, world):
			_asked[ship] = true  # it runs on, and asks again
			_look_for_room(ship, world, core)
			return
		if party != null and party.opens(ship) and not party.may_open(ship, _rest(), why == CarrierLeave.SINKING):
			refused[ship] = JumpParty.WAITS
			_asked[ship] = true
			return
		if bool(way["far"]):
			leave.go_far(way["at"], CapitalWithdraw.approach_mps(), why)
		else:
			leave.go(why)
	_asked.erase(ship)
	_turns.erase(ship)
	withdraw_asks += 1
	var found: Dictionary = CapitalWithdraw.find_exit(ship, world, _jump_pool(), _on_through.bind(ship), leave, _on_lost.bind(ship))
	var via: StringName = found["via"]
	exits[via] = int(exits.get(via, 0)) + 1
	var at: UniversePos = found["at"]
	if at == null:
		call_off(ship)
		core.capital_set_exit(ship.get_instance_id(), 2, 0.0, 0.0, 0.0)
		if CapitalWithdraw.waits_for_drive(ship):
			_drive_due[ship] = true
		return
	_via[ship] = via
	_left_behind.erase(ship)
	if found.has("opened") and party != null:
		party.opened(ship, found["opened"], leave)
	if found.has("point"):
		_friendly[ship] = found["point"]
	core.capital_set_exit(ship.get_instance_id(), 3 if via == CapitalWithdraw.VIA_OWN_POINT else 1, at.x, at.y, at.z)


## `ships` leave together, now or once their brains call them out: they share the points that the largest of them open. Those that fade out,
## and one the player flies, go by themselves.
func leave_together(ships: Array[CapitalShip]) -> JumpParty:
	var made := JumpParty.new(ships.filter(func(s: CapitalShip) -> bool: return s.pilot == null and not CapitalData.fades(s.type_id)), _send_in, _shut_out)
	_parties.append(made)
	return made


func _party_of(ship: CapitalShip) -> JumpParty:
	for party: JumpParty in _parties:
		if party.has(ship):
			return party
	return null


# `ship` flies by its own brain again, no longer with the others.
func _leave_party(ship: CapitalShip) -> void:
	var party: JumpParty = _party_of(ship)
	if party != null:
		party.drop(ship)
		ship.release_helm()


# `ship` goes in at `point`, open now, beside its opener.
func _send_in(ship: CapitalShip, point: JumpVortex, until_s: float) -> void:
	var leave: CarrierLeave = call_up(ship)
	leave.go(CarrierLeave.FORMED)
	_asked.erase(ship)
	_turns.erase(ship)
	withdraw_asks += 1
	exits[CapitalWithdraw.VIA_FRIENDLY_POINT] = int(exits.get(CapitalWithdraw.VIA_FRIENDLY_POINT, 0)) + 1
	_via[ship] = CapitalWithdraw.VIA_FRIENDLY_POINT
	CapitalWithdraw.send(ship, point, CarrierJumps.attach(get_parent()), _on_through.bind(ship), leave, _on_lost.bind(ship), until_s)
	var at: UniversePos = (get_parent() as WorldFrame).to_universe(point.true_frame().origin)
	_core().capital_set_exit(ship.get_instance_id(), 1, at.x, at.y, at.z)


# `ship` would come too late to its `point`, whose close does not kill it: another one takes it, or it stays.
func _shut_out(ship: CapitalShip, point: JumpVortex) -> void:
	point.let_off(ship)
	CarrierJumps.attach(get_parent()).cancel_departure(ship)
	_on_lost(ship)


func _shares() -> Array[JumpShare]:
	var out: Array[JumpShare] = []
	for party: JumpParty in _parties:
		out.append_array(party.shares)
	return out


func _rest() -> Vector3:
	return (get_parent() as WorldFrame).rest_velocity()


# `ship`'s point has no room ahead of its bow. With nobody to run from it would lie there for good, so it turns to where there is room; with an
# enemy near it runs.
func _look_for_room(ship: CapitalShip, world: WorldFrame, core: Object) -> void:
	if refused[ship] in [CapitalRetreat.MOUTH_TAKEN, CapitalRetreat.WAY_TAKEN]:
		var way: Vector3 = CapitalRetreat.open_heading(ship, CapitalFlight.of(world).ships() if CapitalFlight.of(world) != null else _ships, _shares())
		if way != Vector3.ZERO:
			var to: UniversePos = world.to_universe(ship.global_position + way * LOOK_M)
			core.capital_set_exit(ship.get_instance_id(), 1, to.x, to.y, to.z)
			_turns[ship] = true
			return
	elif refused[ship] != CapitalRetreat.NOT_AWAY:
		return
	if _turns.erase(ship):
		core.capital_set_exit(ship.get_instance_id(), 0, 0.0, 0.0, 0.0)


# However far from the player, `ship` is a real body from now until it has left or stays: parked in the low-attention tier its body stands
# where it was parked while its row flies on, so its point would open there and nothing would ever cross the mouth.
func _bring_into_play(ship: CapitalShip) -> void:
	if not _brought.has(ship):
		_brought[ship] = ship.tier_exempt
		FleetWings.stay_real(ship)


func _let_park(ship: CapitalShip) -> void:
	if _brought.has(ship) and is_instance_valid(ship):
		ship.tier_exempt = _brought[ship]
	_brought.erase(ship)


# Whether `ship` may open its own point now; why not is kept for the readout.
func _may_open(ship: CapitalShip, world: WorldFrame) -> bool:
	var flight: CapitalFlight = CapitalFlight.of(world)
	var all: Array[CapitalShip] = flight.ships() if flight != null else _ships
	refused[ship] = CapitalRetreat.refusal(ship, all, world.rest_velocity(), true, _shares())
	if refused[ship] == CapitalRetreat.CLEAR and not _is_ordered_out(ship) \
			and SimClock.now() - float(_runs_since.get_or_add(ship, SimClock.now())) < CapitalRetreat.rule("run_first_s"):
		refused[ship] = CapitalRetreat.RUNS_FIRST
	return refused[ship] == CapitalRetreat.CLEAR


# Whether orders send `ship` out, not its captain.
func _is_ordered_out(ship: CapitalShip) -> bool:
	var raw: Array = _core().capital_brain_state(ship.get_instance_id())
	return raw.size() > 14 and bool(raw[14])


## `ship` wants to leave: its fighters form up beside it, or dock when nothing hostile is near. Returns how that stands
## (`CarrierLeave`: how many are close enough, `go`, `follow_point`), the same one until it has left or is called off.
func call_up(ship: CapitalShip) -> CarrierLeave:
	if not _leaves.has(ship):
		_leaves[ship] = CarrierLeave.new(ship)
		(_leaves[ship] as CarrierLeave).crossed.connect(_on_crossed.bind(ship))
	var leave: CarrierLeave = _leaves[ship]
	leave.call_up(CarrierLeave.hostiles_near(ship))
	return leave


## `ship` stays: its fighters are under the orders they had.
func call_off(ship: CapitalShip) -> void:
	_asked.erase(ship)
	_turns.erase(ship)
	refused.erase(ship)
	_friendly.erase(ship)
	_let_park(ship)
	var leave: CarrierLeave = _leaves.get(ship)
	_leaves.erase(ship)
	if leave != null and is_instance_valid(ship):
		leave.cancel()


## `ship` no longer withdraws: whatever it had booked is called off, and it asks again if it still wants out. False, and nothing changed,
## when it cannot turn back: its own point is open ahead of it, it is in a funnel, or it fades out.
func stay(ship: CapitalShip) -> bool:
	var core: Object = _core()
	var transits: VortexTransits = VortexTransits.of(get_parent())
	var in_play: bool = ship.is_visible_in_tree()
	var fades: PhaseTransit = PhaseTransit.of(get_parent())
	if core == null or (in_play and _via.get(ship, &"") == CapitalWithdraw.VIA_OWN_POINT) or (transits != null and transits.is_passing(ship)):
		return false
	if fades != null and not fades.call_off(ship):
		return false
	if _via.has(ship):
		CarrierJumps.attach(get_parent()).cancel_departure(ship)
		for node: Node in get_tree().get_nodes_in_group(Jumpgate.GROUP):
			var gate := node as Jumpgate
			if gate != null and gate.traffic != null and gate.traffic.ticket_of(ship) != null:
				gate.traffic.cancel(ship)
	_via.erase(ship)
	_drive_due.erase(ship)
	_left_behind.erase(ship)
	_leave_party(ship)
	call_off(ship)
	_give_up_retreat(ship, core)
	core.capital_set_exit(ship.get_instance_id(), 0, 0.0, 0.0, 0.0)
	return true


## How `ship`'s fighters stand as it leaves, or null.
func leave_of(ship: CapitalShip) -> CarrierLeave:
	return _leaves.get(ship)


# The carriers on their way out: each waiting one goes once its fighters are ready or its time runs out; a dead one leads nobody.
func _step_leaves(core: Object) -> void:
	for ship: Variant in _leaves.keys():
		if not is_instance_valid(ship):
			_leaves.erase(ship)
			_asked.erase(ship)
			_friendly.erase(ship)
			_brought.erase(ship)
		elif (ship as CapitalShip).is_hulk() or JumpCapability.is_destroyed(ship as Node):
			call_off(ship as CapitalShip)
		elif _asked.has(ship):
			withdraw(ship as CapitalShip, core)
		else:
			(_leaves[ship] as CarrierLeave).step()
			_steer_in(ship as CapitalShip, core)


# A ship that found no way out looks for one again once its own drive is ready: its brain asks if it still wants to leave.
func _ask_again(core: Object) -> void:
	for ship: Variant in _drive_due.keys():
		if not is_instance_valid(ship):
			_drive_due.erase(ship)
		elif (ship as CapitalShip).jump_drive.is_ready(SimClock.now()):
			_drive_due.erase(ship)
			core.capital_set_exit((ship as CapitalShip).get_instance_id(), 0, 0.0, 0.0, 0.0)
	for ship: Variant in _left_behind.keys():
		if not is_instance_valid(ship):
			_left_behind.erase(ship)
		elif not _via.has(ship) and not _asked.has(ship) and StringName(_way_out(ship as CapitalShip)["via"]) != CapitalWithdraw.VIA_NONE:
			core.capital_set_exit((ship as CapitalShip).get_instance_id(), 0, 0.0, 0.0, 0.0)


# `ship` on its way to a friendly ship's point gets into line with it as it flies.
func _steer_in(ship: CapitalShip, core: Object) -> void:
	var point: Variant = _friendly.get(ship)
	if point == null:
		return
	if not is_instance_valid(point) or not (point as JumpVortex).is_active() or VortexTransits.for_node(self).is_passing(ship):
		_friendly.erase(ship)
		return
	var at: UniversePos = (get_parent() as WorldFrame).to_universe(CapitalWithdraw.way_in(ship, point as JumpVortex))
	core.capital_set_exit(ship.get_instance_id(), 1, at.x, at.y, at.z)


# The point `ship` was to leave through is gone first, open yet or not: its opener was destroyed, disabled or strayed, or went
# through too long before it. It takes another way out, or fights on.
func _on_lost(ship: CapitalShip) -> void:
	if not is_instance_valid(ship) or not _via.has(ship) or ship.is_hulk() or _core() == null:
		return
	_via.erase(ship)
	_friendly.erase(ship)
	exits_lost += 1
	if _party_of(ship) != null:
		_party_of(ship).missed(ship)
	withdraw(ship, _core(), true)


func _on_crossed(craft: Ship, went: bool, ship: CapitalShip) -> void:
	craft_followed += 1 if went else 0
	craft_left += 0 if went else 1
	if went and is_instance_valid(ship):
		CarrierReturn.take_in(ship, craft)


# Through its exit: it leaves play (a mission sees it go).
func _on_through(_body: Node, ship: CapitalShip) -> void:
	if not is_instance_valid(ship):
		return
	gone += 1
	_leaves.erase(ship)
	_friendly.erase(ship)
	var via: StringName = _via.get(ship, &"")
	withdrew.emit(ship, via)
	CarrierReturn.close_bays(ship)
	_let_park(ship)
	ship.leave_play()


## Whether `ship`, on its way out, still wants to leave: no once its brain wanted to (`did[0]`) and does no more (an order taken back).
func wants_out(ship: CapitalShip, did: Array[bool]) -> bool:
	var leaves: bool = brain_state(ship).get("state", &"") == &"withdraw"
	did[0] = did[0] or leaves
	return leaves or not did[0]


# `ship` is whole again: the withdrawal its damage began is over.
func _on_repaired(ship: CapitalShip) -> void:
	var core: Object = _core()
	if core != null and is_instance_valid(ship):
		_give_up_retreat(ship, core)


# `ship` no longer runs: its captain judges the fight afresh, and a later run starts from the beginning.
func _give_up_retreat(ship: CapitalShip, core: Object) -> void:
	core.capital_repaired(ship.get_instance_id())
	retreat.forget(ship)
	_runs_since.erase(ship)


# The ship an escort screens (0: none): set by a mission or the console as `capital_charge` meta, a body id.
func _charge_of(ship: CapitalShip) -> int:
	return int(ship.get_meta(&"capital_charge", 0))


func _tune(core: Object) -> void:
	var sim: SimCore = SimCore.for_tree(get_tree())
	if sim != null:
		_hostility.refresh_with(int(sim.core.factions().size()), core.capital_set_hostility, sim)
	if _tuned_core == core:
		return
	_tuned_core = core
	core.capital_set_tuning(CapitalBrainSpec.tuning())


# How `ship` would leave. The jump points are made for the first ship that asks: most fights never need them.
func _way_out(ship: CapitalShip) -> Dictionary:
	return CapitalWithdraw.way_out(ship, get_parent() as WorldFrame, _jump_pool())


func _jump_pool() -> JumpPointPool:
	if _pool == null or not is_instance_valid(_pool):
		_pool = JumpPointPool.new()
		_pool.name = "CapitalWithdrawPoints"
		_pool.world = get_parent() as WorldFrame
		get_parent().add_child(_pool)
		_pool.prepare()
	return _pool


func _core() -> Object:
	var sim: SimCore = SimCore.for_tree(get_tree()) if is_inside_tree() else null
	return sim.core if sim != null else null
