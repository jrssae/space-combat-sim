class_name CapitalEventObjective
extends RefCounted
## The objective a capital encounter's data names (`CapitalEventData`'s `objective`): the player's part in it, on one of its two sides.

## In place of a side's number: whichever side is his friend, or his kin; no objective when neither is.
const FRIEND: StringName = &"friend"


## The objective of `event`, or null: it names none, or the call that asks for it belongs to a side that does not come.
static func of(services: GameServices, event: Dictionary, groups: Array[FleetGroup], story: CapitalEventStory) -> EventObjective:
	var wanted: Dictionary = event["objective"]
	if wanted.is_empty():
		return null
	var side: int = _friend(services, groups) if wanted["side"] is StringName else int(wanted["side"])
	if side < 0 or side >= groups.size():
		return null
	var group: FleetGroup = groups[side]
	var objective := EventObjective.new(str(wanted["text"]), func() -> Targetable: return marker_of(group), func(how: StringName) -> StringName:
		return end_of(how, side))
	if wanted["until"] == CapitalEventData.NEAR:
		objective.step = func() -> StringName: return ObjectiveBook.DONE if story.near else &""
		return objective
	objective.needs_him = true
	objective.foes = func() -> PackedVector3Array: return _places_of_all_but(group, groups)
	objective.is_told = func(how: StringName) -> bool:
		return (event["calls"] as Array).any(func(call: Dictionary) -> bool: return call["on"] == how and (call["near"] == null or call["near"] == story.near))
	return objective


# Where the ships of the other sides are.
static func _places_of_all_but(own: FleetGroup, groups: Array[FleetGroup]) -> PackedVector3Array:
	var out := PackedVector3Array()
	for group: FleetGroup in groups:
		if group == own:
			continue
		for ship: CapitalShip in group.live_capitals():
			out.append(TierDirector.flying_position(ship))
		for c: Combatant in group.live_craft():
			out.append(TierDirector.flying_position(c.ship))
	return out


## How the event's end ends the objective for the `side`th side. The story is told from the first side; one the player never came near
## to is failed, and so is one he has left behind.
static func end_of(how: StringName, side: int) -> StringName:
	match how:
		FreeFlightEvent.CLEARED:
			return &""
		CapitalEventStory.WON:
			return ObjectiveBook.DONE if side == 0 else ObjectiveBook.FAILED
		CapitalEventStory.LOST:
			return ObjectiveBook.FAILED if side == 0 else ObjectiveBook.DONE
		CapitalEventStory.IGNORED, FreeFlightEvent.GONE:
			return ObjectiveBook.FAILED
	return ObjectiveBook.DONE


## The first ship of `group` still in play, or null.
static func marker_of(group: FleetGroup) -> Targetable:
	var ships: Array[CapitalShip] = group.live_capitals()
	if not ships.is_empty():
		return ships[0].targetable
	var craft: Array[Combatant] = group.live_craft() if group.capitals.is_empty() else ([] as Array[Combatant])
	return craft[0].targetable if not craft.is_empty() else null


static func _friend(services: GameServices, groups: Array[FleetGroup]) -> int:
	return groups.find_custom(func(group: FleetGroup) -> bool:
		return Factions.relation(services.player_faction, group.faction) == Factions.Relation.FRIENDLY \
				or services.standing != null and services.standing.kin() == group.faction)
