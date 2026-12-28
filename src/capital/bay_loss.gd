class_name BayLoss
extends RefCounted
## What a carrier's hangar loses with a section of the hull. Each bay stands on the section its hardpoint names (`CarrierCradles.sections`);
## once that is lost the bay launches nobody and takes nobody in, for good, until the ship is whole again.
##
## - **Aboard.** A hangar counts its craft for the whole ship, so those that stood in the lost bays are a share of them: the room that is
##   gone of the room there was (one side's three of a Hyperion's six). The launches waiting there are called off first.
## - **In the hall**, on its way out or drawn in: lost with it.
## - **Outside**: one coming home is turned away with the reason (`HangarBays.turned_away`), its pilot's again, and is called to another
##   bay if one takes it; one past the mouth on its way out flies on.


## Takes from hangar `h` what stood on `section`.
static func take(h: HangarBays, section: String) -> void:
	var gone := PackedInt32Array()
	for i: int in h.cradles.on_section(section):
		if h.cradles.states[i] != CarrierCradles.State.LOST:
			gone.append(i)
	if gone.is_empty():
		return
	var aboard: Dictionary = h.count_aboard()
	var lost: Dictionary[StringName, int] = {}
	for type: StringName in aboard:
		lost[type] = lost_of(h.cradles, type, gone, aboard[type])
	for i: int in gone:
		h.cradles.lose(i)
	for bay: String in h.bay_names():
		if h.is_bay_lost(bay):
			h.close_bay(bay)
	h.lose_aboard(lost)
	for entry: Dictionary in h.held_entries().duplicate():
		if gone.has(int(entry["cradle"])):
			_lose_held(h, entry)


# The craft of the dock's hold `entry` at a lost cradle: turned away, lost in the hall, or past the mouth and on its way.
static func _lose_held(h: HangarBays, entry: Dictionary) -> void:
	if bool(entry["returning"]):
		if CarrierPads.is_in_hall(entry, h.cradles, h.carrier()):
			h.lose_held(entry["ship"])
		else:
			h.turn_away(entry["ship"])
	elif not bool(entry["flying"]):
		h.lose_held(entry["ship"])


## How many craft of `type` the bays that stand have room for. A bay's room is shared out among the lanes such a craft leaves by; with
## `only`, the room of those lanes alone.
static func room(cradles: CarrierCradles, type: StringName, only: PackedInt32Array = PackedInt32Array()) -> float:
	var lanes: Dictionary[String, int] = {}
	for i: int in cradles.count():
		if cradles.sends(i, type):
			lanes[cradles.bays[i]] = int(lanes.get(cradles.bays[i], 0)) + 1
	var sum: float = 0.0
	for i: int in cradles.count():
		if cradles.launches(i, type) and (only.is_empty() or only.has(i)):
			sum += float(cradles.capacities[i]) / float(lanes[cradles.bays[i]])
	return sum


## How many of the `aboard` craft of `type` stood on the cradles `gone`, which are not marked lost yet.
static func lost_of(cradles: CarrierCradles, type: StringName, gone: PackedInt32Array, aboard: int) -> int:
	var all: float = room(cradles, type)
	return roundi(float(aboard) * room(cradles, type, gone) / all) if all > 0.0 and not gone.is_empty() else 0


## `count` fighters aboard are gone: each from the wing with the most aboard.
static func lose_from_wings(wings: CarrierWings, count: int) -> void:
	for n: int in count:
		var from: CarrierWing = null
		var most: int = 0
		for w: CarrierWing in wings.list:
			var aboard: int = w.strength - w.crew.size() - wings.hangar.rules.waiting_of(w.index)
			if aboard > most:
				from = w
				most = aboard
		if from == null:
			return
		from.strength -= 1
		from.lost += 1
		from.resting = mini(from.resting, most - 1)
