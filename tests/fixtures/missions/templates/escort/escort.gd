extends MissionScript
## Escort template: Alpha 1 and ALPHA 2 see the freighter CALLIOPE along its route from NAV ALPHA to NAV BETA; a raider wave
## rides in on a carrier as she passes each of two marks. To start a mission from it, copy this file, `escort.json`,
## `escort_dialog.json` and `test_escort.gd` (`docs/missions/authoring.md`, "Start from a template"), then change what the
## comments marked "Change" point at.

## Change: the escorted ship, as the scenario's spawn names it.
const FREIGHTER: String = "CALLIOPE"
## Change: NAV BETA's place, metres from the scenario origin (the props' buoy); the route ends 1 km short of it.
const BETA_AT: Vector3 = Vector3(0.0, 0.0, -20000.0)
## Change: the marks on the way that bring each wave.
const MARK_ONE: Vector3 = Vector3(0.0, 0.0, -6000.0)
const MARK_TWO: Vector3 = Vector3(0.0, 0.0, -13000.0)
## Change: where each wave jumps in from its mark (beyond the AI's 5 km sensors) and the carrier that brings it.
const WAVE_ONE_FROM: Vector3 = Vector3(-7000.0, 800.0, -2000.0)
const WAVE_TWO_FROM: Vector3 = Vector3(6500.0, -900.0, -3000.0)
const CARRIER_ONE: String = "RAIDER CARRIER 1"
const CARRIER_TWO: String = "RAIDER CARRIER 2"
## A raider of a wave; `MissionKit.carried` puts it on its wave's carrier.
const RAIDER: Dictionary = {"type": "raider_fighter", "anchor": "origin", "behaviour": {"type": "ai", "profile": "raider"},
		"arrival": "jump", "via": "carrier"}
const SPREAD_M: float = 150.0


func steps() -> Array[StringName]:
	return [&"brief", &"depart", &"wave_one", &"wave_two", &"arrive"]


func step_brief(m: MissionApi) -> void:
	await m.say(&"control_brief")
	await m.say(&"alpha_2_copy")
	m.objective_add(&"escort")
	m.objective_add(&"home")
	m.waypoint(FREIGHTER)
	m.show_hull(FREIGHTER)
	m.hold_route_end(FREIGHTER)  # chased off after she has arrived, she comes back to NAV BETA


func step_depart(m: MissionApi) -> void:
	await m.until(_passed(m, MARK_ONE))


# Change the sizes here and keep the scenario's raider pool at their sum (4 + 6).
func step_wave_one(m: MissionApi) -> void:
	var names: PackedStringArray = MissionKit.names("RAIDER", 1, 4)
	MissionKit.spawn_wave(m, MissionKit.carried(RAIDER, CARRIER_ONE), names, MARK_ONE + WAVE_ONE_FROM, Vector3.RIGHT, SPREAD_M,
			FREIGHTER)
	await m.say(&"control_wave_one")
	await m.until(TriggerSpec.destroyed(names))
	_wave_over(m, names, CARRIER_ONE)
	await m.until(_passed(m, MARK_TWO))


func step_wave_two(m: MissionApi) -> void:
	var names: PackedStringArray = MissionKit.names("RAIDER", 5, 6)
	MissionKit.spawn_wave(m, MissionKit.carried(RAIDER, CARRIER_TWO), names, MARK_TWO + WAVE_TWO_FROM, Vector3.RIGHT, SPREAD_M,
			FREIGHTER)
	await m.say(&"control_wave_two")
	await m.until(TriggerSpec.destroyed(names))
	_wave_over(m, names, CARRIER_TWO)


# The last step ends the mission: completing the last primary objective is a success.
func step_arrive(m: MissionApi) -> void:
	await m.until(TriggerSpec.arrived(FREIGHTER))
	if m.objective_state(&"home") == ObjectiveBook.ACTIVE:
		m.objective_complete(&"home")
	await m.say(&"control_success")
	m.objective_complete(&"escort")


# The freighter is as near NAV BETA as `mark` is: a detour while she flees cannot miss it. A skip puts her at the mark.
func _passed(m: MissionApi, mark: Vector3) -> TriggerProximity:
	var trigger: TriggerProximity = TriggerSpec.near_point(FREIGHTER, MissionKit.at(m, BETA_AT), BETA_AT.distance_to(mark))
	trigger.place_at = MissionKit.at(m, mark)
	return trigger


# A skipped wave leaves nothing behind: its raiders and its carrier (flown, the carrier flees by itself).
func _wave_over(m: MissionApi, names: PackedStringArray, carrier: String) -> void:
	var gone: PackedStringArray = names.duplicate()
	gone.append(carrier)
	m.transient(gone)
