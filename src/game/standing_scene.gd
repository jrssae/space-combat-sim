class_name StandingScene
extends RefCounted
## The ships round the player as `PlayerStanding` asks for them: who is armed, who is a civilian, who flies with him, who may be in a
## fight and who may call him for help. It reads the scene and changes nothing.

var services: GameServices = null

var _standing: PlayerStanding = null


func _init(standing: PlayerStanding) -> void:
	_standing = standing
	services = standing.services


## The armed ships in play but his own, civilians and wrecks left out.
func warships() -> Array[Targetable]:
	var out: Array[Targetable] = []
	for node: Node in services.world.get_tree().get_nodes_in_group(CapitalShip.GROUP):
		var cap := node as CapitalShip
		if cap != null and cap != services.ship.flown_body() and not cap.civilian and FleetGroup.is_in_play(cap) and not cap.is_tier_parked():
			out.append(cap.targetable)
	if services.ships != null:
		for c: Combatant in services.ships.alive():
			if is_instance_valid(c.ship) and c.ship.visible and not c.ship.hulk and c.targetable.role == Targetable.Role.SHIP \
					and not c.damageable.hull.destroyed:
				out.append(c.targetable)
	return out


## Whoever may be shooting at a civilian: the armed ships in play, near or far.
func hunters() -> Array[Targetable]:
	var out: Array[Targetable] = []
	for node: Node in services.world.get_tree().get_nodes_in_group(CapitalShip.GROUP):
		var cap := node as CapitalShip
		if cap != null and not cap.civilian and FleetGroup.is_in_play(cap) and not cap.is_hulk():
			out.append(cap.targetable)
	if services.ships != null:
		for c: Combatant in services.ships.alive():
			if is_instance_valid(c.ship) and c != services.combatant and not c.ship.hulk and c.targetable.role == Targetable.Role.SHIP:
				out.append(c.targetable)
	return out


## The civilian ships in play but his own, near or far.
func civilians() -> Array[Targetable]:
	var out: Array[Targetable] = []
	for node: Node in services.world.get_tree().get_nodes_in_group(CapitalShip.GROUP):
		var cap := node as CapitalShip
		if cap != null and cap != services.ship.flown_body() and cap.civilian and FleetGroup.is_in_play(cap) and not cap.is_hulk():
			out.append(cap.targetable)
	if services.ships != null:
		for c: Combatant in services.ships.alive():
			if is_instance_valid(c.ship) and c != services.combatant and not c.ship.hulk and not c.ship.inside_station \
					and c.targetable.role == Targetable.Role.CIVILIAN and not c.damageable.hull.destroyed:
				out.append(c.targetable)
	return out


## The ships that may be in a fight, but for those that fly with him: the warships, Babylon 5 for its own people while it is
## under attack, and for raiders their prey.
func parties() -> Array[StandingFights.Party]:
	var markers: Array[Targetable] = warships()
	var people: StringName = _standing.kin()
	var station: Station = _standing.babylon()
	if station != null and station.targetable.faction == people and FreeFlightEvents.station_attacked(services):
		markers.append(station.targetable)
	if people == Factions.RAIDERS:
		markers.append_array(civilians())
	var with_him: Dictionary[Object, bool] = company()
	var at: Vector3 = services.ship.global_position
	var selected: int = services.ship.targeting.selected_id()
	var free: bool = not services.controls_locked()  # nobody calls him while he is docking or launching
	var out: Array[StandingFights.Party] = []
	for marker: Targetable in markers:
		if _flies_with_him(marker, with_him):
			continue
		var where: Vector3 = TierDirector.flying_position(marker.get_parent() as Node3D) if marker.role == Targetable.Role.CIVILIAN \
				else marker.global_position
		var away: float = where.distance_to(at)
		var near_m: float = _standing.rule.number("interfere_m") + (marker.get_bounding_radius() if marker.station else 0.0)
		out.append(StandingFights.Party.new(marker, marker.faction_seen_by(_standing.own_side()), where,
				free and (away <= near_m or (marker.get_instance_id() == selected and away <= _standing.trigger.reach_m))))
	return out


static func _flies_with_him(marker: Targetable, company: Dictionary[Object, bool]) -> bool:
	var body: Node = marker.get_parent()
	return company.keys().any(func(each: Object) -> bool: return each == body or (each is Combatant and (each as Combatant).ship == body))


## Combatant or CapitalShip that flies with him: his wing, while his people have not turned on him, and what his carrier has out.
func company() -> Dictionary[Object, bool]:
	var now: Dictionary[Object, bool] = {}
	if not _standing.is_renegade() and services.wings != null and services.wings.player_wing() != null \
			and services.wings.player_wing().leader == services.combatant:
		for member: Combatant in services.wings.player_wing().members():
			now[member] = true
	var seat := services.ship as FlownCapital
	if seat != null and is_instance_valid(seat.capital):
		if seat.capital.hangar != null:
			for entry: Dictionary in seat.capital.hangar.craft_out():
				now[entry["combatant"]] = true
		if WarshipRacks.of(seat.capital) != null:
			for hull: CapitalShip in WarshipRacks.of(seat.capital).craft_out():
				now[hull] = true
	return now


## What `company` knows the ship of `marker` by.
func flyer_of(marker: Targetable) -> Object:
	var body: Node = marker.get_parent()
	return services.ships.combatant_of(body) if body is Ship else body as Object


## The civilian ships in his hearing that may call for help: not one he has just hit himself (`struck_s`: ship -> when), nor one that is
## stopped and has called already.
func in_hearing(struck_s: Dictionary[int, float], since_s: float) -> Array[StandingMaydays.Civilian]:
	var now_s: float = SimClock.now()
	var own: StringName = _standing.own_side()
	var at: Vector3 = services.ship.global_position
	var heard_m: float = _standing.rule.number("mayday_heard_m")
	var reach_m: float = _standing.rule.number("fight_range_m")
	var armed: Array[SideShips] = []
	for each: Targetable in hunters():
		SideShips.of(armed, each.faction).add(0, TierDirector.flying_position(each.get_parent() as Node3D))
	var foes: Dictionary[StringName, Array] = {}
	var heard: Array[StandingMaydays.Civilian] = []
	for marker: Targetable in civilians():
		var body := marker.get_parent() as Node3D
		var where: Vector3 = TierDirector.flying_position(body)
		var id: int = marker.get_instance_id()
		if where.distance_to(at) > heard_m or Factions.is_hostile(own, marker.faction) or StoppedShips.cannot_move(body):
			continue
		var hunted: bool = now_s - float(struck_s.get(id, -INF)) > since_s \
				and SideShips.enemy_near(armed, foes, marker.faction, where, reach_m)
		heard.append(StandingMaydays.Civilian.new(marker, id, marker.get_hull_fraction(), hunted))
	return heard


## Who speaks for the ship of `marker` on the radio.
static func speaker_of(marker: Targetable) -> StringName:
	return StringName("standing_%s" % marker.display_name.to_snake_case())


## What is true of the ship of `marker` of what a radio line may claim (`StandingCalls.FACTS`).
static func facts_of(marker: Targetable) -> PackedStringArray:
	var out := PackedStringArray()
	var body: Node = marker.get_parent()
	if SimCore.is_harmless(body.get_instance_id()):
		out.append("unarmed")
	if marker.get_hull_fraction() < StandingCalls.WEAK_BELOW:
		out.append("weak")
	if not StoppedShips.cannot_move(body):
		out.append("moving")
	return out


## How far his weapons reach, m.
static func reach_of(ship: Ship) -> float:
	var out: float = 0.0
	var specs: Array[WeaponSpec] = []
	var seat := ship as FlownCapital
	if seat == null:
		if ship.spec != null and ship.spec.weapon != null:
			specs.append(ship.spec.weapon)
	else:
		for m: Dictionary in CapitalGunMounts.of_hardpoints(seat.capital.hardpoints(), seat.capital.type_id) \
				+ BeamMounts.of_hardpoints(seat.capital.hardpoints(), seat.capital.type_id):
			specs.append(m["spec"] as WeaponSpec)
	for spec: WeaponSpec in specs:
		out = maxf(out, maxf(spec.beam_range_m, spec.aim_speed_mps() * spec.aim_lifetime_s() if spec.warhead == 0 else 0.0))
	return out
