class_name AiProfile
extends Resource
## A pilot's character for `AiPilot` (architecture §16 D34): how much each behaviour's score counts, how readily it
## changes its mind, when it runs, how fast it cruises, how well it aims, and the attack's tactics. One resource per kind
## of pilot in `assets/ai/` (`ally_starfury`, `raider`, `instructor`, the tutorial's unarmed `training_drone`, the `civilian`,
## the `civilian_armed` that turns on a pursuer and the faction fighters' pilots, `narn_fighter`, `centauri_fighter`, `minbari_fighter`, `drazi_fighter`, `brakiri_fighter`, `vorlon_fighter` and `shadow_fighter`; `PATHS`); the defaults below are the plan's selection
## numbers. Tune in (H).
##
## How the numbers are used is in `AiPilot`.

const PATHS: Dictionary[StringName, String] = {
	&"ally_starfury": "res://assets/ai/ally_starfury.tres",
	&"raider": "res://assets/ai/raider.tres",
	&"instructor": "res://assets/ai/instructor.tres",
	&"civilian": "res://assets/ai/civilian.tres",
	&"training_drone": "res://assets/ai/training_drone.tres",
	&"civilian_armed": "res://assets/ai/civilian_armed.tres",
	&"narn_fighter": "res://assets/ai/narn_fighter.tres",
	&"centauri_fighter": "res://assets/ai/centauri_fighter.tres",
	&"minbari_fighter": "res://assets/ai/minbari_fighter.tres",
	&"drazi_fighter": "res://assets/ai/drazi_fighter.tres",
	&"brakiri_fighter": "res://assets/ai/brakiri_fighter.tres",
	&"vorlon_fighter": "res://assets/ai/vorlon_fighter.tres",
	&"shadow_fighter": "res://assets/ai/shadow_fighter.tres",
}
const STARFURY_TACTICS_PATH: String = "res://assets/ai/starfury_tactics.tres"

## Behaviour id -> weight 0..1. An unnamed behaviour weighs 1, so later behaviours work in every profile until it opts out.
@export var weights: Dictionary[StringName, float] = {}
## Score units: the current behaviour's bonus against challengers, and the lead a challenger needs inside the dwell.
@export var stickiness: float = 0.15
@export var emergency_margin: float = 0.4
## Seconds a behaviour keeps control after it took over, unless a challenger wins by `emergency_margin`.
@export var min_dwell_s: float = 1.0
## Retreat below this hull fraction (0 = fights to the death).
@export var retreat_below: float = 0.25
## Also retreat when a hostile ship is this close, whatever the hull (0 = never; the civilian uses 3 km, M3-T13).
@export var retreat_within_m: float = 0.0
## Default skill and aggressiveness, 0..1 (`AiTemperament`; a spawn may override). The values above are tuned for `regular`
## and `balanced`.
@export var skill: float = AiTemperament.REGULAR
@export var aggression: float = AiTemperament.BALANCED
## m/s: the pilot's travelling speed (retreat flies at this plus `BehaviourRetreat.EXTRA_MPS`).
@export var cruise_mps: float = 100.0
## Degrees: the amplitude of the seeded, slowly wandering offset on the attack's lead (0 = a perfect shot).
@export var aim_error_deg: float = 0.0
## The attack's gun-run numbers (`AttackBrain`).
@export var tactics: RaiderTactics = null
## False: the trigger is never pulled, whatever the behaviour (the instructor).
@export var fires: bool = true
## False: never the slashing pass (M3-T18), whatever the temperament (the instructor, the civilian).
@export var slashing: bool = true
## Idle: true holds position with the brake, false coasts.
@export var idle_hold: bool = false
## A civilian that fights back (M10 Q97): it runs first, and turns on pursuers it cannot shake when they are no more than
## this many, none far bigger than itself, and its hull is mostly whole. 0 = it only runs.
@export var fight_odds: int = 0


## The profile `PATHS[profile_name]`, or null for a name it does not list.
static func load_named(profile_name: StringName) -> AiProfile:
	if not PATHS.has(profile_name):
		return null
	return load(PATHS[profile_name]) as AiProfile


func weight(id: StringName) -> float:
	return weights.get(id, 1.0)


## "" when every field is in range, else the first bad field and why.
func validate() -> String:
	for id: StringName in weights:
		var w: float = weights[id]
		if not (w >= 0.0 and w <= 1.0):
			return "weights.%s must be 0..1, got %s" % [id, w]
	if weight(&"idle") <= 0.0:
		return "weights.idle must be above 0: idle is the pilot's fallback when nothing else scores"
	if stickiness < 0.0:
		return "stickiness must be 0 or more, got %s" % stickiness
	if emergency_margin < 0.0:
		return "emergency_margin must be 0 or more, got %s" % emergency_margin
	if min_dwell_s < 0.0:
		return "min_dwell_s must be 0 or more, got %s" % min_dwell_s
	if not (retreat_below >= 0.0 and retreat_below <= 1.0):
		return "retreat_below must be 0..1, got %s" % retreat_below
	if retreat_within_m < 0.0:
		return "retreat_within_m must be 0 or more, got %s" % retreat_within_m
	if not (skill >= 0.0 and skill <= 1.0):
		return "skill must be 0..1, got %s" % skill
	if not (aggression >= 0.0 and aggression <= 1.0):
		return "aggression must be 0..1, got %s" % aggression
	if cruise_mps <= 0.0:
		return "cruise_mps must be above 0, got %s" % cruise_mps
	if aim_error_deg < 0.0:
		return "aim_error_deg must be 0 or more, got %s" % aim_error_deg
	if fight_odds < 0:
		return "fight_odds must be 0 or more, got %s" % fight_odds
	if tactics == null:
		return "tactics must be a RaiderTactics resource"
	return ""
