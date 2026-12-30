class_name WingChange
extends RefCounted
## What the wings do when the player changes ship or livery in flight. A livery of another wing is another wing to lead: the
## one left keeps its name and paint and goes to defend the station, the one picked forms up on the player, or is led alone
## until it launches. With the unaffiliated paint the player leaves its wing for none. A hull that would come down on the wing sends it home first;
## once the player leads that wing again, Babylon 5 is asked to launch it, as the player's own order does.

## The station defense patrol: a ring this far out from the docking bay's mouth, flown at this speed.
const PATROL_RADIUS_M: float = 2500.0
const PATROL_MPS: float = 120.0
## How long a wing with no station to defend waits where it is: longer than any run.
const HOLD_S: float = 1.0e9


## The player, who flew `old`, now flies `next` (the same ship for a change of paint only); `was_alone`: it led no wing;
## `was_unaffiliated`: by its own choice of paint.
static func follow(services: GameServices, old: Combatant, next: Combatant, was_alone: bool, was_unaffiliated: bool) -> void:
	_follow(services, old, next, was_alone, was_unaffiliated)
	_call_out(services)


# The wing the player leads now launches again if a bigger hull sent it home: those that went, under their callsigns, to form up on the
# player. Control answers as to the player's order; one it cannot launch now stays home for the next change or the player's word.
static func _call_out(services: GameServices) -> void:
	var wings: WingDirector = services.wings
	var mine: Wing = wings.player_wing()
	if mine == null or mine.leader != services.combatant or not wings.sent_home.has(mine.name.to_lower()) or services.station_commands == null \
			or (services.standing != null and services.standing.station_hostile()):
		return
	mine.order = AiContext.Order.FORM_ON_ME
	services.station_commands.run(&"launch", mine.name, wings.sent_home[mine.name.to_lower()]["names"])


static func _follow(services: GameServices, old: Combatant, next: Combatant, was_alone: bool, was_unaffiliated: bool) -> void:
	var wings: WingDirector = services.wings
	var type: StringName = services.player_type()
	if not ShipCatalog.is_wing_hull(type):
		if not was_alone:
			wings.release_player(old)
		return
	if FreeFlightLivery.unaffiliated(type):
		_leave(services, old, was_alone)
		return
	var picked: String = FreeFlightLivery.wing_name(type)
	if picked.is_empty():
		picked = wings.player_wing_name
	if was_alone and old == next and not was_unaffiliated:
		wings.player_wing_name = picked  # a pilot on its own in a wing hull stays so
		return
	var left: Wing = null
	if was_alone:
		left = wings.take_left_wing()
	else:
		for wing: Wing in wings.wings:
			if wing.leader == old and not wing.of_carrier:
				left = wing
				break
	var other: bool = left != null and left.name.to_lower() != picked.to_lower()
	if not was_alone:
		if not other:
			for wing: Wing in wings.wings:
				if wing.leader == old:
					wing.leader = next
			wings.player_wing_name = picked
			return
		wings.release_player(old)
		left = wings.take_left_wing()
	wings.player_wing_name = picked
	if other and left != null:  # an empty one is dropped as the player leaves it
		_defend(services, left)
	_take(services, picked, next)


# The player joins no wing: the one it led, or left for a hull with none, goes to defend the station.
static func _leave(services: GameServices, old: Combatant, was_alone: bool) -> void:
	var wings: WingDirector = services.wings
	if not was_alone:
		wings.release_player(old)
	wings.player_flies_alone = true
	var left: Wing = wings.take_left_wing()
	if left != null:
		_defend(services, left)


# `wing` flies under its own lead now: it patrols by the station and engages at will, or holds its place with no station.
static func _defend(services: GameServices, wing: Wing) -> void:
	services.wings.refresh(wing)
	if not services.wings.leader_alive(wing):
		return  # nobody is left to send
	wing.order = AiContext.Order.ENGAGE_AT_WILL
	var route := Route.new()
	route.name = "DEFENSE"
	route.pace = Route.PACE_NONE
	route.loop = true
	route.yield_to_attack = true
	route.cruise_mps = PATROL_MPS
	var station: Station = services.launches.station() if services.launches != null else null
	if station == null:
		route.add(services.world.to_universe(wing.leader.ship.global_position), &"", HOLD_S)
	else:
		var docking: DockingDirector = services.docking
		var mouth: Vector3 = docking.plan.mouth if docking != null and docking.lane.ready_plan().is_empty() else Vector3.ZERO
		for side: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.LEFT, Vector3.DOWN]:
			route.add(services.world.to_universe(station.global_transform * (mouth + side * PATROL_RADIUS_M)))
	wing.patrol = route
	WingFit.patrol(wing, WingBriefing.pilot_of(wing.leader))
	services.wings.refresh(wing)


# The player takes the lead of the wing called `picked`: of whatever of it is in space, else of an empty one that fills when
# the wing launches. What is in space forms up on the player.
static func _take(services: GameServices, picked: String, player: Combatant) -> void:
	var wings: WingDirector = services.wings
	wings.player_flies_alone = false
	var named: Array[Wing] = []
	for wing: Wing in wings.wings:
		# One that turned from a renegade keeps its name and stays away.
		if wing.name.to_lower() == picked.to_lower() and not wing.of_carrier \
				and not (wing.leader != null and (wing.leader.is_player
						or Factions.is_hostile(player.faction, wing.leader.faction))):
			named.append(wing)
	named.sort_custom(func(a: Wing, b: Wing) -> bool: return a.flight < b.flight)
	var flying: Array[Combatant] = []
	for wing: Wing in named:
		wings.refresh(wing)
		flying.append_array(_ships_of(wing))
	var into: Wing = null
	if not named.is_empty():
		into = named[0]
	elif wings.sent_home.has(picked.to_lower()):
		into = wings.sent_home[picked.to_lower()]["wing"]  # its losses stay lost
		into.leader = null
		wings.wings.append(into)
	else:
		into = wings.create_wing(picked, null)
	if named.is_empty() or flying.is_empty():
		into.home = player.home
	into.patrol = null
	# A squadron out as flights flies as one wing behind the player.
	if named.size() > 1 or into.flight > 0:
		into.flight = 0
		into.first_number = 1
		into.resize(maxi(into.size, maxi(LaunchDirector.WING_SIZE - 1, flying.size())))
	elif into.leader != null and into.fill_order().is_empty():
		into.resize(into.size + 1)  # its own lead takes a slot behind the player
	for ship: Combatant in flying:
		WingFit.end_patrol(WingBriefing.pilot_of(ship))
		if int(Livery.parse_name(ship.display_name)[1]) == 1:
			_renumber(services, ship, picked)  # the player is number 1
	for slot: int in range(1, into.size + 1):
		if into.is_lost(slot) and int(Livery.parse_name(into.lost_callsign(slot))[1]) == 1:
			into.mark_lost(slot)
	for wing: Wing in named.slice(1):
		for ship: Combatant in _ships_of(wing):
			_move(wings, ship, wing, into)
		wings.wings.erase(wing)
	wings.take_lead(into, player)
	if not flying.is_empty():
		into.order = AiContext.Order.FORM_ON_ME
		wings.refresh(into)


static func _ships_of(wing: Wing) -> Array[Combatant]:
	var out: Array[Combatant] = wing.members()
	if wing.leader != null and not wing.leader.is_player and WingDirector.is_in_play(wing.leader):
		out.push_front(wing.leader)
	return out


# Moves `ship` from one wing to another; one docked or on its way to dock stays so.
static func _move(wings: WingDirector, ship: Combatant, from: Wing, into: Wing) -> void:
	var away: bool = from.is_away(ship)
	var docking: bool = from.is_docking(ship)
	wings.leave(from, ship)
	if not away and not docking:
		wings.add_member(into, ship)
		return
	into.add_member(ship)
	into.set_away(ship, away)
	into.set_docking(ship, docking)


# Gives `ship` a free number of its wing; what knows it by its callsign is told.
static func _renumber(services: GameServices, ship: Combatant, wing_name: String) -> void:
	var was: String = ship.display_name
	var now: String = services.ships.next_name(wing_name, ShipPool.ALLY_FIRST_NUMBER)
	var visit: DockVisit = services.docking.visit_of(was) if services.docking != null else null
	if visit != null:
		visit.ship_name = now
	if services.launches != null:
		services.launches.wings.renamed(was, now)
	ship.display_name = now
	ship.targetable.display_name = now


## Before the hull `entry` appears at `pose` going at `velocity`: a wing of the player's it would touch goes back to where it
## launched from, unharmed and ready to launch again; one with no such place moves clear of the hull, in formation.
static func make_way(services: GameServices, entry: HullEntry, pose: Transform3D, velocity: Vector3) -> void:
	var wings: WingDirector = services.wings
	var own: Wing = wings.player_wing()
	if own == null or own.leader != services.combatant:
		return
	var flights: Array[Wing] = wings.flights_of(own.name) if own.flight > 0 else ([own] as Array[Wing])
	var ships: Array[Combatant] = []
	for wing: Wing in flights:
		ships.append_array(_ships_of(wing).filter(func(c: Combatant) -> bool: return not wing.is_away(c) and not c.ship.is_tier_parked()))  # a parked body is not where it flies
	if entry.touched(pose, velocity, ships).is_empty():
		return
	var station: Station = services.launches.station() if services.launches != null else null
	if station == null or not station.has_power() or not LaunchDirector.WINGS.has(own.name.to_lower()):
		var shift: Vector3 = entry.shift_clear(pose, velocity, ships)
		for c: Combatant in ships:
			c.ship.global_position += shift
			c.ship.reset_physics_interpolation()
		return
	var names := PackedStringArray()
	for wing: Wing in flights:
		for c: Combatant in _ships_of(wing):
			var docking: Dictionary = services.docking.passage.entry_named(c.display_name) if services.docking != null else {}
			if docking.is_empty() or (docking["visit"] as DockVisit).why == DockVisit.WHY_HULL:
				names.append(c.display_name)  # one the player had told to dock stays docked
			if not docking.is_empty():
				services.docking.passage.end(docking, "recalled")
			services.launches.wings.withdraw(c)
			wings.leave(wing, c)
			services.ships.release(c)
	if not names.is_empty():
		wings.sent_home[own.name.to_lower()] = {"wing": own, "names": names}
