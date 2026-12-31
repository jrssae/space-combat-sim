class_name MenuViewTurns
extends RefCounted
## Whose turn it is behind the main menu, for one run of the game: bays and flybys alternate, so two walks through a bay never follow
## each other. The bays come in rounds of all four, each round in a new random order; the two flybys take turns, either of them first.
## `Game` holds it, so the order goes on after a mission. Its random numbers are its own and never the game's.

## Whether the menu keeps to the view shown, because the command line or the console asked for it.
var kept: bool = false

var _current: StringName = &""
var _seen: bool = false  # the menu has shown the current one
var _rng: RandomNumberGenerator = null
var _round: Array[StringName] = []  # the bays still to come in this round
var _next_round: Array[StringName] = []
var _last_bay: StringName = &""
var _flybys: Array[StringName] = []  # the one seen longest ago first


## Begins with `first`; the order after it comes from `rng` (a new one, seeded by the system, when none is given).
func _init(first: StringName, p_kept: bool = false, rng: RandomNumberGenerator = null) -> void:
	_current = first
	kept = p_kept
	_rng = rng
	if _rng == null:
		_rng = RandomNumberGenerator.new()
		_rng.randomize()
	_flybys = _shuffled(MenuViewPick.FLYBYS)
	_round = _shuffled(MenuViewPick.BAYS)
	_to_front(_round if MenuViewPick.is_bay(first) else _flybys, first)
	_next_round = _round_after(_round[-1])


## The turns of this launch: the view `user_args` names, over and over, or a random beginning.
static func at_launch(user_args: PackedStringArray) -> MenuViewTurns:
	var asked: StringName = MenuViewPick.asked(user_args)
	if asked != &"":
		return MenuViewTurns.new(asked, true)
	var own := RandomNumberGenerator.new()
	own.randomize()
	return MenuViewTurns.new(MenuViewPick.of_roll(own.randf()), false, own)


## The view shown last, or the one to begin with.
func current() -> StringName:
	return _current


## What a menu that opens tries, in this order: a new run's first view, or the next in turn for a player who comes back.
func opening() -> Array[StringName]:
	return following() if _seen and not kept else ([_current] as Array[StringName]) + (following() if not kept else [] as Array[StringName])


## What comes after the current view: the others of the other kind, and only when none of them can be built one of its own. The same
## until the next `show`, so the first can be read ahead.
func following() -> Array[StringName]:
	if kept:
		return [_current]
	return _flybys + _bays_to_come() if MenuViewPick.is_bay(_current) else _bays_to_come() + _flybys


## `id` is shown now.
func show(id: StringName) -> void:
	_current = id
	_seen = true
	if not MenuViewPick.is_bay(id):
		_flybys.erase(id)
		_flybys.append(id)
		return
	_last_bay = id
	if not _round.has(id):  # what is left of this round cannot be built
		_begin_next_round()
	_round.erase(id)
	if _round.is_empty():
		_begin_next_round()


# The rest of this round, then the bays already seen in it, the one seen last at the very end.
func _bays_to_come() -> Array[StringName]:
	var out: Array[StringName] = _round.duplicate()
	for id: StringName in _next_round:
		if not out.has(id):
			out.append(id)
	if _last_bay != &"":
		out.erase(_last_bay)
		out.append(_last_bay)
	return out


func _begin_next_round() -> void:
	_round = _next_round
	_next_round = _round_after(_round[-1])


# All four bays in a random order that does not begin with `last`.
func _round_after(last: StringName) -> Array[StringName]:
	var out: Array[StringName] = _shuffled(MenuViewPick.BAYS)
	if out[0] == last:
		out.remove_at(0)
		out.insert(_rng.randi_range(1, out.size()), last)
	return out


func _shuffled(ids: Array[StringName]) -> Array[StringName]:
	var out: Array[StringName] = ids.duplicate()
	for k: int in range(out.size() - 1, 0, -1):
		var other: int = _rng.randi_range(0, k)
		var moved: StringName = out[k]
		out[k] = out[other]
		out[other] = moved
	return out


static func _to_front(ids: Array[StringName], id: StringName) -> void:
	ids.erase(id)
	ids.insert(0, id)
