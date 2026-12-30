class_name MissionFacts
extends RefCounted
## Numbers the game keeps about a mission's run for its script (M8 D79): counted from the scene's own signals and written into
## the `MissionWorld` each tick, where `TriggerSpec.fact` and `MissionApi.fact` read them. `MissionStage` owns it.

## Gate jumps the player flew; bolts raiders landed on anything; Starfuries (the player apart), civilians and nav buoys
## destroyed; raider capitals destroyed, and those a raid brought that are in play now (`MissionStage` counts them); Control's
## docking offers; the player's repairs; tour stops shown; the player's hull, 0 to 1. The player's state, each 1 or 0 (M8-T33's
## play-test): auto-track holds the nose on a target; the view is the cockpit's; the targeted gate takes a jump request now.
const NAMES: Array[StringName] = [&"gate_jumps", &"hostile_hits", &"starfuries_lost", &"civilians_lost", &"buoys_lost",
		&"capitals_destroyed", &"capitals_in_play", &"dock_offers", &"repairs", &"tour_stops", &"player_hull", &"auto_track",
		&"cockpit_view", &"gate_offer"]
## The facts read from the scene each tick instead of counted.
const READ: Array[StringName] = [&"player_hull", &"capitals_in_play", &"auto_track", &"cockpit_view", &"gate_offer"]

var services: GameServices = null
var counts: Dictionary = {}  # StringName -> int
var _jumps_before: int = 0
var _carriers: CarrierJumps = null


func setup(p_services: GameServices) -> void:
	services = p_services
	for fact: StringName in NAMES:
		if not READ.has(fact):
			counts[fact] = 0
	_jumps_before = services.gates.jump.completed if services.gates != null else 0
	services.hits.hit_resolved.connect(_on_hit)
	services.director.ship_destroyed.connect(_on_ship_destroyed)
	if services.stopped_ships != null:
		services.stopped_ships.ship_lost.connect(_on_ship_lost)
	services.director.buoy_destroyed.connect(func(_buoy: NavBuoy, _info: HitInfo) -> void: counts[&"buoys_lost"] += 1)
	services.director.capital_destroyed.connect(_on_capital_lost)
	_carriers = CarrierJumps.attach(services.world)
	if _carriers != null:
		_carriers.carrier_disabled.connect(_on_capital_lost)  # a raid's carrier left a hulk is a kill
	if services.docking != null:
		services.docking.dock_offered.connect(func() -> void: counts[&"dock_offers"] += 1)
		services.docking.player_relaunched.connect(func() -> void: counts[&"repairs"] += 1)
	if services.tours != null:
		services.tours.point_started.connect(func(_point: String, _caption: String) -> void: counts[&"tour_stops"] += 1)


# A capital destroyed (`info` its killing hit), or a raid's carrier left a hulk. The hulk was the kill: its wreck shot apart
# later is no second one. Asked of the raids each time, so a wreck taken away and its hull flown again counts as any other.
func _on_capital_lost(capital: CapitalBody, info: HitInfo = null) -> void:
	if info != null and _carriers != null and is_instance_valid(_carriers) and _carriers.is_wreck(capital):
		return
	counts[&"capitals_destroyed"] += 1


## The number counted so far of `fact` (one of `NAMES` that is counted, not read).
func count_of(fact: StringName) -> int:
	if fact == &"gate_jumps" and services.gates != null:
		return services.gates.jump.completed - _jumps_before
	return int(counts.get(fact, 0))


## Has `fact` count on from `count` (a restart from a checkpoint).
func set_count(fact: StringName, count: int) -> void:
	if not counts.has(fact):
		return
	counts[fact] = count
	if fact == &"gate_jumps" and services.gates != null:
		_jumps_before = services.gates.jump.completed - count


## Writes this tick's numbers into `snapshot`.
func refresh(snapshot: MissionWorld) -> void:
	if services == null or not is_instance_valid(services):
		return
	if services.gates != null:
		counts[&"gate_jumps"] = services.gates.jump.completed - _jumps_before
	for fact: StringName in counts:
		snapshot.set_fact(fact, float(counts[fact]))
	var hull: float = services.combatant.damageable.hull.fraction() if services.player_alive and services.combatant != null else 0.0
	snapshot.set_fact(&"player_hull", hull)
	var flying: bool = services.player_alive and services.ship != null
	snapshot.set_fact(&"auto_track", 1.0 if flying and services.ship.get_flight_output().tracking else 0.0)
	snapshot.set_fact(&"cockpit_view", 1.0 if services.camera_rig != null and services.camera_rig.mode == CameraRig.Mode.COCKPIT else 0.0)
	snapshot.set_fact(&"gate_offer", 1.0 if flying and services.gates != null and services.gates.can_request_jump() else 0.0)


func _on_hit(info: HitInfo) -> void:
	if info.cause == HitInfo.CAUSE_BOLT and info.faction == Factions.RAIDERS:
		counts[&"hostile_hits"] += 1


# A civilian ship left stopped among raiders counts as a destroyed one.
func _on_ship_lost(body: Node3D) -> void:
	if body is Ship:
		counts[&"civilians_lost"] += 1


func _on_ship_destroyed(combatant: Combatant, _info: HitInfo) -> void:
	if combatant == services.combatant:
		return
	if combatant.civilian:
		if services.stopped_ships != null and services.stopped_ships.is_lost(combatant.ship):
			return  # counted when raiders had held it too long
		counts[&"civilians_lost"] += 1
	elif services.ships.type_of(combatant) == ShipPool.ALLY_TYPE:
		counts[&"starfuries_lost"] += 1
