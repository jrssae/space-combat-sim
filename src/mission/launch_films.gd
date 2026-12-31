class_name LaunchFilms
extends RefCounted
## What the camera cuts of a scenario run's launches are drawn from: one shuffle bag of shots (`LaunchCut`) for a launch seen from the bay,
## one for a launch seen from outside, one for the squadron launch, and the seed each launch draws with. `LaunchDirector` owns it.

const EXTERIOR_PATH: String = "res://data/launch/exterior_launch.json"

## The launch itself and the shots of it from the bay.
var profile: LaunchProfile = null
var cut: LaunchCut = null
## The player's launch filmed from outside (the squadron launch's last, a relaunch after a repair): its profile and shuffle bag.
var exterior_profile: LaunchProfile = null
var exterior_cut: LaunchCut = null
## The squadron-launch cinematic's settings (`SquadronLaunch.load_settings`) and its shuffle bag.
var squadron_settings: Dictionary = {}
var squadron_cut: LaunchCut = null
## How many launches of the player this scenario run has had.
var launch_count: int = 0
## Pins every cut's seed (tests, `launch seed <n>`); -1 seeds each launch from the scenario, the bay and the launch count.
var cut_seed: int = -1


func _init() -> void:
	profile = _load(LaunchProfile.load_file(), "profile")
	cut = LaunchCut.new(profile) if profile != null else null
	exterior_profile = _load(LaunchProfile.load_file(EXTERIOR_PATH), "profile")
	exterior_cut = LaunchCut.new(exterior_profile) if exterior_profile != null else null
	squadron_settings = SquadronLaunch.load_settings()
	var squadron: LaunchProfile = _load(squadron_settings, "profile")
	squadron_cut = LaunchCut.new(squadron) if squadron != null else null


static func _load(made: Dictionary, key: String) -> LaunchProfile:
	if bool(made["ok"]):
		return made[key]
	push_error("LaunchFilms: %s" % made["error"])
	return null


## The seed of a launch from `place` (its wing, and its door or what the launch is) in the scenario seeded `scenario_seed`.
func seed_of(scenario_seed: int, place: Array) -> int:
	return cut_seed if cut_seed >= 0 else hash([scenario_seed] + place + [launch_count])


## Pins variant `id` of any launch pool for the next launch that draws from it, held to its end (the review sheets); "" or why not.
func force(id: StringName) -> String:
	for bag: LaunchCut in [cut, exterior_cut, squadron_cut]:
		if bag == null:
			continue
		for phase: Dictionary in bag.profile.phases:
			for variant: Dictionary in phase["variants"]:
				if variant["id"] == id:
					bag.force = id
					return ""
	return "no launch shot variant '%s'" % id
