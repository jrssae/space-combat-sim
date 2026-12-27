class_name TrafficTicket
extends RefCounted
## One request to a traffic control (docs/research/traffic-control-design.md): a group asking to pass the place it
## guards, its leader first; a lone ship is a group of one. A departure holds one entry per ship (a Dictionary the place's
## rules keep their state in: the ship as `body`, `on_through`, its `instruction`, the `order` its pilot flies); an arrival
## holds the calls that place its ships once the way is open.

const DEPART: StringName = &"depart"
const ARRIVE: StringName = &"arrive"
const IN: StringName = &"in"
const OUT: StringName = &"out"

static var _next_id: int = 1

var id: int = 0
var kind: StringName = DEPART
## SimClock time it was asked.
var asked_s: float = 0.0
## Who asked, for the console.
var label: String = ""
var entries: Array[Dictionary] = []
var placers: Array[Callable] = []
## An arrival of a big ship: its way out in the place's frame, and how far it reaches off it, m. Empty for any other.
var way_out: PackedVector3Array = PackedVector3Array()
var reach_m: float = 0.0
## The player's own return in the black: no departure holds it (Q12 round 4).
var wins: bool = false
## The group's leader (its first ship), and the SimClock time it went through (-1 before): the group's opening is held for
## the rest from then.
var leader: Node = null
var through_s: float = -1.0
## Its number in a gate's line (`GateLine`: the lowest goes next), 0 while it is not in line.
var line_no: int = 0


func _init(p_kind: StringName, p_label: String = "") -> void:
	id = _next_id
	_next_id += 1
	kind = p_kind
	label = p_label
	asked_s = SimClock.now()


## The entry of `ship`, or an empty one.
func entry_of(ship: Node) -> Dictionary:
	for entry: Dictionary in entries:
		if entry.get("body") == ship:
			return entry
	return {}


## `entry` leaves the group. When its leader does without having gone through, the next ship leads.
func take_out(entry: Dictionary) -> void:
	entries.erase(entry)
	if through_s >= 0.0 or is_instance_valid(leader) and leader != entry["body"]:
		return
	for other: Dictionary in entries:
		if is_instance_valid(other["body"]):
			leader = other["body"]
			return


## Whether nothing is left to pass.
func is_empty() -> bool:
	return entries.is_empty() and placers.is_empty()


func describe() -> String:
	var who: PackedStringArray = []
	for entry: Dictionary in entries:
		var body: Node = entry.get("body") as Node if is_instance_valid(entry.get("body")) else null
		who.append("%s:%s" % [body.name if is_instance_valid(body) else str(entry.get("label", "?")),
				String(entry.get("instruction", &"-"))])
	if not placers.is_empty():
		who.append("%d to place" % placers.size())
	return "#%d %s %s (%s) asked %.1f s" % [id, kind, label if not label.is_empty() else "-", ", ".join(who), asked_s]
