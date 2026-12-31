class_name MenuViewPick
extends RefCounted
## The views the main menu can show, by id, and the draw of the first one when the game is launched; `MenuViewTurns` says which come
## after it. The draw has a generator of its own, seeded by the system, so it neither reads nor moves any random numbers the game plays
## by. `MenuViews` builds the view; this stays apart from it so that the start-up code does not load the views' classes.

const HALL_ALPHA: StringName = &"hall_alpha"
const HALL_BETA: StringName = &"hall_beta"
const HALL_DELTA: StringName = &"hall_delta"
const HALL_ZETA: StringName = &"hall_zeta"
const SEASON_3: StringName = &"season3"
const SEASON_4: StringName = &"season4"
## The walks through the Cobra bays, one a wing of the station, and the flybys. A new view gets its line here and its class in
## `MenuViews.make`.
const BAYS: Array[StringName] = [HALL_ALPHA, HALL_BETA, HALL_DELTA, HALL_ZETA]
const FLYBYS: Array[StringName] = [SEASON_3, SEASON_4]
const IDS: Array[StringName] = BAYS + FLYBYS
## Before a bay's wing in its id. Alone it is the short name of Alpha's, and what all four have in common.
const HALL: StringName = &"hall"
## `--menu-view=<id>` on the command line (after `--`) shows that view instead of drawing one, over and over.
const ARG: String = "--menu-view="


static func is_bay(id: StringName) -> bool:
	return BAYS.has(id)


## The wing whose bay `id` shows, "" for a flyby.
static func wing_of(id: StringName) -> String:
	return String(id).trim_prefix(HALL + "_") if is_bay(id) else ""


## The view a typed `name` means, or none.
static func named(name: StringName) -> StringName:
	if name == HALL:
		return HALL_ALPHA
	return name if IDS.has(name) else &""


## The view `user_args` names, or none.
static func asked(user_args: PackedStringArray) -> StringName:
	for arg: String in user_args:
		if arg.begins_with(ARG):
			var wanted: StringName = named(StringName(arg.substr(ARG.length())))
			if wanted != &"":
				return wanted
			push_warning("%s: no such view (one of %s)" % [arg, ", ".join(PackedStringArray(IDS))])
	return &""


## The view a roll from 0 to 1 gives: a bay as often as a flyby, and each of a kind equally likely.
static func of_roll(roll: float) -> StringName:
	var kind: Array[StringName] = BAYS if roll < 0.5 else FLYBYS
	return kind[share_of(roll * 2.0 if roll < 0.5 else roll * 2.0 - 1.0, kind.size())]


## Which of `count` equal shares a roll from 0 to 1 falls in.
static func share_of(roll: float, count: int) -> int:
	return clampi(floori(roll * count), 0, count - 1)
