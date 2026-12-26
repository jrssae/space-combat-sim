class_name StandingFights
extends RefCounted
## Which fights between two sides are going on, and whether the player has come into one: each side then tells him once to stay out of it.
## Pure: `PlayerStanding` gives the ships in play once a second. A fight is two sides hostile to each other with ships in reach of
## each other; it is over when that has not been so for `over_s`, and the next one brings the calls again.

## A ship in play as this reads it.
class Party extends RefCounted:
	var marker: Targetable = null
	var faction: StringName = &""
	var position: Vector3 = Vector3.ZERO
	## Whether the player is near it, or has it selected in reach of his weapons.
	var met: bool = false

	func _init(p_marker: Targetable, p_faction: StringName, p_position: Vector3, p_met: bool) -> void:
		marker = p_marker
		faction = p_faction
		position = p_position
		met = p_met


var _seen_s: Dictionary[String, float] = {}  # a fight's two sides -> when it was last going on
var _told: Dictionary[String, bool] = {}


## The ships that call him now: for each fight he has just come into, the one he met and the enemy nearest to it. `own` is his side.
func step(parties: Array[Party], own: StringName, reach_m: float, over_s: float, now_s: float) -> Array[Party]:
	for key: String in _seen_s.keys():
		if now_s - _seen_s[key] > over_s or now_s < _seen_s[key]:
			_seen_s.erase(key)
			_told.erase(key)
	var out: Array[Party] = []
	for one: Party in parties:
		if Factions.is_hostile(own, one.faction):
			continue
		for other: Party in parties:
			if one.faction == other.faction or not Factions.is_hostile(one.faction, other.faction) or Factions.is_hostile(own, other.faction) \
					or one.position.distance_to(other.position) > reach_m:
				continue
			var key: String = key_of(one.faction, other.faction)
			_seen_s[key] = now_s
			if one.met and not _told.has(key):
				_told[key] = true
				out.append(one)
				out.append(_nearest_of(parties, other.faction, one.position))
	return out


static func key_of(a: StringName, b: StringName) -> String:
	return "%s|%s" % [a, b] if String(a) < String(b) else "%s|%s" % [b, a]


## The fights going on now, as `a|b`.
func going() -> PackedStringArray:
	return PackedStringArray(_seen_s.keys())


func forget() -> void:
	_seen_s.clear()
	_told.clear()


static func _nearest_of(parties: Array[Party], faction: StringName, at: Vector3) -> Party:
	var best: Party = null
	for each: Party in parties:
		if each.faction == faction and (best == null or each.position.distance_squared_to(at) < best.position.distance_squared_to(at)):
			best = each
	return best
