class_name MenuViewTurns
extends RefCounted
## Whose turn it is behind the main menu, for one run of the game: bays and flybys alternate, so two walks through a bay never follow
## each other, and of each kind the one seen longest ago comes next. `Game` holds it, so the order goes on after a mission.

## Whether the menu keeps to the view shown, because the command line or the console asked for it.
var kept: bool = false

var _current: StringName = &""
var _seen: bool = false  # the menu has shown the current one
var _bays: Array[StringName] = []  # each kind, the one seen longest ago first
var _flybys: Array[StringName] = []


## Begins with `first`. The bays follow in their order from there, the flybys too; `roll` (0 to 1) says where the other kind begins.
func _init(first: StringName, p_kept: bool = false, roll: float = 0.0) -> void:
	_current = first
	kept = p_kept
	var bay_first: bool = MenuViewPick.is_bay(first)
	_bays = _from(MenuViewPick.BAYS, MenuViewPick.BAYS.find(first) if bay_first else MenuViewPick.share_of(roll, MenuViewPick.BAYS.size()))
	_flybys = _from(MenuViewPick.FLYBYS,
			MenuViewPick.share_of(roll, MenuViewPick.FLYBYS.size()) if bay_first else MenuViewPick.FLYBYS.find(first))


## The turns of this launch: the view `user_args` names, over and over, or a random beginning.
static func at_launch(user_args: PackedStringArray) -> MenuViewTurns:
	var asked: StringName = MenuViewPick.asked(user_args)
	if asked != &"":
		return MenuViewTurns.new(asked, true)
	var own := RandomNumberGenerator.new()
	own.randomize()
	return MenuViewTurns.new(MenuViewPick.of_roll(own.randf()), false, own.randf())


static func _from(ids: Array[StringName], start: int) -> Array[StringName]:
	return ids.slice(start) + ids.slice(0, start)


## The view shown last, or the one to begin with.
func current() -> StringName:
	return _current


## What a menu that opens tries, in this order: a new run's first view, or the next in turn for a player who comes back.
func opening() -> Array[StringName]:
	return following() if _seen and not kept else ([_current] as Array[StringName]) + (following() if not kept else [] as Array[StringName])


## What comes after the current view: the others of the other kind, and only when none of them can be built one of its own.
func following() -> Array[StringName]:
	if kept:
		return [_current]
	return _flybys + _bays if MenuViewPick.is_bay(_current) else _bays + _flybys


## `id` is shown now.
func show(id: StringName) -> void:
	_current = id
	_seen = true
	var kind: Array[StringName] = _bays if MenuViewPick.is_bay(id) else _flybys
	kind.erase(id)
	kind.append(id)
