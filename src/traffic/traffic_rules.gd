class_name TrafficRules
extends RefCounted
## What a guarded place tells its traffic control (M10-T115): who goes next and what each ship is told, every physics tick.
## The control keeps the requests; the place's own rules (a gate's, a bay's) decide.


## One tick: the place's order and instructions over `control`'s tickets.
func step(_control: TrafficControl) -> void:
	pass


## A ticket was asked for: the place may act on it at once (an arrival into an open vortex).
func asked(_control: TrafficControl, _ticket: TrafficTicket) -> void:
	pass


## An entry leaves the control (through, cancelled, lost): the place lets go of what it set on the ship.
func let_go(_control: TrafficControl, _entry: Dictionary) -> void:
	pass


## Lines for the console's `traffic queue`: the place's own state.
func describe() -> PackedStringArray:
	return PackedStringArray()
