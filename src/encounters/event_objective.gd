class_name EventObjective
extends RefCounted
## An objective of one of free flight's events (`FreeFlightEvent.objectives`): what it says, the ship or station it is about, the radio
## call that brings it, and how the event's end ends it. `FreeFlightObjectives` runs it.

## What it says, `{ship}` for the name of what it is about.
var form: String = ""
## Returns the marker of what it is about, null while that is not in play.
var find: Callable = Callable()
## Returns the state it ends in when the event has ended `how` (`FreeFlightEvent`).
var result: Callable = Callable()
## Asked once a second: returns the state it ends in before its event does, "" while it goes on. Optional.
var step: Callable = Callable()

## It is his only if he takes part: he comes near the ship or a raider, or hits one (`joined`). Saved without him, it ends without a word.
var needs_him: bool = false
var joined: bool = false
## Returns where the enemies of its ship are (`PackedVector3Array`, World): beside one he takes part. Optional: a raid's are its raiders.
var foes: Callable = Callable()
## Whether its event's own radio calls speak of the end `how`: the ship's thanks would come on top of them. Optional.
var is_told: Callable = Callable()

## The radio line that asks for it, or for a ship's own call its line id, its speaker and its name: Control may speak for it.
var asked_by: String = ""
var call_id: StringName = &""
var speaker: StringName = &""
## The radio has said it.
var asked: bool = false

var id: StringName = &""
var state: StringName = ObjectiveBook.HIDDEN
## The name of what it is about, and its marker's id, as last seen.
var ship_name: String = ""
var target_id: int = 0


func _init(p_form: String, p_find: Callable, p_result: Callable) -> void:
	form = p_form
	find = p_find
	result = p_result


func marker() -> Targetable:
	var found: Variant = find.call()
	if not is_instance_valid(found):
		return null
	ship_name = (found as Targetable).display_name
	target_id = (found as Targetable).get_instance_id()
	return found


func text() -> String:
	return form.format({"ship": ship_name}).to_upper()


## Whether `line` is the call that brings it.
func is_asked_by(line: DialogBook.Line) -> bool:
	if call_id.is_empty():
		return not asked_by.is_empty() and line.text == asked_by
	return line.id == call_id and (line.speaker == speaker or line.text.containsn(ship_name))
