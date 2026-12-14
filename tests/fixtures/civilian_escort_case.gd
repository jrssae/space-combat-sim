class_name CivilianEscortCase
extends MissionTestCase
## The shared flight of the civilian escort's tests: its scenario and mission script, the raider waves' names, and the
## steps that read the run (the civilian, the objectives, the wave carriers, a buoy's place).

const SCENARIO_ID: StringName = &"civilian_escort"
const MISSION_PATH: String = "res://data/scenarios/civilian_escort.json"
const FrontEndScene: PackedScene = preload("res://src/frontend/front_end.tscn")
const MissionScriptClass: GDScript = preload("res://data/missions/civilian_escort.gd")
## Six, eight and ten raiders.
const WAVE_ONE: Array[String] = ["RAIDER 1", "RAIDER 2", "RAIDER 3", "RAIDER 4", "RAIDER 5", "RAIDER 6"]
const WAVE_TWO: Array[String] = ["RAIDER 7", "RAIDER 8", "RAIDER 9", "RAIDER 10", "RAIDER 11", "RAIDER 12", "RAIDER 13",
		"RAIDER 14"]
const WAVE_THREE: Array[String] = ["RAIDER 15", "RAIDER 16", "RAIDER 17", "RAIDER 18", "RAIDER 19", "RAIDER 20", "RAIDER 21",
		"RAIDER 22", "RAIDER 23", "RAIDER 24"]


# --- helpers -----------------------------------------------------------------------------------------------------------


# The escort on its usual seed; `input` stands in for the pad.
func _fly(seed_value: int = 3, input: InputSource = null) -> void:
	await fly(SCENARIO_ID, seed_value, input)


func _shot_id() -> StringName:
	var shot: CinematicShot = main.camera_rig.playing_shot()
	return shot.id if shot != null else &""


func _alive(names: Array[String]) -> int:
	var n: int = 0
	for ship_name: String in names:
		n += 1 if api().alive(ship_name) else 0
	return n


func _objective_states() -> Dictionary:
	var out: Dictionary = {}
	for entry: Dictionary in Game.flow.last_result.get("objectives", []):
		out[String(entry["id"])] = String(entry["state"])
	return out


func _civilian() -> Combatant:
	for c: Combatant in main.scenario_ships:
		if ShipCatalog.is_civilian(main.ships.type_of(c)):
			return c
	return null


func _civilian_name() -> String:
	return api().filled(ScenarioLoader.CIVILIAN_PLACEHOLDER)


func _behaviour(c: Combatant) -> String:
	return str(c.driver.brain.describe().get("behaviour", "none"))


func _at(c: Combatant) -> UniversePos:
	return main.world.to_universe(c.ship.global_position)


# --- the waves' carriers -------------------------------------------------------------------------------------------------


func _carriers() -> CarrierJumps:
	return CarrierJumps.attach(main.world)


## The speed of the long flights with no fight and no bay at work (the civilian crossing the belt, flying back to its route's
## end): twice the default, still a 1/60 s step.
const LONG_FLIGHT_SPEED: float = 8.0


# Runs the mission on at `speed` until `reached` holds (or `seconds` of sim time have passed). The physics rate rises with the
# time scale, so each step is still 1/60 s of sim time (the docking paths are flown at the game's own step).
func _run_on(seconds: float, reached: Callable, speed: float = 4.0) -> void:
	var scale_backup: float = Engine.time_scale
	var rate_backup: int = Engine.physics_ticks_per_second
	var steps_backup: int = Engine.max_physics_steps_per_frame
	Engine.time_scale = speed
	Engine.physics_ticks_per_second = roundi(rate_backup * speed)
	Engine.max_physics_steps_per_frame = maxi(steps_backup, roundi(speed))
	var until_s: float = SimClock.now() + seconds
	while SimClock.now() < until_s and not bool(reached.call()):
		await _ticks(1)
	Engine.time_scale = scale_backup
	Engine.physics_ticks_per_second = rate_backup
	Engine.max_physics_steps_per_frame = steps_backup


func _buoy_at(buoy_name: String) -> UniversePos:
	for buoy: NavBuoy in main.buoys:
		if buoy.display_name == buoy_name:
			return main.world.to_universe(buoy.global_position)
	return null
