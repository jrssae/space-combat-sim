extends MissionScript
## Defend-a-point template: Alpha 1 takes station at NAV ALPHA, where the tanker DEPOT holds, and keeps her alive through two
## raider waves that ride in on carriers from either side and go for her. To start a mission from it, copy this file,
## `defend_point.json`, `defend_point_dialog.json` and `test_defend_point.gd` (`docs/missions/authoring.md`, "Start from a
## template"), then change what the comments marked "Change" point at.

## Change: the ship to defend, as the scenario's spawn names it, and the point held (NAV ALPHA's place, from the origin).
const DEPOT: String = "DEPOT"
const POINT: Vector3 = Vector3.ZERO
## How near the point the player must come before the first wave jumps in.
const ON_STATION_M: float = 2000.0
## Change: where each wave jumps in from the point (beyond the AI's 5 km sensors) and the carrier that brings it.
const WAVE_ONE_FROM: Vector3 = Vector3(-7000.0, 600.0, -3000.0)
const WAVE_TWO_FROM: Vector3 = Vector3(6500.0, -900.0, 4000.0)
const CARRIER_ONE: String = "RAIDER CARRIER 1"
const CARRIER_TWO: String = "RAIDER CARRIER 2"
## Change: the quiet between the waves, s.
const BREATHER_S: float = 20.0
## A raider of a wave; `MissionKit.carried` puts it on its wave's carrier.
const RAIDER: Dictionary = {"type": "raider_fighter", "anchor": "origin", "behaviour": {"type": "ai", "profile": "raider"},
		"arrival": "jump", "via": "carrier"}
const SPREAD_M: float = 150.0


func steps() -> Array[StringName]:
	return [&"brief", &"wave_one", &"wave_two", &"done"]


# The player's own place is tested, not the buoy's name: a buoy shot away would stall the step.
func step_brief(m: MissionApi) -> void:
	await m.say(&"control_brief")
	m.objective_add(&"defend")
	m.waypoint("NAV ALPHA")
	await m.until(TriggerSpec.near_point("player", MissionKit.at(m, POINT), ON_STATION_M))
	m.waypoint(null)


# Change the sizes here and keep the scenario's raider pool at their sum (4 + 6).
func step_wave_one(m: MissionApi) -> void:
	var names: PackedStringArray = MissionKit.names("RAIDER", 1, 4)
	MissionKit.spawn_wave(m, MissionKit.carried(RAIDER, CARRIER_ONE), names, POINT + WAVE_ONE_FROM, Vector3.RIGHT, SPREAD_M,
			DEPOT)
	await m.say(&"control_wave_one")
	await m.until(TriggerSpec.destroyed(names))
	_wave_over(m, names, CARRIER_ONE)
	await m.wait(BREATHER_S)


func step_wave_two(m: MissionApi) -> void:
	var names: PackedStringArray = MissionKit.names("RAIDER", 5, 6)
	MissionKit.spawn_wave(m, MissionKit.carried(RAIDER, CARRIER_TWO), names, POINT + WAVE_TWO_FROM, Vector3.RIGHT, SPREAD_M,
			DEPOT)
	await m.say(&"control_wave_two")
	await m.until(TriggerSpec.destroyed(names))
	_wave_over(m, names, CARRIER_TWO)


# The last step ends the mission: completing the last primary objective is a success.
func step_done(m: MissionApi) -> void:
	await m.say(&"control_success")
	m.objective_complete(&"defend")


# A skipped wave leaves nothing behind: its raiders and its carrier (flown, the carrier flees by itself).
func _wave_over(m: MissionApi, names: PackedStringArray, carrier: String) -> void:
	var gone: PackedStringArray = names.duplicate()
	gone.append(carrier)
	m.transient(gone)
