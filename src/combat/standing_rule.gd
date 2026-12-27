class_name StandingRule
extends RefCounted
## What a hit by the player on a ship that is not his enemy counts as: an attack (he had it selected when he fired) or an accident.
## Pure: `PlayerStanding` hands it every such hit with the sim time and acts on the answer.
##
## - **Attacks** are counted by side. One attack is everything fired at that side until he has held his fire on it for
##   `attack_pause_s`, whenever it lands. The first brings a warning, unless it takes more than `attack_share` of the full hull of a
##   ship; that, or a second attack, makes him hostile.
## - **Accidents** are counted by ship. What one press of the trigger does to it, and what lands within `one_accident_s`, is one. More
##   than the ship's chances within `accident_window_s` make him hostile; the last it lets pass is said to be the last.
##
## Data: `data/standing.json`.

enum Verdict { NONE, WATCH_FIRE, LAST_CHANCE, ATTACK_WARNING, HOSTILE }

const DATA_PATH: String = "res://data/standing.json"
const DEFAULTS: Dictionary = {"attack_share": 0.05, "attack_pause_s": 5.0, "accidents": 3, "station_accidents": 5,
		"accident_window_s": 90.0, "one_accident_s": 2.0, "interfere_m": 3000.0, "fight_range_m": 15000.0, "fight_over_s": 120.0,
		"exile_m": 42000.0, "mayday_heard_m": 30000.0, "mayday_gap_s": 60.0, "mayday_ship_gap_s": 240.0}
## Rounding must not turn a hit of exactly the share into more than it.
const SHARE_EPS: float = 1e-6

## The numbers in force (`DEFAULTS`' keys).
var numbers: Dictionary = DEFAULTS.duplicate()

var _fired_s: Dictionary[StringName, float] = {}  # side -> when he last fired at it
var _bouts: Dictionary[StringName, int] = {}  # side -> attacks begun on it, landed or not
var _first: Dictionary[StringName, int] = {}  # side -> the attack it warned him for
var _harm: Dictionary[int, float] = {}  # ship -> share of its hull that attack took
var _accidents: Dictionary[int, Array] = {}  # ship -> [[when, press], ...]


## The rule with the data file's numbers.
static func from_file(path: String = DATA_PATH) -> StandingRule:
	var out := StandingRule.new()
	var read: Dictionary = JsonFile.load_checked(path)
	if not String(read["error"]).is_empty() or not read["data"] is Dictionary:
		push_error("StandingRule: %s" % read["error"])
		return out
	for key: String in DEFAULTS:
		var value: Variant = (read["data"] as Dictionary).get(key)
		if value is float or value is int:
			out.numbers[key] = value
	return out


func number(key: String) -> float:
	return float(numbers[key])


## He fires at a ship of `side` now. Returns the number of the attack the shot belongs to.
func fired_at(side: StringName, now_s: float) -> int:
	if not _fired_s.has(side) or now_s - _fired_s[side] > number("attack_pause_s"):
		_bouts[side] = int(_bouts.get(side, 0)) + 1
	_fired_s[side] = now_s
	return _bouts[side]


## A shot of attack `bout` on `side` took `share` (0 to 1) of the full hull of `ship_id`.
func attack(side: StringName, ship_id: int, bout: int, share: float) -> Verdict:
	if _first.has(side) and bout > _first[side]:
		return Verdict.HOSTILE
	_harm[ship_id] = float(_harm.get(ship_id, 0.0)) + maxf(share, 0.0)
	if _harm[ship_id] > number("attack_share") + SHARE_EPS:
		return Verdict.HOSTILE
	if _first.has(side):
		return Verdict.NONE
	_first[side] = bout
	return Verdict.ATTACK_WARNING


## A shot of trigger press `press` (0: unknown) hit `ship_id`, which he had not selected, `now_s`; it lets `chances` pass.
func accident(ship_id: int, press: int, now_s: float, chances: int) -> Verdict:
	var past: Array = _accidents.get_or_add(ship_id, [])
	for each: Array in past:
		if (press != 0 and int(each[1]) == press) or now_s - float(each[0]) <= number("one_accident_s"):
			return Verdict.NONE
	past = past.filter(func(each: Array) -> bool: return now_s - float(each[0]) <= number("accident_window_s"))
	past.append([now_s, press])
	_accidents[ship_id] = past
	if past.size() > chances:
		return Verdict.HOSTILE
	return Verdict.LAST_CHANCE if past.size() == chances else Verdict.WATCH_FIRE


## Whether `side` has warned him for an attack.
func has_warned(side: StringName) -> bool:
	return _first.has(side)


## Accidents that still count against him with `ship_id`.
func accidents_of(ship_id: int, now_s: float) -> int:
	return (_accidents.get(ship_id, []) as Array).filter(func(each: Array) -> bool:
			return now_s - float(each[0]) <= number("accident_window_s")).size()


## `side` has warned him for the attack under way, as if he had just begun it (the console).
func warn(side: StringName, now_s: float) -> void:
	_first[side] = fired_at(side, now_s)


## Another ship flies the body of `ship_id` now: nothing he did to the last one counts against him with it.
func forget_ship(ship_id: int) -> void:
	_harm.erase(ship_id)
	_accidents.erase(ship_id)


func forget() -> void:
	_fired_s.clear()
	_bouts.clear()
	_first.clear()
	_harm.clear()
	_accidents.clear()
