class_name CarrierWing
extends RefCounted
## One wing of a carrier: its callsign, its order and the fighters it has out (`CarrierWings` runs it). The fighters fly as a
## `Wing` led by one of them; a badly hurt one leaves that formation for home but stays the wing's until it is aboard or lost.

enum Order { DEFEND, ATTACK, FORM_UP, AT_WILL, RECALL }

## Order words (the console, a state's `order`), by `Order` value.
const WORDS: Array[StringName] = [&"defend", &"attack", &"form", &"will", &"recall"]
## Said of fighters no bay can take in any more.
const NO_BAY: String = "NO BAY LEFT"

var index: int = 0
var wing: Wing = null
var order: Order = Order.DEFEND
## The `Targetable` it was sent at by id (a carrier without a source of targets), 0 for none.
var sent_at: int = 0
## The live target its fighters were last given, 0 for none: told to attack without one, it defends the ship.
var target_id: int = 0
## Its target is beyond its reach (`CarrierWings`): it waits beside the ship until the target comes nearer.
var waiting: bool = false
## Fighters it has left, aboard and out (a carrier that flies by order; 0 is a lost wing), and lost so far.
var strength: int = 0
var lost: int = 0
## Hurt fighters that came home and stay aboard until the whole wing is.
var resting: int = 0
## How many are home since it was recalled.
var recall: RecallCount = RecallCount.new()
## One of its fighters docked though its recall was called off: it goes out again.
var relaunch: bool = false
## Its fighters out, by ship instance id: {combatant, home} (`home`: hurt, on its own way home).
var crew: Dictionary = {}
## Its fighters are due their orders again: something changed.
var dirty: bool = false


func _init(p_index: int, callsign: String) -> void:
	index = p_index
	wing = Wing.new(callsign, null, 0)
	wing.of_carrier = true


## The order for a word of `WORDS`, or -1.
static func order_from(word: String) -> int:
	return WORDS.find(StringName(word.to_lower()))


## Whether it flies its formation places beside the carrier now: forming up, defending, or with nothing to attack in reach.
func on_the_ship() -> bool:
	return order == Order.FORM_UP or order == Order.DEFEND or order == Order.RECALL or (order == Order.ATTACK and (target_id == 0 or waiting))


## A fighter came out: it leads when nobody does, else takes the first free slot.
func join(key: int, combatant: Combatant) -> void:
	crew[key] = {"combatant": combatant, "home": false}
	if wing.leader == null:
		wing.leader = combatant
	else:
		if wing.is_full():
			wing.resize(wing.size + 1)
		wing.add_member(combatant)
	dirty = true


## A fighter leaves the formation: lost, docked, or (`going_home`) hurt and on its way there. The lowest slot takes a lost lead,
## and the others close up.
func leave(key: int, going_home: bool = false) -> void:
	var entry: Dictionary = crew.get(key, {})
	if entry.is_empty():
		return
	if going_home:
		entry["home"] = true
	else:
		crew.erase(key)
	var combatant: Combatant = entry["combatant"]
	if combatant == wing.leader:
		var next: Array[Combatant] = wing.members()
		wing.leader = null
		if not next.is_empty():
			wing.remove_member(next[0])
			wing.leader = next[0]
	else:
		wing.remove_member(combatant)
	wing.close_gaps()
	dirty = true
	if crew.is_empty():
		wing.resize(0)


## Its fighters in formation, the leader first.
func flying() -> Array[Combatant]:
	var out: Array[Combatant] = []
	if wing.leader != null:
		out.append(wing.leader)
	out.append_array(wing.members())
	return out


## The middle of its fighters in formation, World.
func middle() -> Vector3:
	var at := PackedVector3Array()
	for combatant: Combatant in flying():
		at.append(combatant.ship.global_position)
	return CarrierPlaces.mean(at)


## The place of `combatant` behind its leader, in the leader's frame, when the wing flies on its own.
func place_by_lead(combatant: Combatant) -> Vector3:
	return wing.slot_offset(maxi(wing.slot_of(combatant), 0))
