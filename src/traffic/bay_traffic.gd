class_name BayTraffic
extends TrafficRules
## Babylon 5's main docking bay's rules for its traffic control (docs/research/traffic-control-design.md). The
## tunnel (the lane's last stretch, the inner doors and the void) takes one ship at a time, but for the station's fighters coming in, which
## follow each other with a gap (`may_follow`). A committed occupant keeps it: a
## civilian on the lane's last stretch (`TrafficBay.committed`) or coming out, or a fighter on the lane, inside or coming out.
## Fighters docking for repair come before civilians that are not committed, which stand aside (`HOLD` beside the lane). The
## player's wing docks as one group, the player first, then its wingmen; while the group is under way (one of it through, one
## still to come) the fighters keep the bay, so no civilian slips in between. Each docking visit
## and each civilian on its way through the bay holds a ticket here; the flying stays the docking's and the traffic's own.

var director: DockingDirector = null
var _group: TrafficTicket = null  # the player's wing's ticket while it is under way


func _init(p_director: DockingDirector) -> void:
	director = p_director


func step(control: TrafficControl) -> void:
	_sync_fighters(control)
	_sync_civilians(control)
	for ticket: TrafficTicket in control.tickets.duplicate():
		if ticket.is_empty():
			control.tickets.erase(ticket)
			control.released += 1


## Whether a fighter has the bay (cleared to dock): on the lane or through the doors, waiting
## inside to fly out, on its way in within `claim_within_m` of the mouth, or the player's wing under way as a group. The
## station's civilians keep off the lane meanwhile and go again afterwards.
func fighters_claim() -> bool:
	var s: Station = director.station()
	if s == null or director.plan == null:
		return false
	for entry: Dictionary in director.passage.entries:
		var visit: DockVisit = entry["visit"]
		if _holds(visit) or director.passage.waits_to_undock(entry):
			return true
		var c: Combatant = entry["combatant"]
		if visit.state == DockVisit.State.APPROACH and is_instance_valid(c.ship) \
				and c.ship.global_position.distance_to(s.global_transform * director.plan.mouth) <= director.tuning.claim_within_m:
			return true
	return group_under_way()


## Whether the player's wing is docking as a group with one of it through the doors and another still to come.
func group_under_way() -> bool:
	if _group == null:
		return false
	var through: bool = false
	var to_come: bool = false
	for entry: Dictionary in _group.entries:
		if bool(entry.get("through", false)):
			through = true
		else:
			to_come = true
	return through and to_come


## Whether someone other than `entry`'s fighter has the tunnel: a civilian too far in to be asked aside or one coming out, or
## another fighter on the lane, inside or coming out.
func bay_taken(entry: Dictionary) -> bool:
	if director.services.traffic != null and director.services.traffic.bay_busy():
		return true
	for other: Dictionary in director.passage.entries:
		if not is_same(other, entry) and _holds(other["visit"] as DockVisit):
			return true
	return false


## Whether `entry`'s fighter, at its holding place, may take the lane now: fighters follow each other through the bay, each once the one before
## is `follow_gap_m` ahead of it. Nobody follows the player's ship, one coming out, or a civilian in the tunnel.
func may_follow(entry: Dictionary) -> bool:
	if player_goes_first() or (director.services.traffic != null and director.services.traffic.bay_busy()):
		return false
	var mine: float = _way_left_m(entry)
	for other: Dictionary in director.passage.entries:
		var visit: DockVisit = other["visit"]
		if is_same(other, entry) or not _holds(visit):
			continue
		if visit.is_player or visit.state == DockVisit.State.UNDOCK:
			return false
		if visit.state == DockVisit.State.LANE and mine - _way_left_m(other) < director.tuning.follow_gap_m:
			return false
	return true


# How far a fighter still has to the bay's mouth, by the lane's first point until it is past that.
func _way_left_m(entry: Dictionary) -> float:
	var c: Combatant = entry["combatant"]
	var plan: DockingPlan = director.plan
	var local: Vector3 = director.station().global_transform.affine_inverse() * c.ship.global_position
	if bool(entry.get("inner", false)):
		return (plan.mouth - local).dot(director.lane.axis())
	var first: Vector3 = plan.dock_in[0]["at"]
	return local.distance_to(first) + first.distance_to(plan.mouth)


## The player is on its way in: its wingmen still at their waiting points let it take the lane first.
func player_goes_first() -> bool:
	var entry: Dictionary = director.passage.player_entry()
	if entry.is_empty():
		return false
	var state: DockVisit.State = (entry["visit"] as DockVisit).state
	return state == DockVisit.State.APPROACH or state == DockVisit.State.LANE or state == DockVisit.State.INSIDE


func describe() -> PackedStringArray:
	return PackedStringArray(["  fighters %s, group %s" % ["claim the bay" if fighters_claim() else "none cleared",
			"under way" if group_under_way() else "none"]])


static func _holds(visit: DockVisit) -> bool:
	return visit.state == DockVisit.State.LANE or visit.state == DockVisit.State.INSIDE or visit.state == DockVisit.State.UNDOCK


static func _through(visit: DockVisit) -> bool:
	return visit.state != DockVisit.State.APPROACH and visit.state != DockVisit.State.LANE \
			and visit.state != DockVisit.State.CANCELLED


# Every docking visit holds a ticket: the player's wing's visits one ticket, the player first; any other fighter its own.
func _sync_fighters(control: TrafficControl) -> void:
	var player_wing: Wing = director.services.wings.player_wing() if director.services.wings != null else null
	for entry: Dictionary in director.passage.entries:
		var c: Combatant = entry["combatant"]
		if not is_instance_valid(c) or not is_instance_valid(c.ship) or control.ticket_of(c.ship) != null:
			continue
		var visit: DockVisit = entry["visit"]
		var grouped: bool = player_wing != null and (visit.is_player or director.passage.wing_of(c) == player_wing)
		if grouped and _group != null and control.tickets.has(_group):
			var member: Dictionary = {"body": c.ship, "ticket": weakref(_group), "instruction": &"", "visit": visit}
			if visit.is_player:
				_group.entries.insert(0, member)  # the player first
			else:
				_group.entries.append(member)
			continue
		var ticket: TrafficTicket = control.ask(TrafficTicket.IN, [c.ship] as Array[Node3D], Callable(), {"visit": visit},
				"%s's wing" % c.display_name if grouped else c.display_name)
		if grouped:
			_group = ticket
	for ticket: TrafficTicket in control.tickets:
		if ticket.kind != TrafficTicket.IN or ticket.label.begins_with("civilian"):
			continue
		for entry: Dictionary in ticket.entries.duplicate():
			var visit: DockVisit = entry["visit"]
			var body: Node = entry["body"] as Node if is_instance_valid(entry["body"]) else null
			if visit.state == DockVisit.State.CANCELLED or not is_instance_valid(body):
				ticket.entries.erase(entry)  # called off or lost: out of its group
				continue
			entry["through"] = bool(entry.get("through", false)) or _through(visit)
			entry["instruction"] = TrafficControl.CLEARED if _holds(visit) else (&"" if entry["through"] else TrafficControl.HOLD)
		var left: bool = true
		for entry: Dictionary in ticket.entries:
			left = left and bool(entry["through"])
		if left:
			ticket.entries.clear()  # every one of it through: the ticket is done
	if _group != null and not control.tickets.has(_group):
		_group = null


# The station's civilians on their way through the bay hold a ticket each, for the console: cleared on the lane and in the
# tunnel, holding while they wait or stand aside.
func _sync_civilians(control: TrafficControl) -> void:
	var traffic: StationTraffic = director.services.traffic as StationTraffic
	var seen: Array[Node] = []
	if traffic != null:
		for entry: Dictionary in traffic.bay_entries():
			var c: Combatant = entry["combatant"]
			if not is_instance_valid(c) or not is_instance_valid(c.ship):
				continue
			seen.append(c.ship)
			var ticket: TrafficTicket = control.ticket_of(c.ship)
			if ticket == null:
				var kind: StringName = TrafficTicket.IN if entry["kind"] == &"dock" else TrafficTicket.OUT
				ticket = control.ask(kind, [c.ship] as Array[Node3D], Callable(), {}, "civilian " + c.display_name)
			var state: StringName = entry["state"]
			ticket.entries[0]["instruction"] = TrafficControl.CLEARED if state == &"lane" or state == &"airlock" \
					else TrafficControl.HOLD
	for ticket: TrafficTicket in control.tickets.duplicate():
		if ticket.label.begins_with("civilian") and (ticket.entries.is_empty() or not seen.has(ticket.entries[0]["body"])):
			control.tickets.erase(ticket)
			control.released += 1
