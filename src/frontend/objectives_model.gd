class_name ObjectivesModel
extends RefCounted
## What the menu frame's right panel says (architecture §18, D57, Q15): the objectives a running mission reports (hidden ones
## left out) or, with none, what is being played; or a mission's briefing in the front end. Pure.
##
## An objective is `{id: StringName, text: String, primary: bool, state: StringName}` with state `hidden`, `active`, `done`
## or `failed` (the mission core's `ObjectiveBook.snapshot()`). A panel is `{title: String, lines: Array[Dictionary]}` and a
## line is `{text, state, primary, optional}`, its state empty for a text that is no objective, with `headline: true` on a mission's name.

const SHOWN_STATES: Array[StringName] = [&"active", &"done", &"failed"]
const TITLE_OBJECTIVES: String = "OBJECTIVES"
## Over what is being flown, while no objective shows.
const TITLE_FLIGHT: String = "FLIGHT"
const TITLE_BRIEFING: String = "BRIEFING"


## The lines for the objectives that are showing, in the order given.
static func lines(objectives: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for objective: Dictionary in objectives:
		var state: StringName = StringName(objective.get("state", &"hidden"))
		if not SHOWN_STATES.has(state):
			continue
		var primary: bool = bool(objective.get("primary", true))
		var text: String = String(objective.get("text", ""))
		if text.is_empty():
			text = String(objective.get("id", ""))
		out.append(_line(text if primary else "%s (optional)" % text, state, primary))
	return out


## The right panel in flight: the mission's objectives, or without any showing, the run itself (free flight and whether
## encounters are on, the sandbox's name, or a mission with nothing to report yet); then the flight's `tally`, a line each. `title` is the
## scenario's; its id stands in.
static func content(objectives: Array[Dictionary], request: Dictionary, title: String = "",
		tally: PackedStringArray = PackedStringArray()) -> Dictionary:
	var shown: Array[Dictionary] = lines(objectives)
	var running: bool = shown.is_empty() and not request.is_empty()
	if running:
		var scenario: String = title if not title.is_empty() else MissionCatalog.readable(String(request.get("scenario_id", "")))
		match StringName(request.get("kind", &"")):
			&"free_flight":
				shown.append(_plain("Free flight"))
				shown.append(_plain("Encounters: %s" % ("on" if bool(request.get("encounters", false)) else "off")))
			&"sandbox":
				shown.append(_plain("Sandbox: %s" % scenario))
			&"mission":
				shown.append(_plain("Mission: %s" % scenario))
	for line: String in tally:
		shown.append(_plain(line))
	return {"title": TITLE_FLIGHT if running else TITLE_OBJECTIVES, "lines": shown}


## The right panel in the front end for a mission picked in the list: its title, then the briefing a paragraph a line. Other
## pages say what their own text is with `heading`.
static func briefing(title: String, text: String, heading: String = TITLE_BRIEFING) -> Dictionary:
	var shown: Array[Dictionary] = []
	if not title.is_empty():
		shown.append(headline(title))
	for paragraph: String in text.split("\n", false):
		shown.append(_plain(paragraph))
	return {"title": heading, "lines": shown}


## A mission's name as a panel line: drawn in the title font.
static func headline(text: String) -> Dictionary:
	var line: Dictionary = _plain(text)
	line["headline"] = true
	return line


static func _plain(text: String) -> Dictionary:
	return _line(text, &"", true)


static func _line(text: String, state: StringName, primary: bool) -> Dictionary:
	return {"text": text, "state": state, "primary": primary, "optional": not primary}
