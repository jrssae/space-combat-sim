extends MissionScript
## Civilian escort (M5-T30, D62): Alpha 1 with ALPHA 2 and ALPHA 3 (two wingmen since M8-T08) sees a civilian ship, drawn
## from the nine hulls by the seed, from NAV ALPHA through four fields of rock to NAV BETA, 60 km out (M8-T26, the
## maintainer's play-test of 2026-11-21: it was at NAV BETA before the second wave was beaten). Three raider waves jump in
## as it passes 25, 50 and 75 % of the route; a later wave also waits until the one before it is down and a breather has
## passed (M7-T54), a longer one before the second (M8-T26). Its route ends just past the 75 % mark, in the third field: it
## flies the last leg to NAV BETA only once the third wave has jumped in, so it cannot be there before that wave is fought. The waves are six, eight and ten raiders (M8-T08), so a fought run now takes longer than Q40's
## 6 to 8 minutes (Q40). Each wave rides in docked on a raider strike carrier and is launched once it is clear of its point
## (M8-T08, Q6); the carrier hangs back, takes its survivors home and flees, and destroying one is an optional objective.
## A checkpoint is saved as each wave is down.
## `data/scenarios/civilian_escort.json` holds the buoys, the belt, the route, the wing, the objectives and the shots;
## `data/dialog/civilian_escort.json` holds every line.

const RAIDER: Dictionary = {"type": "raider_fighter", "anchor": "origin", "behaviour": {"type": "ai", "profile": "raider"},
		"arrival": "jump", "via": "carrier"}
## The optional objective: any wave's carrier destroyed (the scenario's objective lists the carriers' names).
const CARRIER_OBJECTIVE: StringName = &"carrier"
## The route's progress points (25, 50 and 75 %), metres from the scenario origin. The route flies through the first; the later
## two are marks on the way to NAV BETA (`_passed`), so a civilian back from fleeing never turns back for them (M7-T54).
const POINT_25: Vector3 = Vector3(0.0, 0.0, -15000.0)
const POINT_50: Vector3 = Vector3(0.0, 0.0, -30000.0)
const POINT_75: Vector3 = Vector3(0.0, 0.0, -45000.0)
const POINT_RADIUS_M: float = 1000.0
## The civilian's route ends within this of NAV BETA (D62): there it has arrived.
const ARRIVAL_M: float = 1500.0
## NAV BETA, metres from the scenario origin.
const BETA_AT: Vector3 = Vector3(0.0, 0.0, -60000.0)
## Where the civilian's own route ends and it waits for the last wave: 2 km past the 75 % mark, so it has passed that mark
## (which brings the wave) wherever within its holding distance it stops. The scenario's `ESCORT` route ends here. The
## last leg from here is about as long as the third wave takes to fight, so it arrives about when that wave is beaten.
const HOLD_AT: Vector3 = Vector3(0.0, 0.0, -47000.0)
## The scenario's route from there to NAV BETA.
const LAST_LEG: String = "ESCORT LAST LEG"
## The quiet after a wave is down before the next may jump in, s, and the longer one between the first wave and the second. Both hold
## for a wave that the wing destroys to the last raider: nobody flies home then, which used to take most of the quiet by itself.
const BREATHER_S: float = 120.0
const WAVE_TWO_BREATHER_S: float = 150.0
## The waves: how many raiders, where they jump in from the civilian (beyond the AI's 5 km sensors, each from its own
## bearing, and above or below the fields of rock, 3 km thick round the civilian's route, so the carrier that hangs back
## and flees from there keeps out of them), and the capital that brings them (the spawn's `carrier` options: its fighters
## docked, its name as an actor). Six, eight and ten (the maintainer, 2026-11-18), so each wave fights on until three are
## left and those go home (D83); a strike carrier has eighteen cradles.
const WAVES: Array[Dictionary] = [
	{"size": 6, "from": Vector3(-8200.0, 2400.0, -2500.0), "carrier": {"arrival": "docked", "name": "RAIDER CARRIER 1"}},
	{"size": 8, "from": Vector3(7000.0, -2400.0, 5200.0), "carrier": {"arrival": "docked", "name": "RAIDER CARRIER 2"}},
	{"size": 10, "from": Vector3(1500.0, 2400.0, -9000.0), "carrier": {"arrival": "docked", "name": "RAIDER CARRIER 3"}},
]
## Spacing between raiders of one wave, metres.
const SPREAD_M: float = 150.0


func steps() -> Array[StringName]:
	return [&"intro", &"brief", &"depart", &"wave_one", &"breather_one", &"wave_two", &"breather_two", &"wave_three", &"last_leg",
			&"arrive"]


# Holding X through the intro and the briefing hands the flight over at once (M7-T54).
func opening_until() -> StringName:
	return &"depart"


# The civilian beside NAV ALPHA with the belt beyond, then the wing flying past; the civilian hails over the fly-past.
func step_intro(m: MissionApi) -> void:
	m.lock_controls(true)
	await m.cinematic(&"departure")
	m.say(&"civilian_hail")  # not awaited: it plays over the shot
	await m.cinematic(&"wing")


# Control's brief while the civilian gets under way (the cargo, the show of force, the tasking), then the controls hand over.
func step_brief(m: MissionApi) -> void:
	await m.until(TriggerSpec.dialog_finished(&"civilian_hail"))
	await m.say(&"control_brief")
	await m.say(&"control_show_of_force")
	await m.say(&"control_tasking")
	await m.say(&"alpha_2_copy")
	m.objective_add(&"escort")
	m.objective_add(&"home")
	m.waypoint(_civilian(m))
	m.show_hull(_civilian(m))
	m.hold_route_end(_civilian(m))  # chased off after it has arrived, it comes back to NAV BETA
	m.lock_controls(false)
	await m.say(&"control_handover")


func step_depart(m: MissionApi) -> void:
	await m.until(_reached(m, POINT_25))


func step_wave_one(m: MissionApi) -> void:
	var names: PackedStringArray = _send_wave(m, 0)
	m.objective_add(CARRIER_OBJECTIVE)
	await m.say(&"control_wave_one")
	await m.say(&"civilian_under_fire")
	m.say(&"control_carrier")  # not awaited: the wave's timing does not wait for it
	await _wave_down(m, 0, names)


func step_breather_one(m: MissionApi) -> void:
	m.checkpoint(&"breather_one", "the end of the first wave")
	await _next_wave_due(m, POINT_50, WAVE_TWO_BREATHER_S)


func step_wave_two(m: MissionApi) -> void:
	var names: PackedStringArray = _send_wave(m, 1)
	await m.say(&"control_wave_two")
	await m.say(&"raider_lead_taunt")
	await m.say(&"alpha_2_tally")
	await _wave_down(m, 1, names)


func step_breather_two(m: MissionApi) -> void:
	m.checkpoint(&"breather_two", "the end of the second wave")
	await _next_wave_due(m, POINT_75, BREATHER_S)


func step_wave_three(m: MissionApi) -> void:
	var names: PackedStringArray = _send_wave(m, 2)
	m.fly_route(_civilian(m), LAST_LEG)  # the last wave is here: now it may run for NAV BETA
	await m.say(&"control_wave_three")
	await m.say(&"civilian_nearly_there")
	await _wave_down(m, 2, names)


func step_last_leg(m: MissionApi) -> void:
	m.checkpoint(&"last_leg", "the end of the last wave")
	# Arrived once it has flown its route to the end, wherever a later raid has chased it since (M8-T08: with the longer
	# waves it is often there before this one comes, and "near the buoy now" never held again).
	await m.until(TriggerSpec.arrived(_civilian(m)))


# At NAV BETA with no raider left fighting: the wingmen are home if both still fly, and the escort, the last primary, ends it.
func step_arrive(m: MissionApi) -> void:
	await m.until(TriggerSpec.destroyed(MissionKit.names("RAIDER", 1, _total())))
	if m.objective_state(&"home") == ObjectiveBook.ACTIVE:
		m.objective_complete(&"home")
	if m.objective_state(CARRIER_OBJECTIVE) == ObjectiveBook.DONE:
		await m.say(&"control_carrier_down")
	await m.say(&"control_success")
	await m.say(&"civilian_thanks")
	m.objective_complete(&"escort")


func _civilian(m: MissionApi) -> String:
	return m.filled(ScenarioLoader.CIVILIAN_PLACEHOLDER)


func _reached(m: MissionApi, point: Vector3) -> TriggerProximity:
	return TriggerSpec.near_point(_civilian(m), MissionKit.at(m, point), POINT_RADIUS_M)


# The civilian is as near NAV BETA as `point` is: on the way there, a detour cannot miss it. Forced, it is put at the point.
func _passed(m: MissionApi, point: Vector3) -> TriggerProximity:
	var trigger: TriggerProximity = _near_beta(m, BETA_AT.distance_to(point))
	trigger.place_at = MissionKit.at(m, point)
	return trigger


# The civilian within `radius_m` of NAV BETA's place. The place, not the buoy: a buoy shot away in the fight must not stop
# the next wave or the arrival (M8-T08: it stalled the mission).
func _near_beta(m: MissionApi, radius_m: float) -> TriggerProximity:
	return TriggerSpec.near_point(_civilian(m), MissionKit.at(m, BETA_AT), radius_m)


# Until the next wave is due: the breather over and the civilian past `point`, whichever is last.
func _next_wave_due(m: MissionApi, point: Vector3, breather_s: float) -> void:
	var down_s: float = m.time_s()
	await m.until(_passed(m, point))
	var left_s: float = breather_s - (m.time_s() - down_s)
	if left_s > 0.0:
		await m.wait(left_s)


# Until wave `wave`, the raiders `names`, is down. Skipped, it leaves nothing behind: its raiders and the carrier that brought
# them are gone (played, the carrier flees by itself).
func _wave_down(m: MissionApi, wave: int, names: PackedStringArray) -> void:
	await m.until(TriggerSpec.destroyed(names))
	var gone: PackedStringArray = names.duplicate()
	gone.append(String((WAVES[wave]["carrier"] as Dictionary)["name"]))
	m.transient(gone)


# Jumps wave `wave` in at its place off the civilian, behind its carrier, and sends every raider at the civilian. Returns
# their names.
func _send_wave(m: MissionApi, wave: int) -> PackedStringArray:
	var from: Vector3 = WAVES[wave]["from"]
	var civilian: String = _civilian(m)
	var at: UniversePos = m.world.position_of(civilian)
	var origin: UniversePos = MissionKit.at(m, Vector3.ZERO)
	var centre: Vector3 = (origin.offset_to(at) if at != null else POINT_50) + from
	var first: int = 0
	for w: int in wave:
		first += int(WAVES[w]["size"])
	var names: PackedStringArray = MissionKit.names("RAIDER", first + 1, int(WAVES[wave]["size"]))
	var raider: Dictionary = MissionKit.carried(RAIDER, String((WAVES[wave]["carrier"] as Dictionary)["name"]))
	MissionKit.spawn_wave(m, raider, names, centre, from.cross(Vector3.UP).normalized(), SPREAD_M, civilian)
	return names


func _total() -> int:
	var n: int = 0
	for wave: Dictionary in WAVES:
		n += int(wave["size"])
	return n
