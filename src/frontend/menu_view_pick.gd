class_name MenuViewPick
extends RefCounted
## Which view the main menu shows: one of `IDS`, drawn once when the game is launched and kept until it quits. The draw has a
## generator of its own, seeded by the system, so it neither reads nor moves any random numbers the game plays by. `MenuViews`
## builds the view; this stays apart from it so that the start-up code does not load the views' classes.

const HALL: StringName = &"hall"
const SEASON_3: StringName = &"season3"
const SEASON_4: StringName = &"season4"
## Every view there is. A new one gets its line here and its class in `MenuViews.make`.
const IDS: Array[StringName] = [HALL, SEASON_3, SEASON_4]
## `--menu-view=<id>` on the command line (after `--`) shows that view instead of drawing one.
const ARG: String = "--menu-view="


## The view for this launch: the one `user_args` names, else a random one.
static func at_launch(user_args: PackedStringArray) -> StringName:
	for arg: String in user_args:
		if arg.begins_with(ARG):
			var wanted := StringName(arg.substr(ARG.length()))
			if IDS.has(wanted):
				return wanted
			push_warning("%s%s: no such view (one of %s)" % [ARG, wanted, ", ".join(PackedStringArray(IDS))])
	var own := RandomNumberGenerator.new()
	own.randomize()
	return of_roll(own.randf())


## The view a roll from 0 to 1 gives, each equally likely.
static func of_roll(roll: float) -> StringName:
	return IDS[clampi(floori(roll * IDS.size()), 0, IDS.size() - 1)]
