class_name StandingCalls
extends RefCounted
## The radio lines about the player's standing (`data/standing_calls.json`): by case, each spoken `by` anyone, a kind of craft, a
## people or Babylon 5's control. A speaker draws from everything that fits it; the last few lines of a case never come again at once.
## A civilian ship is rude or frightened (`mood_of`): it draws from the lines of its `mood` and from those that have none.
## A line that says he was warned (`"after": "warning"`) is only said once he has heard a warning of that side, or about that ship.
## A line with an `if` is only said while that is true of the ship that says it (`FACTS`), so no crew claims damage it does not have.

const PATH: String = "res://data/standing_calls.json"
const ANYONE: String = "any"
const CONTROL: String = "control"
const WINGMAN: String = "wingman"
## What a line's `if` may ask of the ship: it has no gun, its hull is below `WEAK_BELOW`, it can still move.
const FACTS: Array[String] = ["unarmed", "weak", "moving"]
const WEAK_BELOW: float = 0.35
const MOODS: Array[String] = ["rude", "frightened"]
## A case's lines that must pass before one is said again, where the speaker has more than that.
const REST: int = 4
const NO_ARTICLE: Array[String] = ["babylon 5", "earthforce one"]
## The cases that warn him.
const WARNINGS: Array[String] = ["attack_warning", "last_chance"]

var _cases: Dictionary = {}
var _last: Dictionary[String, PackedStringArray] = {}
var _said: int = 0
var _warnings: Dictionary[String, PackedStringArray] = {}  # a warning drawn, by its text -> the side and the ship it speaks for
var _warned: Dictionary[String, bool] = {}  # sides and ships whose warning he heard


func _init(path: String = PATH) -> void:
	var read: Dictionary = JsonFile.load_checked(path)
	if String(read["error"]).is_empty() and read["data"] is Dictionary:
		_cases = read["data"]
	else:
		push_error("StandingCalls: %s" % read["error"])


func cases() -> PackedStringArray:
	return PackedStringArray(_cases.keys())


## The mood of the civilian ship called `ship_name`, the same through all its calls in a flight.
static func mood_of(ship_name: String, seed_value: int) -> String:
	return MOODS[posmod(hash([seed_value, ship_name]), MOODS.size())]


## The lines a `craft` ("capital", "fighter", "civilian", "wingman", "control") of `people` has for `case`; control's are its own alone.
## `warned`: he has heard them warn him; `facts`: what is true of the ship (`FACTS`).
func pool(case: String, craft: String, people: String = "", mood: String = "", warned: bool = false,
		facts: PackedStringArray = PackedStringArray()) -> PackedStringArray:
	var out := PackedStringArray()
	for entry: Dictionary in _cases.get(case, []):
		if (entry.has("mood") and str(entry["mood"]) != mood) or (entry.has("after") and not warned):
			continue
		if entry.has("if") and not facts.has(str(entry["if"])):
			continue
		var by: String = str(entry["by"])
		if by == craft or (craft != CONTROL and craft != WINGMAN and (by == ANYONE or by == people)):
			out.append(str(entry["text"]))
	return out


## Whether `people` has a voice of its own on the radio: raiders have one for the `case` of chasing him off alone.
func has_voice(people: String, case: String = "hostile") -> bool:
	return (_cases.get("hostile", []) + _cases.get(case, [])).any(func(entry: Dictionary) -> bool: return entry["by"] == people)


## The next line, filled with `fill`'s words; "" when nobody has one. `seed_value` makes the choice.
func next(case: String, craft: String, people: String, fill: Dictionary, seed_value: int, mood: String = "",
		facts: PackedStringArray = PackedStringArray()) -> String:
	var speaks_for := PackedStringArray([str(fill.get("ship", "")).trim_prefix("the ")])
	if not people.is_empty() and people != String(Factions.NEUTRAL):  # ships of no side do not speak for each other
		speaks_for.append(people)
	var warned: bool = Array(speaks_for).any(func(who: String) -> bool: return _warned.has(who))
	var lines: PackedStringArray = pool(case, craft, people, mood, warned, facts)
	if lines.is_empty():
		return ""
	_said += 1
	var rested: PackedStringArray = _last.get(case, PackedStringArray())
	rested = rested.slice(maxi(rested.size() - mini(REST, lines.size() - 1), 0))
	var at: int = posmod(hash([seed_value, case, _said]), lines.size())
	while rested.has(lines[at]):
		at = (at + 1) % lines.size()
	rested.append(lines[at])
	_last[case] = rested
	var text: String = filled(lines[at], fill)
	if WARNINGS.has(case):
		_warnings[text] = speaks_for
	return text


## The radio says `line` now (`DialogQueue.started`): a warning counts from here on. One overtaken while it waited never does.
func on_line(_ticket: int, line: DialogBook.Line) -> void:
	for who: String in _warnings.get(line.text, PackedStringArray()):
		_warned[who] = true
	_warnings.erase(line.text)


## Nobody has warned him yet.
func forget() -> void:
	_warnings.clear()
	_warned.clear()


## `ship` or people as Control speaks of it: with a "the", but for the few names that take none.
static func named(ship: String) -> String:
	var lower: String = ship.to_lower()
	return ship if lower in NO_ARTICLE or lower.begins_with("the ") else "the " + ship


## `line` with `fill`'s words in it, the "the" before a ship's name written large where a sentence begins.
static func filled(line: String, fill: Dictionary) -> String:
	var out: String = line.format(fill)
	for stop: String in [".", "!", "?"]:
		out = out.replace(stop + " the ", stop + " The ")
	return out if out.is_empty() else out[0].to_upper() + out.substr(1)
