class_name StandingCalls
extends RefCounted
## The radio lines about the player's standing (`data/standing_calls.json`): by case, each spoken `by` anyone, a kind of craft, a
## people or Babylon 5's control. A speaker draws from everything that fits it; the last few lines of a case never come again at once.
## A civilian ship is rude or frightened (`mood_of`): it draws from the lines of its `mood` and from those that have none.

const PATH: String = "res://data/standing_calls.json"
const ANYONE: String = "any"
const CONTROL: String = "control"
const WINGMAN: String = "wingman"
const MOODS: Array[String] = ["rude", "frightened"]
## A case's lines that must pass before one is said again, where the speaker has more than that.
const REST: int = 4

var _cases: Dictionary = {}
var _last: Dictionary[String, PackedStringArray] = {}
var _said: int = 0


func _init(path: String = PATH) -> void:
	var read: Dictionary = DialogBook._read_json(path)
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
func pool(case: String, craft: String, people: String = "", mood: String = "") -> PackedStringArray:
	var out := PackedStringArray()
	for entry: Dictionary in _cases.get(case, []):
		if entry.has("mood") and str(entry["mood"]) != mood:
			continue
		var by: String = str(entry["by"])
		if by == craft or (craft != CONTROL and craft != WINGMAN and (by == ANYONE or by == people)):
			out.append(str(entry["text"]))
	return out


## Whether `people` has a voice of its own on the radio: raiders have one for the `case` of chasing him off alone.
func has_voice(people: String, case: String = "hostile") -> bool:
	return (_cases.get("hostile", []) + _cases.get(case, [])).any(func(entry: Dictionary) -> bool: return entry["by"] == people)


## The next line, filled with `fill`'s words; "" when nobody has one. `seed_value` makes the choice.
func next(case: String, craft: String, people: String, fill: Dictionary, seed_value: int, mood: String = "") -> String:
	var lines: PackedStringArray = pool(case, craft, people, mood)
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
	return filled(lines[at], fill)


## `line` with `fill`'s words in it, the "the" before a ship's name written large where a sentence begins.
static func filled(line: String, fill: Dictionary) -> String:
	var out: String = line.format(fill)
	for stop: String in [".", "!", "?"]:
		out = out.replace(stop + " the ", stop + " The ")
	return out if out.is_empty() else out[0].to_upper() + out.substr(1)
