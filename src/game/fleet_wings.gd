class_name FleetWings
extends RefCounted
## A fleet's small craft that no carrier holds: its ships of the pool, their side, marks, pilots and wings, and their way out when
## the fleet leaves. Used by `FleetSpawner`.

const LEAVE_MPS: float = 200.0
## How far from its place by the lead warship a wing goes after a hostile, m.
const ESCORT_M: float = 8000.0
## Which wing a craft of a fleet flies in.
const WING_META: StringName = &"fleet_wing"

var services: GameServices = null

var _promised: Dictionary[FleetGroup, Dictionary] = {}  # its wings still to come, by number -> true: each has its ships promised
var _cradles: Array[CarrierComplement] = []  # whose fighters are promised too, until they are aboard


func _init(p_services: GameServices) -> void:
	services = p_services


## Builds the pool's ships for the group's wings and cradles now, on top of what other waiting fleets were promised.
func reserve(group: FleetGroup) -> void:
	_promised[group] = {}
	for w: int in (group.fleet["wings"] as Array).size():
		_promised[group][w] = true
	for ship: CapitalShip in group.capitals:
		var complement: CarrierComplement = CarrierComplement.of(ship)
		if complement != null and complement.enabled:
			_cradles.append(complement)
		if WarshipRacks.of(ship) != null:
			WarshipRacks.of(ship).prepare()
	var wanted: Dictionary[StringName, int] = {}
	for other: FleetGroup in _promised:
		for w: int in _promised[other]:
			var wing: Dictionary = other.fleet["wings"][w]
			wanted[wing["type"]] = wanted.get(wing["type"], 0) + int(wing["count"])
	_cradles = _cradles.filter(func(c: Variant) -> bool: return is_instance_valid(c) and (c as CarrierComplement).is_expected())
	for complement: CarrierComplement in _cradles:
		wanted[complement.type()] = wanted.get(complement.type(), 0) + complement.places()
	for type: StringName in wanted:
		services.ensure_free(type, wanted[type])


## What `group` was promised and has not taken is free for others.
func forgo(group: FleetGroup) -> void:
	_promised.erase(group)
	for ship: CapitalShip in group.hulls():
		_cradles.erase(CarrierComplement.of(ship))


## The `w`th wing's ships out of the pool, each where `where` puts the `k`th, for the group's side.
func take(group: FleetGroup, w: int, where: Callable, velocity: Vector3) -> Array[Combatant]:
	var out: Array[Combatant] = []
	var wing: Dictionary = group.fleet["wings"][w]
	var type: StringName = wing["type"]
	var ships: ShipPool = services.ships
	for k: int in int(wing["count"]):
		var xform: Transform3D = where.call(k)
		var fighter: bool = HangarCraft.is_fighter(type)
		var label: String = ships.next_name(HangarRules.callsign(group.faction, w)) if fighter \
				else ships.name_for(type, hash([services.scenario_seed, group.label, "wing", w, k]))
		var at: UniversePos = services.world.to_universe(xform.origin)
		var made: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": ShipCatalog.entry_text(type, "ai_profile")}, at,
				hash([label, services.scenario_seed]))
		var c: Combatant = ships.acquire(label, at, xform.basis, velocity, made["brain"] as PilotBrain, type) if bool(made["ok"]) else null
		if c == null:
			push_warning("FleetSpawner: no %s for %s (%s)" % [type, group.label, made["error"] if not bool(made["ok"]) else "pool empty"])
			continue
		_give_side(c, group.faction)
		if not fighter or _leads(k):
			_stay_with(group, made["brain"] as AiPilot, FleetData.wing_places(wing)[k])
		out.append(c)
		group.craft[c] = c.driver.brain
	if _promised.has(group):
		_promised[group].erase(w)
		if _promised[group].is_empty():
			_promised.erase(group)
	return out


# Whether the `k`th fighter of a line leads one of its wings.
static func _leads(k: int) -> bool:
	return k % (Wing.DEFAULT_SIZE + 1) == 0


# A freighter keeps its `place` by the fleet's lead warship, and a wing's leader goes no further than `ESCORT_M` from it: neither
# drifts on alone into the enemy.
static func _stay_with(group: FleetGroup, pilot: AiPilot, place: Vector3) -> void:
	if pilot != null and not group.capitals.is_empty() and is_instance_valid(group.capitals[0]):
		BehaviourGuard.attach(pilot, null, group.capitals[0].targetable.display_name, place - group.places[0], ESCORT_M)


# A pooled ship flies for `faction`, and shows it as a ship built for that side does: its marks and what its transponder says.
static func _give_side(c: Combatant, faction: StringName) -> void:
	if c.faction == faction:
		return
	HangarCraft.give_faction(c, faction)
	c.targetable.disguise_as(Factions.table().transponder(faction))
	var section: Dictionary = MeshAssets.livery_section(c.ship.spec.asset_id)
	if not section.is_empty():
		c.ship.set_livery(Livery.for_wing("", 0, section).with_faction(Factions.table(), faction, section))


## The fighters fly as wings of four; the player's own wing keeps its name.
func form(group: FleetGroup, ships: Array[Combatant]) -> void:
	for k: int in ships.size():
		if WingBriefing.pilot_of(ships[k]) == null or ShipCatalog.is_civilian(services.ships.type_of(ships[k])):
			continue
		if _leads(k):
			var n: int = 0
			while services.wings.wing_named(_wing_name(group, n)) != null \
					or [Wing.DEFAULT_NAME, services.wings.player_wing_name].has(_wing_name(group, n)):
				n += 1
			ships[k].set_meta(WING_META, _wing_name(group, n))
		else:
			ships[k].set_meta(WING_META, ships[k - 1].get_meta(WING_META))
		services.wings.join(str(ships[k].get_meta(WING_META)), ships[k])


func _wing_name(group: FleetGroup, n: int) -> String:
	return HangarRules.callsign(group.faction, n).to_upper()


## Each loose ship of a leaving fleet goes into the nearest point its warships opened that has room and time for it, on a lane of its own; with
## none left to open, else through the gate.
func send_out(group: FleetGroup) -> void:
	var gate: Jumpgate = _gate()
	var rest: Vector3 = services.world.rest_velocity()
	var carriers: CarrierJumps = CarrierJumps.attach(services.world)
	var together: Array[Node3D] = []
	var calls: Array = []
	for c: Combatant in group.live_craft():
		var pilot: AiPilot = WingBriefing.pilot_of(c)
		if group.sent.has(c) or pilot == null:
			continue
		stay_real(c.ship)  # first: a far one's body stands where it was parked, too far off for any point
		var way: Array = group.party.way_for(c, rest) if group.party != null else []
		if way.is_empty() and (gate == null or group.party != null and group.party.opens_more()):
			continue
		pilot.context.objective_name = ""
		pilot.context.guard_name = ""
		if not way.is_empty() and not (way[0] as JumpShare).is_open():
			(way[0] as JumpShare).gather(c)
			continue
		group.sent[c] = true
		pilot.context.clear_wing()
		var gone: Callable = func(_body: Node3D) -> void: services.ships.release(c)
		if not way.is_empty():
			var share: JumpShare = way[0]
			var from: Vector3 = share.frame().affine_inverse() * c.ship.global_position
			BehaviourFollowPath.attach(pilot, PointRoute.into(share.point, services.world, Jumpgate.AI_RUN_IN_MPS, way[1], from))
			carriers.send_through_point(c.ship, share.point, func(body: Node3D) -> void:
				share.is_done(c)
				gone.call(body), {"until_s": SimClock.now() + share.latest_s(), "on_stay": func(_body: Node3D) -> void:
					share.is_done(c)
					group.sent.erase(c)})
		else:
			BehaviourFollowPath.attach(pilot, gate.departure_route(services.world, LEAVE_MPS))
			together.append(c.ship)
			calls.append({"on_through": gone})
	if not together.is_empty():
		gate.traffic.ask_departure(together, Callable(), {"per_ship": calls}, "fleet %s" % group.label)


## Makes `body` a real body again, and keeps it one however far from the player: a ship simulated as a far one flies no way out.
static func stay_real(body: RigidBody3D) -> void:
	body.set(&"tier_exempt", true)
	if TierDirector.current() != null:
		TierDirector.current().promote_body(body.get_instance_id())


func _gate() -> Jumpgate:
	return services.gates.gate() if services.gates != null else null
