class_name StandingFights
extends RefCounted
## Which fights between two sides are going on, and whether the player has come into one: each side then calls him once. Pure:
## `PlayerStanding` gives the ships in play once a second. A fight is two sides hostile to each other with ships in reach of
## each other; it is over when that has not been so for `over_s`, and the next one brings the calls again.
##
## A side that is nobody's enemy of his tells him to stay out of it, but not of a fight with an enemy he shares. His **kin**, the people
## of the ship he flies, tell him to join in or get clear, whoever they fight; raiders share with nobody and chase him off. Once he
## has joined a fight (`join`) nobody calls him for it any more.

const STAY_OUT: String = "stay_out"
const JOIN_IN: String = "join_in"
const CHASED_OFF: String = "chased_off"

## A ship in play as this reads it.
class Party extends RefCounted:
	var marker: Targetable = null
	var faction: StringName = &""
	var position: Vector3 = Vector3.ZERO
	## Whether the player is near it, or has it selected in reach of his weapons.
	var met: bool = false
	## What it says when `step` returns it: the case of the call.
	var says: String = ""

	func _init(p_marker: Targetable, p_faction: StringName, p_position: Vector3, p_met: bool) -> void:
		marker = p_marker
		faction = p_faction
		position = p_position
		met = p_met


var _seen_s: Dictionary[String, float] = {}  # a fight's two sides -> when it was last going on
var _told: Dictionary[String, StringName] = {}  # fights he was called for -> his kin then


## The ships that call him now, his kin first: for each fight he has just come into, the one he met and the enemy nearest to it.
## `own` is his side, `kin` the people of his ship, "" when nobody takes him for one of theirs.
func step(parties: Array[Party], own: StringName, reach_m: float, over_s: float, now_s: float, kin: StringName = &"") -> Array[Party]:
	for key: String in _seen_s.keys():
		if now_s - _seen_s[key] > over_s or now_s < _seen_s[key]:
			_seen_s.erase(key)
			_told.erase(key)
	var out: Array[Party] = []
	for one: Party in parties:
		for other: Party in parties:
			if one.faction == other.faction or not Factions.is_hostile(one.faction, other.faction) \
					or one.position.distance_to(other.position) > reach_m:
				continue
			var with_kin: bool = not kin.is_empty() and (one.faction == kin or other.faction == kin)
			var his_enemy: bool = Factions.is_hostile(own, one.faction) or Factions.is_hostile(own, other.faction)
			if his_enemy and not with_kin:
				continue
			var key: String = key_of(one.faction, other.faction)
			_seen_s[key] = now_s
			if not one.met or (_told.has(key) and (not with_kin or _told[key] == kin)):
				continue
			var known: bool = _told.has(key)  # he has changed his ship: only his new kin have something to say
			var asked: bool = with_kin and _kin_has_called(kin)
			_told[key] = kin
			for each: Party in [one, _nearest_of(parties, other.faction, one.position)]:
				if with_kin and each.faction == kin:
					each.says = CHASED_OFF if kin == Factions.RAIDERS else JOIN_IN
					if not asked and (kin == Factions.RAIDERS or not Factions.is_hostile(own, kin)):
						out.push_front(each)
				elif not known and not his_enemy:
					each.says = STAY_OUT
					out.append(each)
	return out


## He fights beside `kin` against `other` from now on.
func join(kin: StringName, other: StringName) -> void:
	_told[key_of(kin, other)] = kin


## Whether `a` and `b` are in a fight with each other now.
func is_going(a: StringName, b: StringName) -> bool:
	return _seen_s.has(key_of(a, b))


## Whether `faction` is in any fight now.
func has_fight(faction: StringName) -> bool:
	return _seen_s.keys().any(func(key: String) -> bool: return key.split("|").has(String(faction)))


static func key_of(a: StringName, b: StringName) -> String:
	return "%s|%s" % [a, b] if String(a) < String(b) else "%s|%s" % [b, a]


## The fights going on now that are not against an enemy of his, or that his kin are in, as `a|b`.
func going() -> PackedStringArray:
	return PackedStringArray(_seen_s.keys())


func forget() -> void:
	_seen_s.clear()
	_told.clear()


# Whether his kin have called him for a fight of theirs that is still going on: one with two enemies brings one call.
func _kin_has_called(kin: StringName) -> bool:
	return _told.keys().any(func(key: String) -> bool: return _told[key] == kin and key.split("|").has(String(kin)))


static func _nearest_of(parties: Array[Party], faction: StringName, at: Vector3) -> Party:
	var best: Party = null
	for each: Party in parties:
		if each.faction == faction and (best == null or each.position.distance_squared_to(at) < best.position.distance_squared_to(at)):
			best = each
	return best
