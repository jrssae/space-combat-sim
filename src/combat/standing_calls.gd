class_name StandingCalls
extends RefCounted
## The radio lines about the player's standing (`data/dialog/standing_calls.json`): by case, each spoken `by` anyone, a kind of craft, a
## people or Babylon 5's control. A speaker draws from everything that fits it; the last few lines of a case never come again at once.

const PATH: String = "res://data/dialog/standing_calls.json"
const ANYONE: String = "any"
const CONTROL: String = "control"
const WINGMAN: String = "wingman"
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


## The lines a `craft` ("capital", "fighter", "civilian", "wingman", "control") of `people` has for `case`; control's are its own alone.
func pool(case: String, craft: String, people: String = "") -> PackedStringArray:
	var out := PackedStringArray()
	for entry: Dictionary in _cases.get(case, []):
		var by: String = str(entry["by"])
		if by == craft or (craft != CONTROL and craft != WINGMAN and (by == ANYONE or by == people)):
			out.append(str(entry["text"]))
	return out


## Whether `people` has a voice of its own on the radio.
func has_voice(people: String) -> bool:
	return not _cases.get("hostile", []).filter(func(entry: Dictionary) -> bool: return entry["by"] == people).is_empty()


## The next line, filled with `fill`'s words; "" when nobody has one. `seed_value` makes the choice.
func next(case: String, craft: String, people: String, fill: Dictionary, seed_value: int) -> String:
	var lines: PackedStringArray = pool(case, craft, people)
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
	return lines[at].format(fill)
