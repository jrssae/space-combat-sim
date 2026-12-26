class_name LaunchForecast
extends RefCounted
## When a launch lets a fighter go, or is over, by its own plan: a copy of the launch is run on, the drum turning as it does now, so a
## hold under the spine, the waves and the doors all count. A big launch takes a while to run through, so `work` does a little of it
## a tick and the answer comes within a second or two of asking. Pure.

## How far ahead is looked, and in what steps, s.
const HORIZON_S: float = 180.0
const STEP_S: float = 1.0 / 30.0
## How much one `work` does: this many steps of one fighter, about 2 ms on the slowest machine.
const STEPS_PER_WORK: int = 100

## The moment asked about, on the launch's own clock (`LaunchSequence.time_s`); INF until it is found, and when there is none.
var at_s: float = INF
## Whether the answer is there.
var ready: bool = false

var _ahead: LaunchSequence = null
var _id: String = ""
var _until_s: float = 0.0


## When `launch` lets the fighter `id` go, or with "" when it is finished: everyone gone, every door shut.
static func of(launch: LaunchSequence, id: String = "") -> LaunchForecast:
	var made := LaunchForecast.new()
	made._ahead = _copy_of(launch)
	made._id = id
	made._until_s = launch.time_s + HORIZON_S
	made.ready = not launch.valid or (not id.is_empty() and launch.fighter(id).is_empty())
	return made


## Goes on looking for a tick's worth; returns `ready`.
func work() -> bool:
	for i: int in maxi(STEPS_PER_WORK / maxi(_ahead.fighters.size(), 1), 1):
		if ready:
			break
		if _done():
			at_s = _ahead.time_s
			ready = true
		elif _ahead.time_s >= _until_s:
			ready = true
		else:
			_ahead.advance(STEP_S, _ahead.drum_angle + _ahead.spin_rate_rad_s * STEP_S, _ahead.spin_rate_rad_s)
	return ready


# `launch` in the same state, going its own way from here.
static func _copy_of(launch: LaunchSequence) -> LaunchSequence:
	var made := LaunchSequence.new()
	for key: StringName in [&"valid", &"wing", &"profile", &"bays", &"arm_angle_deg", &"time_s", &"drum_angle", &"spin_rate_rad_s",
			&"first_wave_done_s", &"slots", &"seed_value", &"_hardpoints", &"_pivot"]:
		made.set(key, launch.get(key))
	made.fighters = launch.fighters.duplicate(true)
	made.doors = launch.doors.duplicate(true)
	return made


func _done() -> bool:
	return _ahead.finished() if _id.is_empty() else _ahead.fighter(_id)["phase"] == LaunchSequence.Phase.RELEASED
