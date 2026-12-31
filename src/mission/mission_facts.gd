class_name MissionFacts
extends RefCounted
## Numbers the game keeps about a mission's run for its script (M8 D79): counted from the scene's own signals and written into
## the `MissionWorld` each tick, where `TriggerSpec.fact` and `MissionApi.fact` read them. `MissionStage` owns it.

## Gate jumps the player flew; bolts raiders landed on anything; Starfuries (the player apart), civilians and nav buoys
## destroyed; buoys the player's own ship ran into, however lightly; times the player switched between the cockpit and the chase
## view; raider capitals destroyed, and those a raid brought that are in play now (`MissionStage` counts them); Control's docking
## offers; the player's repairs; tour stops shown; the player's hull, 0 to 1. The player's state, each 1 or 0 (M8-T33's
## play-test): auto-track holds the nose on a target; the view is the cockpit's; the targeted gate takes a jump request now; a
## hostile carrier is leaving by a jump point of its own. And how far the player is from that carrier or its point, whichever is
## nearer, m (`FAR_M` with none).
const NAMES: Array[StringName] = [&"gate_jumps", &"hostile_hits", &"starfuries_lost", &"civilians_lost", &"buoys_lost", &"buoys_struck",
		&"view_switches", &"capitals_destroyed", &"capitals_in_play", &"dock_offers", &"repairs", &"tour_stops", &"player_hull", &"auto_track",
		&"cockpit_view", &"gate_offer", &"carrier_leaving", &"carrier_point_m"]
## The facts read from the scene each tick instead of counted.
const READ: Array[StringName] = [&"player_hull", &"capitals_in_play", &"auto_track", &"cockpit_view", &"gate_offer",
		&"carrier_leaving", &"carrier_point_m"]
const FAR_M: float = 1.0e9

var services: GameServices = null
var counts: Dictionary = {}  # StringName -> int
var _jumps_before: int = 0
var _carriers: CarrierJumps = null
var _view: int = -1
# The point a carrier left by, watched until it has closed.
var _point: JumpVortex = null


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
	var rams: RamResolver = RamResolver.current()
	if rams != null:
		rams.prop_touched.connect(_on_prop_touched)
	services.director.capital_destroyed.connect(_on_capital_lost)
	_carriers = CarrierJumps.attach(services.world)
	if _carriers != null:
		_carriers.carrier_disabled.connect(_on_capital_lost)  # a raid's carrier left a hulk is a kill
	if services.camera_rig != null:
		_view = services.camera_rig.mode
		services.camera_rig.mode_changed.connect(_on_view)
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
	var leaving_m: float = _carrier_leaving_m()
	snapshot.set_fact(&"carrier_leaving", 1.0 if leaving_m < FAR_M else 0.0)
	snapshot.set_fact(&"carrier_point_m", leaving_m)
	snapshot.set_fact(&"gate_offer", 1.0 if flying and services.gates != null and services.gates.can_request_jump() else 0.0)


# How far the player is from a hostile carrier about to open its point out, or in it, or from that point until it has closed.
func _carrier_leaving_m() -> float:
	if _carriers == null or not is_instance_valid(_carriers) or services.ship == null:
		return FAR_M
	var here: Vector3 = services.ship.global_position
	var out: float = FAR_M
	for run: CarrierRun in _carriers.runs():
		if not run.is_leaving_by_point() or Factions.relation(services.combatant.faction, run.faction) != Factions.Relation.HOSTILE:
			continue
		out = minf(out, here.distance_to(run.carrier.global_position))
		if run.departure != null:
			_point = run.departure
	if _point != null and (not is_instance_valid(_point) or not _point.is_active() or _point.timing.collapsed or _point.timing.is_doomed()):
		_point = null
	return minf(out, here.distance_to(_point.global_position)) if _point != null else out


func _on_view(mode: CameraRig.Mode) -> void:
	if mode == CameraRig.Mode.CINEMATIC or mode == _view:
		return
	if _view >= 0 and _view != CameraRig.Mode.CINEMATIC:
		counts[&"view_switches"] += 1
	_view = mode


func _on_prop_touched(body_id: int, prop_id: int) -> void:
	if services.ship != null and body_id == services.ship.flown_body().get_instance_id() and instance_from_id(prop_id) is NavBuoy:
		counts[&"buoys_struck"] += 1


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
