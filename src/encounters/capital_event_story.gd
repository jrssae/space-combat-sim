class_name CapitalEventStory
extends RefCounted
## What is said during a capital encounter, and how it ends: each of the event's `calls` (`CapitalEventData.ONS`) is due some seconds after
## what it follows happened, by Control or by a side's captain. How it ends is told from the first side: `WON` (the other side is beaten),
## `LOST`, `AWAY` (it got out), or the time ran out, `OVER`, `IGNORED` when the player never came near. What was still to be said before the
## end is dropped.

const WON: StringName = &"won"
const LOST: StringName = &"lost"
const AWAY: StringName = &"away"
const OVER: StringName = &"over"
const IGNORED: StringName = &"ignored"
const SPOKEN: StringName = &"capital_encounter"

var event: Dictionary = {}
## Whether the player has been near the first side.
var near: bool = false
## How it ended, "" while it goes on.
var outcome: StringName = &""
## The player's part in it, which one of the calls asks for; null for none.
var objective: EventObjective = null

var _by: CommsOrders = null  # whose comms panel shows it
var _groups: Array[FleetGroup] = []
var _sides: Array[Dictionary] = []
var _due: Array[Dictionary] = []  # {at_s, call}
var _told: Dictionary[String, bool] = {}
var _names: PackedStringArray = PackedStringArray()


func _init(by: CommsOrders, p_event: Dictionary, sides: Array[Dictionary], groups: Array[FleetGroup]) -> void:
	_by = by
	event = p_event
	_sides = sides
	_groups = groups
	for group: FleetGroup in groups:
		var ships: Array[CapitalShip] = group.hulls()
		_names.append(ships[0].targetable.display_name if not ships.is_empty() else "")


## `on` happened, to the `side`th side: its calls are due from now, once.
func tell(on: StringName, side: int = 0) -> void:
	var key: String = "%s %d" % [on, side]
	if _told.has(key):
		return
	_told[key] = true
	for call: Dictionary in event["calls"]:
		if call["on"] == on and call["side"] == side:
			_due.append({"at_s": SimClock.now() + float(call["after_s"]), "call": call})


## Once a second while the event is in play.
func step() -> void:
	for k: int in _groups.size():
		if _groups[k].state == FleetGroup.State.HERE:
			tell(&"here", k)
	if not near and outcome.is_empty() and near_m(0) < float(event["near_m"]):
		near = true
		tell(CapitalEventData.NEAR)
	for i: int in range(_due.size() - 1, -1, -1):
		if SimClock.now() >= float(_due[i]["at_s"]):
			var call: Dictionary = _due.pop_at(i)["call"]
			if call["near"] == null or call["near"] == near:
				_say(call)


## It has ended this way.
func end(how: StringName) -> void:
	if not outcome.is_empty():
		return
	outcome = how
	_due.clear()
	tell(how)


## How it has ended by what is left of the two sides' warships, "" while both are in play.
func ending() -> StringName:
	if not _groups[0].capitals.is_empty() and _groups[0].state == FleetGroup.State.HERE and is_out(_groups[0]):
		return LOST if is_lost(_groups[0]) else AWAY
	if _groups.size() > 1 and not _groups[1].capitals.is_empty() and _groups[1].state == FleetGroup.State.HERE and is_out(_groups[1]):
		return WON
	return &""


## Whether none of `group`'s big ships is in play any more, but for a liner that raiders have stopped for good.
static func is_out(group: FleetGroup) -> bool:
	return group.live_capitals().all(StoppedShips.is_given_up)


## Whether one of its warships was lost, rather than left.
static func is_lost(group: FleetGroup) -> bool:
	return group.capitals.any(func(ship: Variant) -> bool:
		return not is_instance_valid(ship) or JumpCapability.is_destroyed(ship as Node) or (ship as CapitalShip).is_hulk() \
				or StoppedShips.is_given_up(ship as Node))


## How near the player is to the nearest ship of the `side`th side, m; INF with none in play.
func near_m(side: int) -> float:
	var out: float = INF
	var at: Vector3 = _by.services.ship.global_position
	for ship: CapitalShip in _groups[side].live_capitals():
		out = minf(out, TierDirector.flying_position(ship).distance_to(at))
	if _groups[side].capitals.is_empty():
		for c: Combatant in _groups[side].live_craft():
			out = minf(out, TierDirector.flying_position(c.ship).distance_to(at))
	return out


# The name of the `side`th side's first ship; a small craft has none before it flies.
func _name(side: int) -> String:
	if side >= _groups.size():
		return ""
	if _names[side].is_empty() and not _groups[side].live_craft().is_empty():
		_names[side] = _groups[side].live_craft()[0].targetable.display_name
	return _names[side]


func _say(call: Dictionary) -> void:
	var wanted: Dictionary = event["objective"]
	var asks: bool = objective != null and objective.asked_by.is_empty() and call["on"] == wanted["on"] and call["side"] == wanted["of"]
	var by: StringName = call["by"]
	if by != &"control":
		var side: int = 1 if by == &"side1" else 0
		var label: String = _name(side)
		var colors: StringName = _sides[side]["poses_as"] if _sides[side]["poses_as"] != &"" and not near else _groups[side].faction
		by = StringName("captain_%d_%s" % [_groups[side].get_instance_id(), colors])
		_by._ensure_speaker(by, "Captain of the %s" % label, label, colors)
	var far: float = near_m(0)
	var text: String = Sentences.fill(str(call["text"]), {"ship": _name(0), "other": _name(1), "km": FreeFlightCalls.kilometers(far) if far < INF else ""})
	if asks:
		objective.asked_by = text
	_by._say(SPOKEN, by, text)
